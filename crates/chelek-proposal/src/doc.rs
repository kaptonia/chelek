use std::collections::HashSet;
use std::hash::Hash;

use chelek::json::Value;
use chelek::{hexfmt, seam};
use chelek_literals::literals::{DOC_PROPOSAL, KIND_ATTACHMENT};
use chelek_literals::names::{self, Kind, Refused};
use chelek_literals::u256::U256;

use crate::act::{Act, Call, Minted, Propose};
use crate::token::{Fault, Token};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Document {
    pub sha256: [u8; 32],
    pub kind: String,
    pub name: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Issue {
    pub holder: [u8; 20],
    pub payer: [u8; 20],
    pub seats: u64,
    pub amount: U256,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Draft {
    pub chain: u64,
    pub window: Option<u64>,
    pub calls: Vec<Call>,
    pub documents: Vec<Document>,
    pub token: Option<[u8; 20]>,
    pub share: Option<U256>,
    pub issue: Option<Vec<Issue>>,
    pub tags: Vec<String>,
    pub note: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Proposal {
    pub hash: [u8; 32],
    pub said: Draft,
}

impl Draft {
    pub fn act(&self) -> Act {
        let issue = self.issue.iter().flatten().map(|e| Minted { holder: e.holder, payer: e.payer, seats: U256::from_u64(e.seats), amount: e.amount }).collect();
        Act { calls: self.calls.clone(), token: self.token.unwrap_or_default(), share: self.share.unwrap_or(U256::ZERO), issue }
    }

    pub fn within(&mut self, window: u64, shortest: u64) {
        self.window = (window != shortest).then_some(window);
    }

    pub fn department(&mut self, name: &str) -> Result<(), Refused> {
        let tag = names::encode(Kind::Department, name)?;
        if !self.tags.contains(&tag) {
            self.tags.push(tag);
        }
        Ok(())
    }

    pub fn attach(&mut self, name: &str, bytes: &[u8]) -> Result<(), Refused> {
        self.original(KIND_ATTACHMENT, name, bytes)
    }

    pub fn original(&mut self, kind: &str, name: &str, bytes: &[u8]) -> Result<(), Refused> {
        let name = names::encode(Kind::Attachment, name)?;
        let sha256 = seam::sha256(bytes);
        if !self.documents.iter().any(|d| d.sha256 == sha256) {
            self.documents.push(Document { sha256, kind: kind.to_string(), name });
        }
        Ok(())
    }
}

impl Proposal {
    pub fn digest(&self) -> [u8; 32] {
        self.said.act().digest(self.said.chain, self.said.window.unwrap_or(0))
    }

    pub fn propose(&self) -> Propose {
        let window = self.said.window;
        Propose { window: window.unwrap_or(0), act: self.said.act(), file_hash: self.hash }
    }
}

const REQUIRED: [&str; 6] = ["v", "chain", "calls", "documents", "tags", "note_md"];
const OPTIONAL: [&str; 4] = ["window", "token", "share", "issue"];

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

fn at<'a>(ms: Members<'a>, key: &str) -> Option<&'a Value> {
    ms.iter().find(|(k, _)| k == key).map(|(_, v)| v)
}

fn get<'a>(ms: Members<'a>, key: &str) -> &'a Value {
    at(ms, key).unwrap_or(&Value::Null)
}

fn maybe<T>(ms: Members<'_>, key: &str, token: Token, read: impl Fn(&Value) -> Option<T>) -> Result<Option<T>, Token> {
    at(ms, key).map(|v| read(v).ok_or(token)).transpose()
}

fn nonzero<const N: usize>(v: &Value) -> Option<[u8; N]> {
    let text = v.as_str().filter(|s| if N == 20 { hexfmt::is_hex20(s) } else { hexfmt::is_hex32(s) })?;
    let bytes: [u8; N] = hexfmt::decode(text)?.try_into().ok()?;
    bytes.iter().any(|b| *b != 0).then_some(bytes)
}

fn at_least_one(v: &Value) -> Option<u64> {
    v.as_int().filter(|n| *n > 0)
}

fn dec256(v: &Value) -> Option<U256> {
    v.as_str().filter(|s| s.len() <= 78).and_then(U256::from_dec)
}

fn hexbytes(v: &Value) -> Option<Vec<u8>> {
    v.as_str().filter(|s| hexfmt::is_lower_bytes(s)).and_then(hexfmt::decode)
}

fn text(v: &Value) -> Option<String> {
    v.as_str().filter(|s| !s.is_empty()).map(str::to_string)
}

fn call(v: &Value) -> Result<Call, Token> {
    let ms = members(v, &["to", "value", "data"], &[], [Token::Call, Token::CallMissing, Token::CallClosed])?;
    let to = nonzero(get(ms, "to")).ok_or(Token::CallTo)?;
    let value = match dec256(get(ms, "value")) {
        read => read.ok_or(Token::CallValue)?,
    };
    Ok(Call { to, value, data: hexbytes(get(ms, "data")).ok_or(Token::CallData)? })
}

fn document(v: &Value) -> Result<Document, Token> {
    let ms = members(v, &["sha256", "kind", "name"], &[], [Token::Document, Token::DocumentMissing, Token::DocumentClosed])?;
    let sha256 = nonzero(get(ms, "sha256")).ok_or(Token::DocumentSha256)?;
    let kind = text(get(ms, "kind")).filter(|k| !k.contains(' ')).ok_or(Token::DocumentKind)?;
    Ok(Document { sha256, kind, name: text(get(ms, "name")).ok_or(Token::DocumentName)? })
}

fn issue(v: &Value) -> Result<Issue, Token> {
    let ms = members(v, &["holder", "payer", "seats", "amount"], &[], [Token::Issue, Token::IssueMissing, Token::IssueClosed])?;
    let holder = nonzero(get(ms, "holder")).ok_or(Token::IssueHolder)?;
    let payer = nonzero(get(ms, "payer")).ok_or(Token::IssuePayer)?;
    let seats = at_least_one(get(ms, "seats")).ok_or(Token::IssueSeats)?;
    Ok(Issue { holder, payer, seats, amount: dec256(get(ms, "amount")).ok_or(Token::IssueAmount)? })
}

fn each<T>(v: &Value, shape: Token, of: impl Fn(&Value) -> Result<T, Token>) -> Result<Vec<T>, Fault> {
    let list = v.as_arr().ok_or(shape)?;
    list.iter().enumerate().map(|(i, e)| of(e).map_err(|t| Fault::at(t, i))).collect()
}

fn apart<T, K: Eq + Hash>(list: &[T], token: Token, key: impl Fn(&T) -> K) -> Result<(), Fault> {
    let mut seen = HashSet::with_capacity(list.len());
    match list.iter().position(|e| !seen.insert(key(e))) {
        Some(i) => Err(Fault::at(token, i)),
        None => Ok(()),
    }
}

pub fn check(bytes: &[u8]) -> Result<Proposal, Fault> {
    let v = seam::accept(bytes)?;
    let ms = members(&v, &REQUIRED, &OPTIONAL, [Token::Proposal, Token::Missing, Token::Closed])?;
    if get(ms, "v").as_str() != Some(DOC_PROPOSAL) {
        return Err(Token::V.into());
    }
    let chain = get(ms, "chain").as_int().ok_or(Token::Chain)?;
    let window = maybe(ms, "window", Token::Window, at_least_one)?;
    let calls = each(get(ms, "calls"), Token::Calls, call)?;
    let documents = each(get(ms, "documents"), Token::Documents, document)?;
    apart(&documents, Token::DupDocument, |d| d.sha256)?;
    let token = maybe(ms, "token", Token::TokenAddress, nonzero)?;
    let share = maybe(ms, "share", Token::Share, dec256)?;
    if token.is_some() != share.is_some() {
        return Err(Token::Contribution.into());
    }
    let issue = match at(ms, "issue") {
        None => None,
        Some(v) => {
            if v.as_arr().is_none_or(Vec::is_empty) {
                return Err(Token::Issues.into());
            }
            if token.is_none() {
                return Err(Token::IssueToken.into());
            }
            let list = each(v, Token::Issues, issue)?;
            apart(&list, Token::DupIssue, |e| e.holder)?;
            Some(list)
        }
    };
    if share.is_some_and(|s| s.is_zero()) && issue.is_none() {
        return Err(Token::ShareZero.into());
    }
    if calls.is_empty() && token.is_none() {
        return Err(Token::Empty.into());
    }
    let tags = each(get(ms, "tags"), Token::Tags, |t| match text(t) {
        read => read.ok_or(Token::Tag),
    })?;
    let note = get(ms, "note_md").as_str().ok_or(Token::Note)?.to_string();
    Ok(Proposal { hash: seam::sha256(bytes), said: Draft { chain, window, calls, documents, token, share, issue, tags, note } })
}

pub fn compose(draft: &Draft) -> Result<(Vec<u8>, Proposal), Fault> {
    let hex = |b: &[u8]| Value::Str(hexfmt::encode(b));
    let dec = |n: &U256| Value::Str(n.to_dec());
    let obj = |rows: Vec<(&str, Value)>| Value::Obj(rows.into_iter().map(|(k, v)| (k.to_string(), v)).collect());
    let str = |s: &str| Value::Str(s.to_string());
    let mut rows = vec![
        ("v", str(DOC_PROPOSAL)),
        ("chain", Value::Int(draft.chain)),
        ("calls", Value::Arr(draft.calls.iter().map(|c| obj(vec![("to", hex(&c.to)), ("value", dec(&c.value)), ("data", hex(&c.data))])).collect())),
        ("documents", Value::Arr(draft.documents.iter().map(|d| obj(vec![("sha256", hex(&d.sha256)), ("kind", str(&d.kind)), ("name", str(&d.name))])).collect())),
        ("tags", Value::Arr(draft.tags.iter().map(|t| str(t)).collect())),
        ("note_md", str(&draft.note)),
    ];
    rows.extend(draft.window.map(|w| ("window", Value::Int(w))));
    rows.extend(draft.token.as_ref().map(|t| ("token", hex(t))));
    rows.extend(draft.share.as_ref().map(|s| ("share", dec(s))));
    rows.extend(draft.issue.as_ref().map(|list| {
        let one = |e: &Issue| obj(vec![("holder", hex(&e.holder)), ("payer", hex(&e.payer)), ("seats", Value::Int(e.seats)), ("amount", dec(&e.amount))]);
        ("issue", Value::Arr(list.iter().map(one).collect()))
    }));
    let bytes = seam::write(&obj(rows));
    check(&bytes).map(|p| (bytes, p))
}
