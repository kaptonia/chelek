use chelek::json::Value;
use chelek::{hexfmt, seam};
use chelek_literals::literals::DOC_CHARTER;

use crate::address;
use crate::schedule::{offset_of, window_of, Schedule, WORDS};
use crate::token::{Fault, Token};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Holder {
    pub holder: [u8; 20],
    pub seats: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Draft {
    pub chain: u64,
    pub schedule: Schedule,
    pub holders: Vec<Holder>,
    pub predecessor: Option<[u8; 20]>,
    pub statement: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Charter {
    pub hash: [u8; 32],
    pub seats: u64,
    pub said: Draft,
}

impl Charter {
    pub fn founding(&self) -> [u8; 32] {
        address::founding_digest(self.said.chain, &self.hash, self.seats, &self.said.schedule, &self.said.holders)
    }

    pub fn addresses(&self, logics: &address::Logics) -> address::Addresses {
        address::addresses(&self.founding(), logics)
    }
}

const REQUIRED: [&str; 8] = ["v", "chain", "seats", "window", "offset", "mask", "holders", "statement_md"];
const PREDECESSOR: &str = "predecessor";

type Members<'a> = &'a [(String, Value)];

fn members<'a>(v: &'a Value, required: &[&str], optional: &[&str], tokens: [Token; 3]) -> Result<Members<'a>, Token> {
    let [shape, missing, closed] = tokens;
    let Value::Obj(ms) = v else { return Err(shape) };
    if required.iter().any(|k| !ms.iter().any(|(m, _)| m == k)) {
        return Err(missing);
    }
    if ms.iter().any(|(m, _)| !required.contains(&m.as_str()) && !optional.contains(&m.as_str())) {
        return Err(closed);
    }
    Ok(ms)
}

fn get<'a>(ms: Members<'a>, key: &str) -> &'a Value {
    ms.iter().find(|(k, _)| k == key).map_or(&Value::Null, |(_, v)| v)
}

fn hexed<const N: usize>(v: &Value) -> Option<[u8; N]> {
    let text = v.as_str().filter(|s| if N == 20 { hexfmt::is_hex20(s) } else { hexfmt::is_hex32(s) })?;
    hexfmt::decode(text)?.try_into().ok()
}

fn address_of(v: &Value) -> Option<[u8; 20]> {
    hexed::<20>(v).filter(|a| a.iter().any(|b| *b != 0))
}

fn at_least_one(v: &Value) -> Option<u64> {
    v.as_int().filter(|n| *n > 0)
}

fn schedule(ms: Members<'_>) -> Result<Schedule, Fault> {
    let window = window_of(get(ms, "window").as_int().ok_or(Token::Window)?)?;
    let offset = offset_of(get(ms, "offset").as_int().ok_or(Token::Offset)?)?;
    let words = get(ms, "mask").as_arr().filter(|a| a.len() == WORDS).ok_or(Token::Mask)?;
    let mask: Vec<[u8; 32]> = words.iter().enumerate().map(|(i, w)| hexed::<32>(w).ok_or(Fault::at(Token::MaskWord, i))).collect::<Result<_, _>>()?;
    Schedule::of(window, offset, &mask)
}

fn holder(v: &Value) -> Result<Holder, Token> {
    let ms = members(v, &["holder", "seats"], &[], [Token::Holder, Token::HolderMissing, Token::HolderClosed])?;
    let holder = address_of(get(ms, "holder")).ok_or(Token::HolderAddress)?;
    let seats = at_least_one(get(ms, "seats")).ok_or(Token::HolderSeats)?;
    Ok(Holder { holder, seats })
}

fn roster(v: &Value, seats: u64) -> Result<Vec<Holder>, Fault> {
    let list = v.as_arr().filter(|a| !a.is_empty()).ok_or(Token::Holders)?;
    let holders: Vec<Holder> = list.iter().enumerate().map(|(i, h)| holder(h).map_err(|t| Fault::at(t, i))).collect::<Result<_, _>>()?;
    let mut seen = std::collections::HashSet::with_capacity(holders.len());
    if let Some(i) = holders.iter().position(|h| !seen.insert(h.holder)) {
        return Err(Fault::at(Token::DupHolder, i));
    }
    if holders.iter().map(|h| u128::from(h.seats)).sum::<u128>() != u128::from(seats) {
        return Err(Token::Sum.into());
    }
    Ok(holders)
}

pub fn check(bytes: &[u8]) -> Result<Charter, Fault> {
    let read = seam::accept(bytes);
    let v = read?;
    let ms = members(&v, &REQUIRED, &[PREDECESSOR], [Token::Charter, Token::Missing, Token::Closed])?;
    if get(ms, "v").as_str() != Some(DOC_CHARTER) {
        return Err(Token::V.into());
    }
    let chain = get(ms, "chain").as_int().ok_or(Token::Chain)?;
    let seats = get(ms, "seats");
    let seats = at_least_one(seats).ok_or(Token::Seats)?;
    let schedule = schedule(ms)?;
    let holders = roster(get(ms, "holders"), seats)?;
    let predecessor = match ms.iter().find(|(k, _)| k == PREDECESSOR) {
        Some((_, p)) => Some(address_of(p).ok_or(Token::Predecessor)?),
        None => None,
    };
    let statement = get(ms, "statement_md").as_str().ok_or(Token::Statement)?.to_string();
    Ok(Charter { hash: seam::sha256(bytes), seats, said: Draft { chain, schedule, holders, predecessor, statement } })
}

pub fn compose(draft: &Draft) -> Result<(Vec<u8>, Charter), Fault> {
    let text = |bytes: &[u8]| Value::Str(hexfmt::encode(bytes));
    let seats = draft.holders.iter().map(|h| u128::from(h.seats)).sum::<u128>();
    let seats = u64::try_from(seats).map_err(|_| Token::Seats)?;
    let row = |k: &str, v: Value| (k.to_string(), v);
    let mut ms = vec![
        row("v", Value::Str(DOC_CHARTER.to_string())),
        row("chain", Value::Int(draft.chain)),
        row("seats", Value::Int(seats)),
        row("window", Value::Int(draft.schedule.window())),
        row("offset", Value::Int(draft.schedule.offset())),
        row("mask", Value::Arr(draft.schedule.words().iter().map(|w| text(w)).collect())),
        row("holders", Value::Arr(draft.holders.iter().map(|h| Value::Obj(vec![row("holder", text(&h.holder)), row("seats", Value::Int(h.seats))])).collect())),
        row("statement_md", Value::Str(draft.statement.clone())),
    ];
    if let Some(p) = &draft.predecessor {
        ms.push(row(PREDECESSOR, text(p)));
    }
    let bytes = seam::write(&Value::Obj(ms));
    check(&bytes).map(|c| (bytes, c))
}
