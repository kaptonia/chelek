use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::sync::atomic::{AtomicUsize, Ordering::SeqCst};
use std::sync::Arc;

pub enum Reply {
    Json(String),
    Status(u16, String),
    Drop,
}

pub struct Server {
    port: u16,
    taken: Arc<AtomicUsize>,
}

impl Server {
    pub fn start(answer: impl Fn(&str) -> Reply + Send + Sync + 'static) -> Server {
        let answer = Arc::new(answer);
        Server::with_each(move || {
            let answer = answer.clone();
            move |body: &str| answer(body)
        })
    }

    pub(crate) fn with_each<A: FnMut(&str) -> Reply>(each: impl Fn() -> A + Send + Sync + 'static) -> Server {
        let l = TcpListener::bind("127.0.0.1:0").expect("a port of this machine");
        let port = l.local_addr().expect("its number").port();
        let (each, taken) = (Arc::new(each), Arc::new(AtomicUsize::new(0)));
        let count = taken.clone();
        std::thread::spawn(move || {
            for s in l.incoming().flatten() {
                count.fetch_add(1, SeqCst);
                let each = each.clone();
                std::thread::spawn(move || serve(s, each()));
            }
        });
        Server { port, taken }
    }

    pub fn taken(&self) -> usize {
        self.taken.load(SeqCst)
    }

    pub fn url(&self) -> String {
        format!("http://127.0.0.1:{}", self.port)
    }

    pub fn named(&self) -> String {
        format!("http://localhost:{}", self.port)
    }
}

fn message(s: &mut TcpStream, held: &mut Vec<u8>) -> Option<(String, String)> {
    let mut buf = [0u8; 16_384];
    loop {
        if let Some(at) = held.windows(4).position(|w| w == b"\r\n\r\n") {
            let head = String::from_utf8_lossy(&held[..at]).to_string();
            let len: usize = head.lines().find_map(|l| l.to_ascii_lowercase().strip_prefix("content-length:").and_then(|n| n.trim().parse().ok())).unwrap_or(0);
            if held.len() >= at + 4 + len {
                let body = String::from_utf8_lossy(&held[at + 4..at + 4 + len]).to_string();
                held.drain(..at + 4 + len);
                return Some((head, body));
            }
        }
        match s.read(&mut buf) {
            Ok(0) | Err(_) => return None,
            Ok(n) => held.extend_from_slice(&buf[..n]),
        }
    }
}

fn serve(mut s: TcpStream, mut answer: impl FnMut(&str) -> Reply) {
    let _ = s.set_nodelay(true);
    let mut held = Vec::new();
    while let Some((_, body)) = message(&mut s, &mut held) {
        let (code, text) = match answer(&body) {
            Reply::Json(t) => (200, t),
            Reply::Status(c, t) => (c, t),
            Reply::Drop => return,
        };
        let out = format!("HTTP/1.1 {code} X\r\nContent-Type: application/json\r\nContent-Length: {}\r\n\r\n{text}", text.len());
        if s.write_all(out.as_bytes()).is_err() {
            return;
        }
    }
}

fn asked(s: &mut TcpStream, at: &str, ends: bool, body: &str) -> Option<(String, String)> {
    let ends = if ends { "Connection: close\r\n" } else { "" };
    let ask = format!("POST / HTTP/1.1\r\nHost: {at}\r\nContent-Type: application/json\r\n{ends}Content-Length: {}\r\n\r\n{body}", body.len());
    s.write_all(ask.as_bytes()).ok()?;
    message(s, &mut Vec::new())
}

fn host(url: &str) -> Option<&str> {
    Some(url.strip_prefix("http://")?.trim_end_matches('/'))
}

pub fn post(url: &str, body: &str) -> Option<String> {
    let at = host(url)?;
    asked(&mut TcpStream::connect(at).ok()?, at, true, body).map(|(_, said)| said)
}

pub(crate) struct Line {
    url: String,
    open: Option<TcpStream>,
}

impl Line {
    pub(crate) fn to(url: &str) -> Line {
        Line { url: url.to_string(), open: None }
    }

    pub(crate) fn ask(&mut self, body: &str) -> Option<String> {
        let at = host(&self.url)?;
        let mut s = match self.open.take().filter(still_open) {
            Some(s) => s,
            None => {
                let s = TcpStream::connect(at).ok()?;
                let _ = s.set_nodelay(true);
                s
            }
        };
        let (head, said) = asked(&mut s, at, false, body)?;
        if !head.lines().any(|l| l.eq_ignore_ascii_case("connection: close")) {
            self.open = Some(s);
        }
        Some(said)
    }
}

fn still_open(s: &TcpStream) -> bool {
    let quiet = s.set_nonblocking(true).is_ok() && matches!(s.peek(&mut [0]), Err(e) if e.kind() == std::io::ErrorKind::WouldBlock);
    quiet && s.set_nonblocking(false).is_ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_line_is_kept_from_question_to_question_and_opened_again_once_the_other_end_has_closed_it() {
        let far = Server::start(|body| if body == "hang up" { Reply::Drop } else { Reply::Json(format!("[{body}]")) });
        let mut line = Line::to(&far.url());
        for i in 0..500 {
            assert_eq!(line.ask(&i.to_string()), Some(format!("[{i}]")));
        }
        assert_eq!(far.taken(), 1);
        assert_eq!(line.ask("hang up"), None, "a question the other end heard and did not answer is not put to it twice");
        assert_eq!(far.taken(), 1);
        assert_eq!(line.ask("1").as_deref(), Some("[1]"));
        assert_eq!(far.taken(), 2);
    }

    #[test]
    fn a_line_the_other_end_let_go_while_idle_is_not_asked_on() {
        let l = TcpListener::bind("127.0.0.1:0").expect("a port");
        let url = format!("http://{}", l.local_addr().expect("its number"));
        let far = std::thread::spawn(move || {
            (0..2)
                .map(|_| {
                    let (mut s, _) = l.accept().expect("a line");
                    let (_, body) = message(&mut s, &mut Vec::new()).expect("a question");
                    s.write_all(b"HTTP/1.1 200 X\r\nContent-Length: 2\r\n\r\nok").expect("said");
                    body
                })
                .collect::<Vec<_>>()
        });
        let mut line = Line::to(&url);
        assert_eq!(line.ask("a").as_deref(), Some("ok"));
        let kept = line.open.as_ref().expect("kept");
        let until = std::time::Instant::now() + std::time::Duration::from_secs(10);
        while kept.peek(&mut [0]).is_ok_and(|n| n > 0) && std::time::Instant::now() < until {}
        assert_eq!(line.ask("b").as_deref(), Some("ok"));
        assert_eq!(far.join().expect("heard"), ["a", "b"]);
    }
}
