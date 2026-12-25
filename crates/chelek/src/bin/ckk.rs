#![forbid(unsafe_code)]

use chelek::json::{parse, Value};
use chelek::{hexfmt, seam};
use std::ffi::{OsStr, OsString};
use std::io::{Read as _, Write as _};
use std::process::ExitCode;

const FILE_BOUND: u64 = 16 * 1024 * 1024;
const EXIT_MISUSE: u8 = 2;

fn read(path: &OsStr) -> Option<Vec<u8>> {
    let mut b = Vec::new();
    std::fs::File::open(path).ok()?.take(FILE_BOUND + 1).read_to_end(&mut b).ok()?;
    (b.len() as u64 <= FILE_BOUND).then_some(b)
}

fn hex<const N: usize>(given: &OsStr) -> Option<[u8; N]> {
    hexfmt::decode(given.to_str()?)?.try_into().ok()
}

fn hashes(bytes: &[u8]) -> Vec<(String, Value)> {
    vec![("keccak256".into(), Value::Str(hexfmt::encode(&seam::keccak256(bytes)))), ("ok".into(), Value::Bool(true)), ("sha256".into(), Value::Str(hexfmt::encode(&seam::sha256(bytes))))]
}

fn answer(argv: &[OsString]) -> Option<Vec<u8>> {
    let (verb, rest) = argv.split_first()?;
    let refused = |token: &str| Value::Obj(vec![("ok".into(), Value::Bool(false)), ("token".into(), Value::Str(token.into()))]);
    Some(match (verb.to_str()?, rest) {
        ("canon", [path]) => match seam::accept(&read(path)?) {
            Ok(_) => seam::write(&Value::Obj(vec![("ok".into(), Value::Bool(true))])),
            Err(t) => seam::write(&refused(t.as_str())),
        },
        ("write", [path]) => match parse(&read(path)?) {
            Ok(v) => seam::write(&v),
            Err(t) => seam::write(&refused(t.as_str())),
        },
        ("hash", [path]) => seam::write(&Value::Obj(hashes(&read(path)?))),
        ("recover", [digest, sig]) => match seam::recover(&hex(digest)?, &hex(sig)?) {
            Some(a) => seam::write(&Value::Obj(vec![("address".into(), Value::Str(hexfmt::encode(&a))), ("ok".into(), Value::Bool(true))])),
            None => seam::write(&Value::Obj(vec![("ok".into(), Value::Bool(false))])),
        },
        _ => return None,
    })
}

fn main() -> ExitCode {
    let argv: Vec<OsString> = std::env::args_os().skip(1).collect();
    match answer(&argv) {
        Some(out) => {
            let mut to = std::io::stdout().lock();
            if to.write_all(&out).and_then(|()| to.flush()).is_ok() { ExitCode::SUCCESS } else { ExitCode::from(EXIT_MISUSE) }
        }
        None => {
            eprintln!("ckk: canon <file> | write <file> | hash <file> | recover <digest> <signature>");
            ExitCode::from(EXIT_MISUSE)
        }
    }
}
