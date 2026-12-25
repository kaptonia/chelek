#![forbid(unsafe_code)]

use std::ffi::OsString;
use std::io::Write as _;
use std::process::ExitCode;

use chelek::json::Value;
use chelek::{hexfmt, seam};
use chelek_literals::u256::U256;
use chelek_proposal::answer::{accepted, refused};
use chelek_proposal::{against, check, compose, Call, Draft, Fault, Proposal, Recorded, Stands};

const EXIT_MISUSE: u8 = 2;

fn text(s: impl Into<String>) -> Value {
    Value::Str(s.into())
}

fn hex(b: &[u8]) -> Value {
    text(hexfmt::encode(b))
}

fn obj(rows: Vec<(&str, Value)>) -> Value {
    Value::Obj(rows.into_iter().map(|(k, v)| (k.to_string(), v)).collect())
}

fn hash(a: &OsString) -> Option<[u8; 32]> {
    a.to_str().filter(|s| hexfmt::is_hex32(s)).and_then(hexfmt::scalar32)
}

fn number(a: &OsString) -> Option<u64> {
    a.to_str()?.parse().ok()
}

fn posted(p: &Proposal) -> Vec<(&'static str, Value)> {
    let said = p.propose();
    let call = |c: &Call| obj(vec![("to", hex(&c.to)), ("value", text(c.value.to_dec())), ("data", hex(&c.data))]);
    let issue = said.act.issue.iter().map(|e| obj(vec![("holder", hex(&e.holder)), ("payer", hex(&e.payer)), ("seats", text(e.seats.to_dec())), ("amount", text(e.amount.to_dec()))])).collect();
    vec![
        ("window", text(said.window.to_string())),
        ("calls", Value::Arr(said.act.calls.iter().map(call).collect())),
        ("token", hex(&said.act.token)),
        ("share", text(said.act.share.to_dec())),
        ("issue", Value::Arr(issue)),
        ("fileHash", hex(&said.file_hash)),
    ]
}

fn ask(argv: &[OsString]) -> Option<Result<Vec<u8>, Fault>> {
    let file = |path: &OsString| std::fs::read(path).ok();
    macro_rules! of {
        ($path:expr) => {
            match check(&file($path)?) {
                Ok(p) => p,
                Err(f) => return Some(Err(f)),
            }
        };
    }
    let (verb, rest) = argv.split_first()?;
    let said = match (verb.to_str()?, rest) {
        ("propose", [path]) => posted(&of!(path)),
        ("key", [path]) => {
            let p = of!(path);
            vec![("key", hex(&p.said.act().key(p.said.chain)))]
        }
        ("window", [path, effective, digest]) => {
            let p = of!(path);
            vec![("window", p.said.act().posted_window(p.said.chain, number(effective)?, &hash(digest)?).map_or(Value::Null, |w| text(w.to_string())))]
        }
        ("stands", [file_hash, digest, path @ ..]) if path.len() <= 1 => {
            let on = Recorded { file_hash: hash(file_hash)?, digest: hash(digest)? };
            let bytes = match path.first() {
                Some(p) => Some(file(p)?),
                None => None,
            };
            let state = match against(bytes.as_deref(), &on) {
                Stands::NoFile => "no-file",
                Stands::AnotherFile => "another-file",
                Stands::Invalid(_) => "invalid",
                Stands::AnotherAct => "another-act",
                Stands::Matches(_) => "matches",
            };
            vec![("names", Value::Bool(on.names_a_file())), ("state", text(state))]
        }
        ("compose", [path]) => return Some(compose(&of!(path).said).map(|(bytes, _)| bytes)),
        ("draft", [chain, window, shortest, department, name, path]) => {
            let mut d = Draft { chain: number(chain)?, calls: vec![Call { to: [0x11; 20], value: U256::ZERO, data: Vec::new() }], ..Draft::default() };
            d.within(number(window)?, number(shortest)?);
            let (department, name, bytes) = (department.to_str()?, name.to_str()?, file(path)?);
            if let Err(r) = d.department(department).and_then(|()| d.attach(name, &bytes)) {
                return Some(Ok(seam::write(&obj(vec![("ok", Value::Bool(false)), ("refused", text(r.word()))]))));
            }
            return Some(compose(&d).map(|(bytes, _)| bytes));
        }
        _ => return None,
    };
    Some(Ok(seam::write(&accepted(said))))
}

fn main() -> ExitCode {
    let argv: Vec<OsString> = std::env::args_os().skip(1).collect();
    match ask(&argv) {
        Some(said) => {
            let out = said.unwrap_or_else(|f| seam::write(&refused(f)));
            let mut to = std::io::stdout().lock();
            if to.write_all(&out).and_then(|()| to.flush()).is_ok() { ExitCode::SUCCESS } else { ExitCode::from(EXIT_MISUSE) }
        }
        None => {
            eprintln!("ckp: propose <file> | key <file> | window <file> <effective> <digest> | stands <fileHash> <digest> [<file>] | compose <file> | draft <chain> <window> <shortest> <department> <attachment name> <attachment>");
            ExitCode::from(EXIT_MISUSE)
        }
    }
}
