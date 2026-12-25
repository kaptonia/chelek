use chelek::json::{self, Value};
use chelek::seam;
use chelek_charter::address::{Addresses, Logics};
use chelek_charter::Charter;
use chelek_literals::constants::FILE_MAX;
use chelek_literals::literals::{DOC_CHARTER, DOC_PROPOSAL, DOC_RECEIPT_SIGNATURE};
use chelek_literals::standard::Generation;
use chelek_proposal::Proposal;

use crate::receipt::{self, Signed};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Charter,
    Proposal,
    Receipt,
}

impl Kind {
    pub const ALL: [Kind; 3] = [Kind::Charter, Kind::Proposal, Kind::Receipt];

    pub const fn form(self) -> &'static str {
        match self {
            Kind::Charter => DOC_CHARTER,
            Kind::Proposal => DOC_PROPOSAL,
            Kind::Receipt => DOC_RECEIPT_SIGNATURE,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Broken {
    TooLarge(u64),
    Law { token: String, index: Option<usize> },
    Form(&'static str),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Doc {
    Charter(Box<Charter>),
    Proposal(Box<Proposal>),
    Receipt(Signed),
}

fn first(bytes: &[u8]) -> Option<u8> {
    bytes.iter().copied().find(|b| !b.is_ascii_whitespace())
}

fn past_space(b: &[u8]) -> &[u8] {
    b.trim_ascii_start()
}

fn worded(bytes: &[u8]) -> Option<Kind> {
    const KEY: &[u8] = b"\"v\"";
    let mut at = bytes.len();
    while let Some(i) = bytes[..at].windows(KEY.len()).rposition(|w| w == KEY) {
        let rest = past_space(&bytes[i + KEY.len()..]);
        if let Some(rest) = rest.strip_prefix(b":").map(past_space) {
            let said = |k: &Kind| rest.strip_prefix(b"\"").and_then(|r| r.strip_prefix(k.form().as_bytes())).is_some_and(|r| r.first() == Some(&b'"'));
            if let Some(k) = Kind::ALL.into_iter().find(said) {
                return Some(k);
            }
        }
        at = i + KEY.len() - 1;
    }
    None
}

pub fn kind_of(bytes: &[u8]) -> Option<Kind> {
    if first(bytes) != Some(b'{') {
        return None;
    }
    match json::parse(bytes) {
        Ok(v) => v.member("v").and_then(Value::as_str).and_then(|w| Kind::ALL.into_iter().find(|k| k.form() == w)),
        Err(_) => worded(bytes),
    }
}

fn law(name: &str, index: Option<usize>) -> Broken {
    Broken::Law { token: name.to_string(), index }
}

pub fn read(bytes: &[u8]) -> Option<(Kind, Result<Doc, Broken>)> {
    let kind = kind_of(bytes)?;
    if bytes.len() as u64 > FILE_MAX {
        return Some((kind, Err(Broken::TooLarge(bytes.len() as u64))));
    }
    let doc = match kind {
        Kind::Charter => chelek_charter::check(bytes).map(|c| Doc::Charter(Box::new(c))).map_err(|f| law(f.token.name(), f.index)),
        Kind::Proposal => chelek_proposal::check(bytes).map(|p| Doc::Proposal(Box::new(p))).map_err(|f| law(f.token.name(), f.index)),
        Kind::Receipt => receipt::read(bytes).map(Doc::Receipt).map_err(Broken::Form),
    };
    Some((kind, doc))
}

pub fn hash(bytes: &[u8]) -> [u8; 32] {
    seam::sha256(bytes)
}

pub fn charter(c: &Charter, generation: &Generation) -> Addresses {
    c.addresses(&Logics::from(generation))
}
