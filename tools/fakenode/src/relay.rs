use std::sync::{Arc, Mutex};

use crate::http::{Line, Reply, Server};

pub struct Relay {
    server: Server,
    heard: Arc<Mutex<Vec<String>>>,
}

impl Relay {
    pub fn to(up: &str) -> Relay {
        Relay::changing(up, |_, said| Some(said))
    }

    pub fn changing(up: &str, change: impl Fn(&str, String) -> Option<String> + Send + Sync + 'static) -> Relay {
        let heard: Arc<Mutex<Vec<String>>> = Arc::default();
        let (up, kept, change) = (up.to_string(), heard.clone(), Arc::new(change));
        let server = Server::with_each(move || {
            let (mut up, kept, change) = (Line::to(&up), kept.clone(), change.clone());
            move |body: &str| {
                kept.lock().unwrap_or_else(|e| e.into_inner()).push(body.to_string());
                up.ask(body).and_then(|said| change(body, said)).map_or(Reply::Drop, Reply::Json)
            }
        });
        Relay { server, heard }
    }

    pub fn url(&self) -> String {
        self.server.url()
    }

    pub fn named(&self) -> String {
        self.server.named()
    }

    pub fn heard(&self) -> Vec<String> {
        self.heard.lock().unwrap_or_else(|e| e.into_inner()).clone()
    }

    pub fn forget(&self) {
        self.heard.lock().unwrap_or_else(|e| e.into_inner()).clear();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_relay_opens_no_more_lines_to_its_node_than_are_opened_to_it() {
        let node = Server::start(|body| Reply::Json(body.to_string()));
        let relay = Relay::to(&node.url());
        let mut asks = [Line::to(&relay.url()), Line::to(&relay.url())];
        for i in 0..400 {
            assert_eq!(asks[i % 2].ask(&i.to_string()), Some(i.to_string()));
        }
        assert_eq!((relay.heard().len(), relay.server.taken(), node.taken()), (400, 2, 2), "victim: every read after a long one, for which this machine has no port left");
    }
}
