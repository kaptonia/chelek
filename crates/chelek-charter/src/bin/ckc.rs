#![forbid(unsafe_code)]

use std::ffi::OsString;
use std::io::Write as _;
use std::process::ExitCode;

use chelek::json::Value;
use chelek::seam;
use chelek_charter::answer::{accepted, refused, whole};
use chelek_charter::layers::{answered_by, Table};
use chelek_charter::{check, compose, Charter, Fault};

const EXIT_MISUSE: u8 = 2;

fn second(at: u128) -> Value {
    Value::Str(at.to_string())
}

fn ask(argv: &[OsString]) -> Option<Result<Vec<u8>, Fault>> {
    let charter = |path: &OsString| -> Option<Result<Charter, Fault>> { std::fs::read(path).ok().map(|b| check(&b)) };
    let number = |a: &OsString| whole("a number", a).ok();
    macro_rules! of {
        ($path:expr) => {
            match charter($path)? {
                Ok(c) => c,
                Err(f) => return Some(Err(f)),
            }
        };
    }
    let (verb, rest) = argv.split_first()?;
    let said = match (verb.to_str()?, rest) {
        ("next", [path, t]) => vec![("open", second(of!(path).said.schedule.next_open(number(t)?.into())))],
        ("same", [one, other]) => vec![("same", Value::Bool(of!(one).said.schedule.same_as(&of!(other).said.schedule)))],
        ("postby", [path, by]) => {
            let s = of!(path).said.schedule;
            vec![("postBy", s.latest(s.window(), number(by)?.into()).map_or(Value::Null, second))]
        }
        ("answered", [t, paths @ ..]) if !paths.is_empty() => {
            let now = number(t)?;
            let mut chain = Vec::new();
            for p in paths {
                chain.push(of!(p));
            }
            let read = |i: &usize| chain.get(*i).map(|c| Table { schedule: c.said.schedule.clone(), companies: (i + 1..chain.len()).take(1).collect() });
            vec![("answered", answered_by(&0, now, &read).map_or(Value::Null, second))]
        }
        ("compose", [path]) => {
            let c = of!(path);
            return Some(compose(&c.said).map(|(bytes, _)| bytes));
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
            eprintln!("ckc: next <charter> <second> | same <charter> <charter> | postby <charter> <second> | answered <second> <charter>... | compose <charter>");
            ExitCode::from(EXIT_MISUSE)
        }
    }
}
