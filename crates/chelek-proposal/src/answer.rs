use std::ffi::{OsStr, OsString};

use chelek::json::Value;
use chelek::{hexfmt, seam};

use crate::doc::{check, Proposal};
use crate::token::Fault;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Misuse {
    NoCommand,
    Command,
    Count,
    Unreadable,
}

impl Misuse {
    pub fn said(self) -> &'static str {
        match self {
            Misuse::NoCommand => "a command is needed: check",
            Misuse::Command => "not the command check",
            Misuse::Count => "check takes one proposal file",
            Misuse::Unreadable => "the proposal cannot be read, or is over 16 MiB",
        }
    }
}

pub type Read<'a> = &'a dyn Fn(&OsStr) -> Option<Vec<u8>>;

pub fn accepted(rows: Vec<(&str, Value)>) -> Value {
    Value::Obj(rows.into_iter().chain([("ok", Value::Bool(true))]).map(|(k, v)| (k.to_string(), v)).collect())
}

pub fn refused(f: Fault) -> Value {
    let mut ms = vec![("ok".to_string(), Value::Bool(false)), ("token".to_string(), Value::Str(f.token.name().to_string()))];
    if let Some(i) = f.index {
        ms.push(("index".to_string(), Value::Int(i as u64)));
    }
    Value::Obj(ms)
}

fn seven(p: &Proposal) -> Value {
    let act = p.said.act();
    let hex = |b: &[u8]| Value::Str(hexfmt::encode(b));
    accepted(vec![
        ("contribution", Value::Bool(act.contribution())),
        ("digest", hex(&p.digest())),
        ("gated", Value::Bool(act.gated())),
        ("priced", Value::Bool(act.priced())),
        ("proposalHash", hex(&p.hash)),
        ("structural", Value::Bool(act.structural())),
    ])
}

pub fn answer(argv: &[OsString], read: Read<'_>) -> Result<Vec<u8>, Misuse> {
    let (command, rest) = argv.split_first().ok_or(Misuse::NoCommand)?;
    if command != "check" {
        return Err(Misuse::Command);
    }
    let [path] = rest else { return Err(Misuse::Count) };
    let bytes = read(path).ok_or(Misuse::Unreadable)?;
    let out = seam::write(&check(&bytes).map_or_else(refused, |p| seven(&p)));
    Ok(out)
}
