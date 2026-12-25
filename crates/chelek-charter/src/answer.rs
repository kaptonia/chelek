use std::ffi::{OsStr, OsString};

use chelek::hexfmt;
use chelek::json::{Value, MAX_INT};
use chelek::seam;

use crate::address::{code_hashes, Logics};
use crate::doc::check;
use crate::token::Fault;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Misuse {
    NoCommand,
    Command,
    Count,
    Argument(&'static str),
    Unreadable,
}

impl Misuse {
    pub fn said(self) -> String {
        match self {
            Misuse::NoCommand => "a command is needed: check, walk, bound or address".into(),
            Misuse::Command => "not one of the commands check, walk, bound and address".into(),
            Misuse::Count => "too many or too few arguments".into(),
            Misuse::Argument(name) => format!("{name} is not in the form this command takes"),
            Misuse::Unreadable => "the charter cannot be read, or is over 16 MiB".into(),
        }
    }
}

pub type Read<'a> = &'a dyn Fn(&OsStr) -> Option<Vec<u8>>;

pub fn whole(name: &'static str, given: &OsStr) -> Result<u64, Misuse> {
    let bad = Misuse::Argument(name);
    let text = given.to_str().ok_or(bad)?;
    if text.is_empty() || text.len() > 16 || !text.bytes().all(|b| b.is_ascii_digit()) || (text.len() > 1 && text.starts_with('0')) {
        return Err(bad);
    }
    text.parse().ok().filter(|n| *n <= MAX_INT).ok_or(bad)
}

fn address(name: &'static str, given: &OsStr) -> Result<[u8; 20], Misuse> {
    given.to_str().filter(|s| hexfmt::is_hex20(s)).and_then(hexfmt::decode).and_then(|b| b.try_into().ok()).ok_or(Misuse::Argument(name))
}

fn text(s: String) -> Value {
    Value::Str(s)
}

fn hex(bytes: &[u8]) -> Value {
    text(hexfmt::encode(bytes))
}

pub fn accepted(rows: Vec<(&str, Value)>) -> Value {
    Value::Obj(rows.into_iter().chain([("ok", Value::Bool(true))]).map(|(k, v)| (k.to_string(), v)).collect())
}

pub fn refused(f: Fault) -> Value {
    let mut ms = vec![("ok".to_string(), Value::Bool(false)), ("token".to_string(), text(f.token.name().to_string()))];
    if let Some(i) = f.index {
        ms.push(("index".to_string(), Value::Int(i as u64)));
    }
    Value::Obj(ms)
}

enum Asked {
    Check,
    Walk(u64, Option<u64>),
    Bound(Option<u64>),
    Address(Logics),
}

fn asked(command: &OsStr, rest: &[OsString]) -> Result<Asked, Misuse> {
    let window = |w: Option<&OsString>| w.map(|w| whole("the window", w)).transpose();
    match command.to_str() {
        Some("check") => match rest {
            [] => Ok(Asked::Check),
            _ => Err(Misuse::Count),
        },
        Some("walk") => match rest {
            [t, w @ ..] if w.len() <= 1 => Ok(Asked::Walk(whole("the second", t)?, window(w.first())?)),
            _ => Err(Misuse::Count),
        },
        Some("bound") => match rest {
            w if w.len() <= 1 => match window(w.first())? {
                Some(0) => Err(Misuse::Argument("the window")),
                w => Ok(Asked::Bound(w)),
            },
            _ => Err(Misuse::Count),
        },
        Some("address") => match rest {
            [company, wallet, ledger] => Ok(Asked::Address(Logics { company: address("the logic", company)?, wallet: address("the wallet logic", wallet)?, ledger: address("the ledger logic", ledger)? })),
            _ => Err(Misuse::Count),
        },
        _ => Err(Misuse::Command),
    }
}

fn decided(bytes: &[u8], asked: &Asked) -> Result<Value, Fault> {
    let charter = check(bytes)?;
    let schedule = &charter.said.schedule;
    Ok(accepted(match asked {
        Asked::Check => vec![
            ("bound", text(schedule.bound(schedule.window()).to_string())),
            ("charterHash", hex(&charter.hash)),
            ("salt", hex(&charter.founding())),
            ("watched", Value::Int(schedule.hours().count() as u64)),
        ],
        Asked::Walk(t, w) => {
            let walk = schedule.walk(*t, *w)?;
            vec![("deadline", text(walk.deadline.to_string())), ("expiry", text(walk.expiry.to_string()))]
        }
        Asked::Bound(w) => vec![("bound", text(schedule.bound(w.unwrap_or(schedule.window())).to_string()))],
        Asked::Address(logics) => {
            let (at, code) = (charter.addresses(logics), code_hashes(logics));
            vec![
                ("company", hex(&at.company)),
                ("ledger", hex(&at.ledger)),
                ("ledgerCodeHash", hex(&code.ledger)),
                ("proxyCodeHash", hex(&code.company)),
                ("salt", hex(&charter.founding())),
                ("wallet", hex(&at.wallet)),
                ("walletCodeHash", hex(&code.wallet)),
            ]
        }
    }))
}

pub fn answer(argv: &[OsString], read: Read<'_>) -> Result<Vec<u8>, Misuse> {
    let (command, rest) = argv.split_first().ok_or(Misuse::NoCommand)?;
    if !["check", "walk", "bound", "address"].iter().any(|c| command == c) {
        return Err(Misuse::Command);
    }
    let (path, rest) = rest.split_first().ok_or(Misuse::Count)?;
    let asked = asked(command, rest)?;
    let bytes = read(path).ok_or(Misuse::Unreadable)?;
    let out = seam::write(&decided(&bytes, &asked).unwrap_or_else(refused));
    Ok(out)
}
