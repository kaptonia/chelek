use std::path::Path;
use std::time::Duration;

use chelek_literals::constants::TX_GAS_CAP;
use chelek_literals::json::{self, In, Out};
use chelek_literals::literals::SENDS_FORM;
use chelek_seal::envelope::Doc;
pub use chelek_seal::pen::{Grip, Pen};
use zikaron::json::Value;
use zikaron_anchor::{action, node, patience, rlp, rpc};
use zikaron_send::{one, sent};

use crate::act::Doing;
use crate::deploy;
use crate::fate::{self, Fate};
use crate::fault::{Fault, R};
use crate::floor;
use crate::kept::{self, Shelf};
use crate::nodes::Net;
use crate::read::{self, Reading};
use crate::said::{self, DATA_FEE, FEES_UNREAD, FOREIGN, IN_FLIGHT, OVER_GAS};
use crate::seam;
use crate::table::Table;
use crate::transport::Transport;
use crate::txs::{self, Receipt};
use crate::view::{self, At, Revert, Said, Two};

pub use zikaron_anchor::send::{Fees, Unsigned, DATA_FEE_ORACLE};
pub use zikaron_send::sent::Seal;

pub const FILE: &str = chelek_seal::rooms::SENDS;
pub const TURN: &str = chelek_seal::rooms::SENDS_TURN;
pub const BEAT: Duration = Duration::from_secs(2);
const TOLD_KEPT: usize = 256;
const RETAKES: u32 = 5;

pub trait Signer {
    fn from(&self) -> Option<[u8; 20]>;
    fn sign(&self, unsigned: &Unsigned) -> Option<(Vec<u8>, [u8; 32])>;
    fn seal_at(&self, dir: &Path) -> Option<Seal>;
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Again {
    Same,
    Another,
    Rest,
}

impl Again {
    const ALL: [(Again, &'static str); 3] = [(Again::Same, "same"), (Again::Another, "another"), (Again::Rest, "rest")];

    fn word(self) -> &'static str {
        Again::ALL.iter().find(|(a, _)| *a == self).map_or("same", |(_, w)| w)
    }

    fn of(w: &str) -> Option<Again> {
        Again::ALL.iter().find(|(_, x)| *x == w).map(|(a, _)| *a)
    }

    fn there(self) -> one::Again {
        match self {
            Again::Same => one::Again::Same,
            Again::Another => one::Again::Another,
            Again::Rest => one::Again::Rest,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct DeedKey(String);

impl DeedKey {
    pub fn new(from: &[u8; 20], chain: u64, act: &str, rest: &[String]) -> DeedKey {
        let mut s = format!("{chain} {} {act}", zikaron::hexfmt::encode(from));
        for r in rest {
            s.push_str(&format!(" {}:{r}", r.len()));
        }
        DeedKey(s)
    }

    pub fn text(&self) -> &str {
        &self.0
    }

    fn among(&self, keys: &[String]) -> bool {
        keys.contains(&self.0)
    }

    fn on(&self, from: &[u8; 20], chain: u64) -> bool {
        self.0.starts_with(&format!("{chain} {} ", zikaron::hexfmt::encode(from)))
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Deed {
    pub to: [u8; 20],
    pub value: u128,
    pub data: Vec<u8>,
    pub strict: Option<Vec<u8>>,
    pub keys: Vec<DeedKey>,
    pub again: Again,
    pub urgent: bool,
    pub by: String,
}

impl Deed {
    fn names(&self) -> Vec<String> {
        self.keys.iter().map(|k| k.0.clone()).collect()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Priced {
    pub estimate: u64,
    pub limit: u64,
    pub max_fee: u64,
    pub tip: u64,
    pub base: Option<u64>,
    pub data_fee: u128,
    pub at: u64,
}

impl Priced {
    fn fees(&self) -> Fees {
        Fees { max_fee: self.max_fee, priority: self.tip, gas_limit: self.limit, from_chain: true, data: self.data_fee }
    }

    pub fn cap_wei(&self) -> u128 {
        self.fees().cap_wei()
    }
}

pub fn limit_for(estimate: u64) -> u64 {
    capped(estimate, TX_GAS_CAP).unwrap_or(TX_GAS_CAP)
}

pub fn capped(estimate: u64, cap: u64) -> Option<u64> {
    (estimate <= cap).then(|| u64::try_from((u128::from(estimate) * 3).div_ceil(2)).unwrap_or(u64::MAX).min(cap))
}

#[derive(Clone, PartialEq, Eq)]
pub struct Veiled {
    deed: Deed,
    blank: Vec<u8>,
    estimate: u64,
}

impl std::fmt::Debug for Veiled {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Veiled").field("keys", &self.deed.keys).field("estimate", &self.estimate).finish_non_exhaustive()
    }
}

impl Veiled {
    pub fn new(deed: Deed, blank: Vec<u8>, estimate: u64) -> R<Veiled> {
        if blank.len() != deed.data.len() || blank == deed.data {
            return Err(Fault::Usage("receipt 占位的一份要与原文同长而不同".into()));
        }
        Ok(Veiled { deed, blank, estimate })
    }

    pub fn keys(&self) -> &[DeedKey] {
        &self.deed.keys
    }

    pub fn blank(&self) -> &[u8] {
        &self.blank
    }

    pub fn quote(&self, net: &Net, at: At) -> R<Priced> {
        at.on(net)?;
        let limit = capped(self.estimate, deploy::gas_cap(net.chain())).ok_or_else(|| over(net, self.estimate))?;
        let shown = &self.blank;
        priced(net, &self.deed, shown, (self.estimate, limit), at)
    }
}

fn over(net: &Net, estimate: u64) -> Fault {
    Fault::Execution(format!("{OVER_GAS} 估出的 Gas {estimate} 过了链 {} 一笔的上限 {}", net.chain(), deploy::gas_cap(net.chain())))
}

fn priced(net: &Net, deed: &Deed, shown: &[u8], (estimate, limit): (u64, u64), at: At) -> R<Priced> {
    let read = node::fee_reading(net.eps(), net.chain());
    if !read.fees.from_chain {
        return Err(Fault::Unread(format!("{FEES_UNREAD} 链 {} 的费率没有读到", net.chain())));
    }
    let fees = Fees { gas_limit: limit, ..read.fees };
    let data_fee = data_fee(net, &fees.draft(net.chain(), deed.to, deed.value, shown), at)?;
    Ok(Priced { estimate, limit, max_fee: fees.max_fee, tip: fees.priority, base: read.base, data_fee, at: at.block() })
}

pub fn price(net: &Net, from: &[u8; 20], deed: &Deed, at: At) -> Said<Priced, Revert> {
    weighed(net, from, deed, &deed.data, at)
}

fn weighed(net: &Net, from: &[u8; 20], deed: &Deed, shown: &[u8], at: At) -> Said<Priced, Revert> {
    if let Err(f) = at.on(net) {
        return Said::Unread(f);
    }
    let weighed = deed.strict.as_ref().unwrap_or(&deed.data);
    let call = view::call_value(Some(from), &deed.to, deed.value, weighed);
    let (estimate, places) = match view::estimate(net, call, deed.value, at) {
        Said::Yes(n, two) => (n, two.places()),
        Said::One(n) => (n, 1),
        Said::No(r, two) => return Said::No(r, two),
        Said::Unread(f) => return Said::Unread(f),
    };
    let Some(limit) = capped(estimate, deploy::gas_cap(net.chain())) else { return Said::Unread(over(net, estimate)) };
    match priced(net, deed, shown, (estimate, limit), at) {
        Ok(p) => Said::held(p, places),
        Err(f) => Said::Unread(f),
    }
}

fn data_fee(net: &Net, draft: &Unsigned, at: At) -> R<u128> {
    let pin = |p: &Value| match p {
        Value::Arr(xs) => Value::Arr(xs.iter().take(xs.len().saturating_sub(1)).cloned().chain([at.tag()]).collect()),
        other => other.clone(),
    };
    zikaron_anchor::send::data_fee(draft, &mut |method, params| view::pinned(net, at, method, pin(params)).map(|(v, _)| v).map_err(|f| Fault::Unread(format!("{DATA_FEE} {}", f.detail()))), &|method, _| {
        Fault::Unread(format!("{DATA_FEE} {method} 答的读不成"))
    })
}

pub fn affords(net: &Net, from: &[u8; 20], value: u128, p: &Priced) -> R<()> {
    let need = p.cap_wei().saturating_add(value);
    let at = view::height(net)?;
    let (have, single) = match view::balance(net, from, at) {
        Said::Yes(n, _) => (n, false),
        Said::One(n) => (n, true),
        Said::No((), _) => (0, false),
        Said::Unread(f) => return Err(f),
    };
    if have >= need || node::caught_up(net.eps(), net.chain(), from, have, need) >= need {
        return Ok(());
    }
    if single {
        return Err(view::alone("ETH 余额不足"));
    }
    Err(Fault::Execution(format!("funds 需要 {need} wei,只有 {have} wei")))
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Signed {
    pub nonce: u64,
    pub tx: [u8; 32],
    pub to: [u8; 20],
    pub value: u128,
    pub data: Vec<u8>,
    pub max_fee: u64,
    pub tip: u64,
    pub limit: u64,
    pub raw: Vec<u8>,
    pub keys: Vec<String>,
}

impl Signed {
    pub fn of_raw(raw: &[u8], keys: &[String]) -> Option<Signed> {
        let (2, list) = (*raw.first()?, rlp::decode_all(raw.get(1..)?)?) else { return None };
        let cells = list.list()?;
        let bytes = |i: usize| cells.get(i)?.bytes().map(|b| b.to_vec());
        let fees = Fees::of_raw(raw)?;
        Some(Signed {
            nonce: cells.get(1)?.u64()?,
            tx: zikaron::cryptox::keccak256(raw),
            to: bytes(5)?.try_into().ok()?,
            value: zikaron_anchor::send::value_of_raw(raw)?,
            data: bytes(7)?,
            max_fee: fees.max_fee,
            tip: fees.priority,
            limit: fees.gas_limit,
            raw: raw.to_vec(),
            keys: keys.to_vec(),
        })
    }

    fn fees(&self) -> Fees {
        Fees { max_fee: self.max_fee, priority: self.tip, gas_limit: self.limit, from_chain: true, data: 0 }
    }

    fn is(&self, d: &Deed) -> bool {
        self.to == d.to && self.data == d.data && (self.value == d.value || d.again == Again::Rest)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Piece {
    Did,
    Failed,
    Open,
    NotSent,
}

impl Piece {
    pub const fn word(self) -> &'static str {
        match self {
            Piece::Did => "did",
            Piece::Failed => "failed",
            Piece::Open => "open",
            Piece::NotSent => "not-sent",
        }
    }

    const fn known(self) -> Option<bool> {
        match self {
            Piece::Did => Some(true),
            Piece::Failed => Some(false),
            Piece::Open | Piece::NotSent => None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Carried {
    pub key: String,
    pub did: Option<bool>,
    pub told: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Fell {
    pub tx: [u8; 32],
    pub block: u64,
    pub ok: bool,
    pub pieces: Vec<Carried>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Row {
    pub chain: u64,
    pub from: [u8; 20],
    pub by: String,
    pub again: Again,
    pub time: u64,
    pub signed: Vec<Signed>,
    pub fell: Option<Fell>,
}

impl Row {
    fn sent(&self) -> Vec<(u64, [u8; 32])> {
        self.signed.iter().map(|s| (s.nonce, s.tx)).collect()
    }

    fn of(&self, tx: &[u8; 32]) -> Option<&Signed> {
        self.signed.iter().find(|s| s.tx == *tx)
    }

    pub fn keys(&self) -> Vec<&str> {
        let mut all: Vec<&str> = self.signed.iter().flat_map(|s| s.keys.iter().map(String::as_str)).collect();
        all.sort_unstable();
        all.dedup();
        all
    }

    fn owes(&self, keys: &[DeedKey]) -> bool {
        match &self.fell {
            None => self.signed.iter().any(|s| keys.iter().any(|k| k.among(&s.keys))),
            Some(f) => f.pieces.iter().any(|p| !p.told && keys.iter().any(|k| k.0 == p.key)),
        }
    }

    fn same(&self, o: &Row) -> bool {
        self.signed.first().map(|s| s.tx) == o.signed.first().map(|s| s.tx)
    }

    pub fn told(&self) -> bool {
        self.fell.as_ref().is_some_and(|f| f.pieces.iter().all(|p| p.told))
    }

    pub fn out(&self) -> bool {
        self.fell.is_none()
    }

    fn written(&self) -> Out {
        let hex = |b: &[u8]| Out::S(zikaron::hexfmt::encode(b));
        let mut m = vec![
            ("again", Out::S(self.again.word().into())),
            ("by", Out::S(self.by.clone())),
            ("chain", Out::N(self.chain)),
            ("from", hex(&self.from)),
            ("signed", Out::A(self.signed.iter().map(|s| Out::O(vec![("keys", Out::A(s.keys.iter().map(|k| Out::S(k.clone())).collect())), ("raw", hex(&s.raw))])).collect())),
            ("time", Out::N(self.time)),
        ];
        if let Some(f) = &self.fell {
            let piece = |p: &Carried| {
                let mut v = vec![("key", Out::S(p.key.clone())), ("told", Out::B(p.told))];
                if let Some(d) = p.did {
                    v.push(("did", Out::B(d)));
                }
                Out::O(v)
            };
            m.push(("fell", Out::O(vec![("block", Out::N(f.block)), ("ok", Out::B(f.ok)), ("pieces", Out::A(f.pieces.iter().map(piece).collect())), ("tx", hex(&f.tx))])));
        }
        Out::O(m)
    }

    fn read(v: &In) -> Option<Row> {
        let n = |x: &In, k: &str| match x.get(k) {
            Some(In::Int(n)) => u64::try_from(*n).ok(),
            _ => None,
        };
        let b = |x: &In| match x {
            In::Bool(b) => Some(*b),
            _ => None,
        };
        let s = |k: &str| v.get(k).and_then(In::as_str);
        let list = |x: &In, k: &str| x.get(k).and_then(In::as_arr).map(<[In]>::to_vec);
        let keys = |x: &In| list(x, "keys")?.iter().map(|k| k.as_str().map(str::to_string)).collect::<Option<Vec<_>>>();
        let piece = |x: &In| {
            let did = match x.get("did") {
                None => None,
                Some(d) => Some(b(d)?),
            };
            Some(Carried { key: x.get("key")?.as_str()?.to_string(), did, told: b(x.get("told")?)? })
        };
        let fell = match v.get("fell") {
            None => None,
            Some(f) => Some(Fell {
                tx: f.get("tx")?.as_str().and_then(zikaron::hexfmt::decode)?.try_into().ok()?,
                block: n(f, "block")?,
                ok: b(f.get("ok")?)?,
                pieces: list(f, "pieces")?.iter().map(piece).collect::<Option<_>>()?,
            }),
        };
        Some(Row {
            chain: n(v, "chain")?,
            from: s("from").and_then(zikaron::hexfmt::decode)?.try_into().ok()?,
            by: s("by")?.to_string(),
            again: Again::of(s("again")?)?,
            time: n(v, "time")?,
            signed: list(v, "signed")?.iter().map(|x| Signed::of_raw(&zikaron::hexfmt::decode(x.get("raw")?.as_str()?)?, &keys(x)?)).collect::<Option<_>>()?,
            fell,
        })
    }
}

fn rows_of(bytes: Option<Vec<u8>>) -> R<Vec<Row>> {
    let bad = || Fault::Unread(format!("{}{FILE}: 读不成", kept::UNKEPT));
    let Some(b) = bytes else { return Ok(Vec::new()) };
    let v = json::read(&b).map_err(|_| bad())?;
    if v.get("v").and_then(In::as_str) != Some(SENDS_FORM) {
        return Err(bad());
    }
    v.get("rows").and_then(In::as_arr).ok_or_else(bad)?.iter().map(Row::read).collect::<Option<_>>().ok_or_else(bad)
}

fn written(rows: &[Row]) -> Vec<u8> {
    json::write(&Out::O(vec![("rows", Out::A(rows.iter().map(Row::written).collect())), ("v", Out::S(SENDS_FORM.into()))]))
}

pub fn rows(shelf: &Shelf) -> R<Vec<Row>> {
    rows_of(shelf.read(Doc::TxReceipt, FILE)?)
}

fn put(shelf: &Shelf, pen: &Pen, row: &Row) -> R<()> {
    shelf.change(pen, Doc::TxReceipt, FILE, |was| {
        let mut all = rows_of(was)?;
        match all.iter_mut().find(|r| r.same(row)) {
            Some(r) => *r = row.clone(),
            None => all.push(row.clone()),
        }
        let done = all.iter().filter(|r| r.told()).count();
        let mut drop = done.saturating_sub(TOLD_KEPT);
        all.retain(|r| {
            let gone = r.told() && drop > 0;
            drop -= usize::from(gone);
            !gone
        });
        Ok((written(&all), ()))
    })
}

fn forget(shelf: &Shelf, pen: &Pen, row: &Row) -> R<()> {
    shelf.change(pen, Doc::TxReceipt, FILE, |was| {
        let mut all = rows_of(was)?;
        all.retain(|r| !r.same(row));
        Ok((written(&all), ()))
    })
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Step {
    Signing,
    Noting,
    Noted,
    Handed,
    Fell,
    Kept,
    Told,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum State {
    Fell { block: u64, ok: bool, two: Option<Two> },
    Out,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Outcome {
    pub state: State,
    pub signed: Signed,
    pub receipt: Option<Receipt>,
    pub results: Vec<(DeedKey, Piece)>,
    pub joined: bool,
    pub resumed: bool,
    pub by: String,
    pub unkept: Option<Fault>,
}

impl Outcome {
    pub fn of(&self, key: &DeedKey) -> Option<Piece> {
        self.results.iter().find(|(k, _)| k == key).map(|(_, p)| *p)
    }
}

pub struct Sending<'a> {
    pub doing: &'a Doing,
    pub net: &'a Net,
    pub machine: &'a Path,
    pub grip: &'a Grip,
    pub signer: &'a dyn Signer,
    pub wait: Duration,
    pub results: &'a dyn Fn(&Receipt, &DeedKey) -> Option<bool>,
    pub step: &'a dyn Fn(Step),
}

struct Hand<'a>(&'a dyn Signer);

impl one::PlainSigner for Hand<'_> {
    fn from(&self) -> Option<[u8; 20]> {
        self.0.from()
    }

    fn sign_plain(&self, chain: u64, to: [u8; 20], value: u128, data: &[u8], fees: Fees, nonce: u64) -> Result<(Vec<u8>, [u8; 32]), rpc::Trouble> {
        self.0.sign(&Unsigned { nonce, ..fees.draft(chain, to, value, data) }).ok_or(rpc::Trouble::Transport(rpc::Broke::Unsigned))
    }

    fn seal_at(&self, dir: &Path) -> Option<Seal> {
        self.0.seal_at(dir)
    }
}

pub fn sign_with(secret: &[u8; 32], u: &Unsigned) -> Option<(Vec<u8>, [u8; 32])> {
    u.sign(secret)
}

impl Sending<'_> {
    fn from(&self) -> R<[u8; 20]> {
        self.signer.from().ok_or_else(|| Fault::Usage("key-malformed 没有签发的钥".into()))
    }

    fn shelf(&self) -> R<&Shelf> {
        self.doing.shelf().ok_or_else(|| Fault::Usage("shelf 没有存处,意图记不下来".into()))
    }

    fn pen(&self) -> R<Pen> {
        self.grip.pen(self.doing.now()).map_err(|e| kept::no_pen(&e))
    }

    fn pen_again(&self) -> R<Pen> {
        let mut left = RETAKES;
        loop {
            match self.pen() {
                Err(_) if left > 0 => {
                    left -= 1;
                    beat(BEAT);
                }
                got => return got,
            }
        }
    }

    fn turn(&self) -> R<chelek_os::LockFile> {
        self.pen()?;
        let shelf = self.shelf()?;
        let bad = |why: String| Fault::Unread(format!("{}{TURN}: {why}", kept::UNKEPT));
        std::fs::create_dir_all(shelf.dir()).map_err(|e| bad(e.to_string()))?;
        let l = chelek_os::LockFile::open(chelek_os::owner_only(chelek_os::Options::new().read(true).write(true).create(true)), &shelf.dir().join(TURN)).map_err(|e| bad(e.to_string()))?;
        if chelek_os::lock_wait(l.file()) { Ok(l) } else { Err(bad("the lock was not taken".into())) }
    }

    pub fn send(&self, deed: &Deed, p: &Priced) -> R<Outcome> {
        self.go(deed, p, &|_| Ok(*p))
    }

    pub fn send_veiled(&self, v: &Veiled, quote: &Priced) -> R<Result<Outcome, Revert>> {
        let refused = std::cell::RefCell::new(None);
        let got = self.go(&v.deed, quote, &|from| {
            match weighed(self.net, from, &v.deed, &v.blank, view::height(self.net)?) {
                Said::Yes(p, _) | Said::One(p) => {
                    if p.cap_wei() > quote.cap_wei() {
                        affords(self.net, from, v.deed.value, &p)?;
                    }
                    Ok(p)
                }
                Said::No(r, _) => {
                    let f = Fault::Execution(format!("reverted {}", r.said));
                    *refused.borrow_mut() = Some(r);
                    Err(f)
                }
                Said::Unread(f) => Err(f),
            }
        });
        match (got, refused.into_inner()) {
            (Err(_), Some(r)) => Ok(Err(r)),
            (got, _) => got.map(Ok),
        }
    }

    pub fn answered(&self, keys: &[DeedKey]) -> R<Option<Outcome>> {
        let from = self.from()?;
        let turn = self.turn()?;
        let Some(row) = rows(self.shelf()?)?.into_iter().filter(|r| r.owes(keys)).next_back() else { return Ok(None) };
        if row.fell.is_some() {
            return self.settled(row, keys, None, None, true, true).map(Some);
        }
        match self.gone(&from, &row)? {
            Fate::Included { .. } | Fate::Reverted { .. } => {
                drop(turn);
                self.wait(row, keys, true, true).map(Some)
            }
            _ => Ok(None),
        }
    }

    pub fn clear_veiled(&self, v: &Veiled) -> R<()> {
        self.clear(&v.deed)
    }

    fn go(&self, deed: &Deed, p: &Priced, last: &dyn Fn(&[u8; 20]) -> R<Priced>) -> R<Outcome> {
        crate::mark::mark(chelek_literals::trace::Feature::A3);
        let from = self.from()?;
        let chain = self.net.chain();
        if deed.keys.is_empty() || deed.keys.iter().any(|k| !k.on(&from, chain)) {
            return Err(Fault::Usage("keys 在途键要由发起的钥与这条链起头".into()));
        }
        if deed.keys.iter().enumerate().any(|(i, k)| deed.keys[..i].contains(k)) {
            return Err(Fault::Usage("keys 一笔里两件同一把键,结果指不回是哪一件".into()));
        }
        let turn = self.turn()?;
        let shelf = self.shelf()?;
        let known = rows(shelf)?.into_iter().filter(|r| r.owes(&deed.keys)).next_back();
        let held = match known {
            Some(row) if row.fell.is_some() => return self.settled(row, &deed.keys, None, None, true, true),
            Some(row) => {
                let fate = self.gone(&from, &row)?;
                Some((row, fate))
            }
            None => self.stray(&from, deed)?,
        };
        let row = match held {
            None => self.anew(&from, deed, p, None, last)?,
            Some((row, fate)) => match fate {
                Fate::Included { .. } | Fate::Reverted { .. } => {
                    drop(turn);
                    return self.wait(row, &deed.keys, true, true);
                }
                Fate::Held { tx } => {
                    let same = row.of(&tx).is_some_and(|s| s.is(deed));
                    if !same {
                        return Err(Fault::Execution(format!("{IN_FLIGHT} 同一件事已有一笔数目不同的在路上:{}", zikaron::hexfmt::encode(&tx))));
                    }
                    put(shelf, &self.pen()?, &row)?;
                    drop(turn);
                    return self.wait(row, &deed.keys, true, false);
                }
                Fate::Unused { nonce } => self.once_more(&from, row, deed, p, nonce, last)?,
                Fate::Void => self.anew(&from, deed, p, Some(&row), last)?,
            },
        };
        drop(turn);
        self.wait(row, &deed.keys, false, false)
    }

    fn place(&self, from: &[u8; 20], to: &[u8; 20], data: &[u8]) -> R<(std::path::PathBuf, Seal)> {
        let dir = sent::place(self.machine, self.net.chain(), from, to, data);
        let seal = self.signer.seal_at(&dir).ok_or_else(|| Fault::Usage("key-malformed 没有签发的钥".into()))?;
        Ok((dir, seal))
    }

    fn stray(&self, from: &[u8; 20], deed: &Deed) -> R<Option<(Row, Fate)>> {
        let (dir, seal) = self.place(from, &deed.to, &deed.data)?;
        let unread = |e: String| Fault::Unread(format!("{}{e}", kept::UNKEPT));
        let known: Vec<[u8; 32]> = rows(self.shelf()?)?.iter().flat_map(|r| r.signed.iter().map(|s| s.tx)).collect();
        let mut signed: Vec<Signed> = Vec::new();
        for (nonce, tx) in sent::read(&dir, &seal).map_err(unread)? {
            if known.contains(&tx) {
                continue;
            }
            let raw = sent::raw_of(&dir, &seal, &zikaron::hexfmt::encode(&tx)).map_err(unread)?;
            let s = raw.as_deref().and_then(|r| Signed::of_raw(r, &deed.names())).filter(|s| s.nonce == nonce).ok_or_else(|| unread(format!("{nonce} 没有签过的原文")))?;
            signed.push(s);
        }
        while !signed.is_empty() {
            let row = self.row(from, deed, signed);
            let fate = self.gone(from, &row)?;
            let over = match fate {
                Fate::Included { tx, .. } | Fate::Reverted { tx, .. } if deed.again != Again::Same => row.of(&tx).map(|s| s.nonce),
                _ => None,
            };
            let Some(over) = over else { return Ok(Some((row, fate))) };
            self.used(from, over)?;
            let (past, left): (Vec<Signed>, Vec<Signed>) = row.signed.into_iter().partition(|s| s.nonce <= over);
            self.strike(from, &past)?;
            signed = left;
        }
        Ok(None)
    }

    fn used(&self, from: &[u8; 20], nonce: u64) -> R<()> {
        let urls = self.net.urls();
        let wanted = zikaron_anchor::endpoints::distinct_places(urls.iter().map(|u| u.for_transport())).min(2);
        let mined = self.count(from, MINED)?;
        if zikaron_anchor::endpoints::distinct_places(mined.iter().filter(|(_, n)| *n > nonce).map(|(u, _)| u.as_str())) >= wanted {
            return Ok(());
        }
        Err(Fault::Unread(format!("not-included 序号 {nonce} 上的旧笔是否已上链还不能确认:不足 {wanted} 处同说")))
    }

    fn strike(&self, from: &[u8; 20], signed: &[Signed]) -> R<()> {
        for s in signed {
            let (dir, seal) = self.place(from, &s.to, &s.data)?;
            sent::void(&dir, &seal, &[(s.nonce, s.tx)]).map_err(|e| Fault::Unread(format!("{}{e}", kept::UNKEPT)))?;
        }
        Ok(())
    }

    fn row(&self, from: &[u8; 20], deed: &Deed, signed: Vec<Signed>) -> Row {
        Row { chain: self.net.chain(), from: *from, by: deed.by.clone(), again: deed.again, time: self.doing.now(), signed, fell: None }
    }

    fn gone(&self, from: &[u8; 20], row: &Row) -> R<Fate> {
        match fate::ask(self.net, from, &row.sent()) {
            Said::Yes(f, _) | Said::One(f) => Ok(f),
            Said::No((), _) => Ok(Fate::Void),
            Said::Unread(f) => Err(Fault::Unread(format!("not-included 上一笔是否已上链还不能确认:{}", f.detail()))),
        }
    }

    fn count(&self, from: &[u8; 20], tag: &str) -> R<Vec<(String, u64)>> {
        let params = Value::Arr(vec![Value::Str(zikaron::hexfmt::encode(from)), Value::Str(tag.into())]);
        let heard = view::each(self.net, seam::M_GET_TX_COUNT, &params, |_| false)?;
        if heard.iter().all(|(_, g)| g.is_err()) {
            return Err(view::none_said(&heard));
        }
        Ok(heard.into_iter().filter_map(|(u, g)| Some((u, zikaron_anchor::tx::hex_qty(&g.ok()?)?))).collect())
    }

    fn foreign(&self, from: &[u8; 20]) -> R<Vec<u64>> {
        let mine: Vec<u64> = rows(self.shelf()?)?.iter().filter(|r| r.out() && r.chain == self.net.chain() && r.from == *from).flat_map(|r| r.signed.iter().map(|s| s.nonce)).collect();
        let mined = self.count(from, MINED)?;
        let waiting = self.count(from, WAITING)?;
        let ahead: Vec<(String, u64, u64)> = waiting.into_iter().filter_map(|(u, w)| mined.iter().find(|(m, n)| *m == u && *n < w).map(|(_, n)| (u, *n, w))).collect();
        if zikaron_anchor::endpoints::distinct_places(ahead.iter().map(|(u, _, _)| u.as_str())) < 2.min(self.net.eps().len()) {
            return Ok(Vec::new());
        }
        let from_nonce = ahead.iter().map(|(_, n, _)| *n).max().unwrap_or(0);
        let to_nonce = ahead.iter().map(|(_, _, w)| *w).max().unwrap_or(0);
        Ok((from_nonce..to_nonce).filter(|n| !mine.contains(n)).collect())
    }

    fn unblocked(&self, from: &[u8; 20], deed: &Deed) -> R<()> {
        if deed.urgent {
            return Ok(());
        }
        let theirs = self.foreign(from)?;
        if theirs.is_empty() {
            return Ok(());
        }
        Err(Fault::Unread(format!("{FOREIGN} 链 {} 上这把钥有本机不认得的在途交易,序号 {theirs:?}", self.net.chain())))
    }

    pub fn clear(&self, deed: &Deed) -> R<()> {
        let from = self.from()?;
        let mut left = self.wait;
        loop {
            match self.unblocked(&from, deed) {
                Err(Fault::Unread(d)) if d.starts_with(FOREIGN) && !left.is_zero() => left = beat(left),
                got => return got,
            }
        }
    }

    fn anew(&self, from: &[u8; 20], deed: &Deed, p: &Priced, after: Option<&Row>, last: &dyn Fn(&[u8; 20]) -> R<Priced>) -> R<Row> {
        self.unblocked(from, deed)?;
        affords(self.net, from, deed.value, p)?;
        let p = last(from)?;
        if let Some(old) = after {
            forget(self.shelf()?, &self.pen()?, old)?;
            self.strike(from, &old.signed)?;
        }
        self.through(from, deed, p.fees(), self.row(from, deed, Vec::new()))
    }

    fn once_more(&self, from: &[u8; 20], row: Row, deed: &Deed, p: &Priced, nonce: u64, last: &dyn Fn(&[u8; 20]) -> R<Priced>) -> R<Row> {
        let old = row.signed.iter().rev().find(|s| s.nonce == nonce).cloned().ok_or_else(|| Fault::Unread("not-included 那个序号上没有签过的原文".into()))?;
        affords(self.net, from, deed.value, p)?;
        let p = &last(from)?;
        if old.is(deed) && old.limit >= p.estimate {
            self.relaid(from, &row)?;
            return self.through(from, deed, p.fees(), row);
        }
        let raised = Fees::replacing(old.fees(), p.fees());
        let fees = Fees { gas_limit: old.limit.max(p.limit).min(deploy::gas_cap(self.net.chain())), ..raised };
        self.at_nonce(from, row, deed, fees, nonce)
    }

    fn relaid(&self, from: &[u8; 20], row: &Row) -> R<()> {
        let unread = |e: String| Fault::Unread(format!("{}{e}", kept::UNKEPT));
        for s in &row.signed {
            let (dir, seal) = self.place(from, &s.to, &s.data)?;
            if sent::raw_of(&dir, &seal, &zikaron::hexfmt::encode(&s.tx)).map_err(unread)?.is_none() {
                sent::land(&dir, &seal, s.nonce, &s.tx, Some(&s.raw)).map_err(|e| unread(e.to_string()))?;
            }
        }
        Ok(())
    }

    fn at_nonce(&self, from: &[u8; 20], mut row: Row, deed: &Deed, fees: Fees, nonce: u64) -> R<Row> {
        (self.step)(Step::Signing);
        let unsigned = Unsigned { nonce, ..fees.draft(self.net.chain(), deed.to, deed.value, &deed.data) };
        let (raw, tx) = self.signer.sign(&unsigned).ok_or_else(|| Fault::Usage("key-malformed 签不成".into()))?;
        let signed = Signed::of_raw(&raw, &deed.names()).filter(|s| s.tx == tx && s.nonce == nonce).ok_or_else(|| Fault::Usage("key-malformed 签出的一笔读不回".into()))?;
        let (dir, seal) = self.place(from, &deed.to, &deed.data)?;
        sent::land(&dir, &seal, nonce, &tx, Some(&raw)).map_err(|e| Fault::Unread(format!("{}{e}", kept::UNKEPT)))?;
        (self.step)(Step::Noting);
        row.signed.push(signed);
        put(self.shelf()?, &self.pen()?, &row)?;
        (self.step)(Step::Noted);
        self.hand(&raw, &tx)?;
        (self.step)(Step::Handed);
        Ok(row)
    }

    fn hand(&self, raw: &[u8], tx: &[u8; 32]) -> R<()> {
        let mut last: Option<Fault> = None;
        for u in self.net.urls() {
            let Some(mut ep) = node::endpoint_at(u.for_transport()) else { continue };
            match zikaron_anchor::send::submit(ep.as_mut(), raw, tx) {
                Ok(()) => return Ok(()),
                Err(t) => {
                    let said = node::said_trouble(u.for_transport(), &t);
                    if node::already_held(&said) {
                        return Ok(());
                    }
                    let stop = node::next_after(&said) == node::Next::Stop;
                    last = Some(said::fault_of(&said));
                    if stop {
                        break;
                    }
                }
            }
        }
        if node::tx_known(&self.net.urls(), self.net.chain(), tx) {
            return Ok(());
        }
        Err(last.unwrap_or_else(|| Fault::Transport("no-answer 没有一台节点收下这一笔".into())))
    }

    fn through(&self, from: &[u8; 20], deed: &Deed, fees: Fees, row: Row) -> R<Row> {
        let shelf = self.shelf()?;
        let hand = Hand(self.signer);
        let call = one::Call { chain: self.net.chain(), to: deed.to, value: deed.value, data: deed.data.clone(), again: deed.again.there() };
        let kept = std::cell::RefCell::new(row);
        (self.step)(Step::Signing);
        let note = |tx: &str| -> R<()> {
            (self.step)(Step::Noting);
            let (dir, seal) = self.place(from, &deed.to, &deed.data)?;
            let raw = sent::raw_of(&dir, &seal, tx).ok().flatten().ok_or_else(|| Fault::Unread(format!("{}{tx} 没有签过的原文", kept::UNKEPT)))?;
            let (as_sent, value) = one::as_sent(self.machine, &call, &hand, tx).ok_or_else(|| Fault::Unread(format!("{}{tx} 读不回", kept::UNKEPT)))?;
            let s = Signed::of_raw(&raw, &deed.names()).filter(|s| s.value == value && s.max_fee == as_sent.max_fee).ok_or_else(|| Fault::Unread(format!("{}{tx} 读不回", kept::UNKEPT)))?;
            let mut row = kept.borrow_mut();
            if row.of(&s.tx).is_none() {
                row.signed.push(s);
            }
            put(shelf, &self.pen()?, &row)?;
            (self.step)(Step::Noted);
            Ok(())
        };
        let got = one::send_noted(one::Through::Folder, self.machine, &self.net.urls(), &call, &hand, fees, Duration::ZERO, &note);
        let row = kept.into_inner();
        match got {
            Ok(f) if row.signed.is_empty() => return self.before(from, deed, &f.tx),
            Ok(_) => {}
            Err(one::Stopped::Send(t)) if t.code == said::Code::NotIncluded => {}
            Err(one::Stopped::Send(t)) => return Err(self.unsent(&row, &said::fault_of(&t))),
            Err(one::Stopped::Unnoted(f)) => return Err(f),
        }
        (self.step)(Step::Handed);
        Ok(row)
    }

    fn before(&self, from: &[u8; 20], deed: &Deed, tx: &str) -> R<Row> {
        let is = |s: &Signed| zikaron::hexfmt::encode(&s.tx).eq_ignore_ascii_case(tx);
        if let Some(r) = rows(self.shelf()?)?.into_iter().find(|r| r.signed.iter().any(is)) {
            return Ok(r);
        }
        let (dir, seal) = self.place(from, &deed.to, &deed.data)?;
        let raw = sent::raw_of(&dir, &seal, tx).ok().flatten().as_deref().and_then(|r| Signed::of_raw(r, &deed.names()));
        raw.map(|s| self.row(from, deed, vec![s])).ok_or_else(|| Fault::Unread(format!("{}{tx} 没有签过的原文", kept::UNKEPT)))
    }

    fn unsent(&self, row: &Row, why: &Fault) -> Fault {
        if row.signed.is_empty() || matches!(why, Fault::Execution(_)) { why.clone() } else { Fault::Unread(format!("not-included {}", why.detail())) }
    }

    fn wait(&self, row: Row, asked: &[DeedKey], joined: bool, resumed: bool) -> R<Outcome> {
        if row.fell.is_some() {
            return self.settled(row, asked, None, None, joined, true);
        }
        let rests = || {
            self.grip.rest();
        };
        if !resumed {
            rests();
        }
        let mut left = self.wait;
        loop {
            let mut landed = None;
            match fate::ask(self.net, &row.from, &row.sent()) {
                Said::Yes(Fate::Included { tx, block } | Fate::Reverted { tx, block }, _) | Said::One(Fate::Included { tx, block } | Fate::Reverted { tx, block }) => {
                    match self.fell(&row, asked, tx, block, joined)? {
                        Ok(o) => return Ok(Outcome { resumed, ..o }),
                        Err(f) => landed = Some(f),
                    }
                }
                _ => {}
            }
            if let (true, Some(f)) = (left.is_zero(), landed) {
                return Err(f);
            }
            if left.is_zero() {
                let signed = row.signed.last().cloned().ok_or_else(|| Fault::Unread("not-included 没有签过的一笔".into()))?;
                let results = asked.iter().map(|k| (k.clone(), if k.among(&signed.keys) { Piece::Open } else { Piece::NotSent })).collect();
                return Ok(Outcome { state: State::Out, signed, receipt: None, results, joined, resumed: false, by: row.by, unkept: None });
            }
            rests();
            left = beat(left);
        }
    }

    fn fell(&self, row: &Row, asked: &[DeedKey], tx: [u8; 32], block: u64, joined: bool) -> R<Result<Outcome, Fault>> {
        let (receipt, two) = match txs::receipt(self.net, &tx) {
            Said::Yes(r, two) => (Some(r), Some(two)),
            Said::One(r) => (Some(r), None),
            _ => (None, None),
        };
        let Some(receipt) = receipt else {
            return Ok(Err(Fault::Unread(format!("not-included {} 已上链,回执还没有读到", zikaron::hexfmt::encode(&tx)))));
        };
        let judged = |key: &String| match asked.iter().find(|k| k.0 == *key) {
            Some(k) => (self.results)(&receipt, k),
            None if !receipt.ok => Some(false),
            None => None,
        };
        let pieces: Vec<Carried> = row.of(&tx).map(|s| s.keys.iter().map(|k| Carried { key: k.clone(), did: judged(k), told: false }).collect()).unwrap_or_default();
        let undone = !receipt.ok || pieces.iter().any(|p| p.did == Some(false));
        if undone && two.is_none() {
            return Ok(Err(Fault::Unread(format!("not-included {} 只有一处说它没有成", zikaron::hexfmt::encode(&tx)))));
        }
        (self.step)(Step::Fell);
        let mut row = row.clone();
        row.fell = Some(Fell { tx, block, ok: receipt.ok, pieces });
        let shelf = self.shelf()?;
        let kept = self.pen_again().and_then(|pen| {
            if !receipt.ok {
                self.strike(&row.from, &row.signed)?;
            }
            put(shelf, &pen, &row).and_then(|()| floor::keep(shelf, &pen, row.chain, block, self.doing.now()))
        });
        floor::raise(self.net, block);
        (self.step)(Step::Kept);
        let mut o = self.settled(row, asked, two, Some(receipt), joined, true)?;
        o.unkept = kept.err();
        Ok(Ok(o))
    }

    fn settled(&self, row: Row, asked: &[DeedKey], two: Option<Two>, receipt: Option<Receipt>, joined: bool, resumed: bool) -> R<Outcome> {
        let f = row.fell.clone().ok_or_else(|| Fault::Usage("fell 还没有上链".into()))?;
        let signed = row.of(&f.tx).cloned().ok_or_else(|| Fault::Unread("not-included 上链的一笔没有原文".into()))?;
        let receipt = receipt.or_else(|| txs::receipt(self.net, &f.tx).yes().cloned());
        let piece = |k: &DeedKey| {
            let Some(p) = f.pieces.iter().find(|p| p.key == k.0) else { return Piece::NotSent };
            match p.did.or_else(|| receipt.as_ref().and_then(|r| (self.results)(r, k))) {
                Some(true) => Piece::Did,
                Some(false) => Piece::Failed,
                None => Piece::Open,
            }
        };
        let results = asked.iter().map(|k| (k.clone(), piece(k))).collect();
        Ok(Outcome { state: State::Fell { block: f.block, ok: f.ok, two }, signed, receipt, results, joined, resumed, by: row.by, unkept: None })
    }

    pub fn told(&self, o: &Outcome) -> R<()> {
        if matches!(o.state, State::Fell { .. }) {
            self.shelf()?.change(&self.pen_again()?, Doc::TxReceipt, FILE, |was| {
                let mut all = rows_of(was)?;
                let fell = all.iter_mut().filter_map(|r| r.fell.as_mut()).find(|f| f.tx == o.signed.tx);
                for p in fell.into_iter().flat_map(|f| f.pieces.iter_mut()) {
                    if let Some(did) = o.results.iter().find(|(k, _)| k.0 == p.key).and_then(|(_, x)| x.known()) {
                        (p.did, p.told) = (Some(did), true);
                    }
                }
                Ok((written(&all), ()))
            })?;
        }
        (self.step)(Step::Told);
        Ok(())
    }

    pub fn raise(&self, tx: &[u8; 32], p: &Priced) -> R<Outcome> {
        let from = self.from()?;
        let turn = self.turn()?;
        let row = rows(self.shelf()?)?.into_iter().find(|r| r.out() && r.of(tx).is_some()).ok_or_else(|| Fault::Usage("not-held 本机没有这一笔在途".into()))?;
        let old = row.signed.last().cloned().ok_or_else(|| Fault::Usage("not-held 本机没有这一笔在途".into()))?;
        let keys: Vec<DeedKey> = old.keys.iter().cloned().map(DeedKey).collect();
        match self.gone(&from, &row)? {
            Fate::Included { .. } | Fate::Reverted { .. } => {
                drop(turn);
                return self.wait(row, &keys, true, true);
            }
            Fate::Void => return Err(Fault::Execution("nonce-used 这一笔的序号已被别的一笔用掉".into())),
            Fate::Held { .. } | Fate::Unused { .. } => {}
        }
        let deed = Deed { to: old.to, value: old.value, data: old.data.clone(), strict: None, keys, again: row.again, urgent: true, by: row.by.clone() };
        let now = Fees::replacing(old.fees(), p.fees());
        let fees = Fees { gas_limit: old.limit, data: p.data_fee, ..now };
        let row = self.at_nonce(&from, row, &deed, fees, old.nonce)?;
        drop(turn);
        self.wait(row, &deed.keys, false, false)
    }
}

fn beat(left: Duration) -> Duration {
    let b = BEAT.min(left);
    action::after_a_beat(patience::waited(b), || ());
    left.saturating_sub(b)
}

pub fn whole(r: &Receipt, _: &DeedKey) -> Option<bool> {
    Some(r.ok)
}

pub const MINED: &str = "latest";
pub const WAITING: &str = "pending";

pub fn row_on_host(table: &Table, host: &str) -> Option<String> {
    table.list.iter().find(|row| seam::parse_url(row).is_ok_and(|u| u.host.eq_ignore_ascii_case(host.trim()))).cloned()
}

fn nonce<T: Transport>(t: &T, table: &Table, who: &str, at: &str) -> R<(u64, Reading)> {
    seam::need_address(who)?;
    let r = read::read_agreed(t, table, seam::M_GET_TX_COUNT, vec![Out::S(who.to_string()), Out::S(at.to_string())])?;
    Ok((seam::read_quantity(&read::as_str(&r)?)?, r))
}

pub fn pending_nonce<T: Transport>(t: &T, table: &Table, who: &str) -> R<(u64, Reading)> {
    nonce(t, table, who, WAITING)
}

pub fn settled_nonce<T: Transport>(t: &T, table: &Table, who: &str, at: &str) -> R<(u64, Reading)> {
    nonce(t, table, who, at)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TipFrom {
    Chain,
    Fallback,
}

impl TipFrom {
    pub const fn word(self) -> &'static str {
        match self {
            TipFrom::Chain => "chain",
            TipFrom::Fallback => "fallback",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Suggested {
    pub cap: String,
    pub tip: String,
    pub tip_from: TipFrom,
}

pub fn suggested_fees<T: Transport>(_t: &T, table: &Table) -> R<Suggested> {
    let net = Net::of_table(table)?;
    let r = node::fee_reading(net.eps(), net.chain());
    if !r.fees.from_chain {
        return Err(Fault::Unread(format!("{FEES_UNREAD} 链 {} 的费率没有读到", net.chain())));
    }
    Ok(Suggested { cap: r.fees.max_fee.to_string(), tip: r.fees.priority.to_string(), tip_from: TipFrom::Chain })
}

pub fn price_of<T: Transport>(t: &T, table: &Table) -> R<(String, Reading)> {
    let r = read::read_agreed(t, table, seam::M_GAS_PRICE, vec![])?;
    Ok((seam::read_big_decimal(&read::as_str(&r)?)?, r))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_limit_is_half_as_much_again_and_never_over_one_transaction_s_line() {
        for (estimate, want) in [(0, 0), (1, 2), (21_000, 31_500), (11_184_810, 16_777_215), (11_184_811, 16_777_216), (12_000_000, 16_777_216), (16_777_216, 16_777_216)] {
            assert_eq!(capped(estimate, TX_GAS_CAP), Some(want), "{estimate}");
        }
        assert_eq!((capped(16_777_217, TX_GAS_CAP), capped(u64::MAX, u64::MAX)), (None, Some(u64::MAX)), "victim: a founder whose charter does not fit one transaction, and who pays for finding out");
        assert_eq!(limit_for(150_000), 225_000, "victim: one whose call needs more than an anchoring's gas, signed with too little");
    }

    #[test]
    fn a_key_tells_its_cells_apart_however_they_are_written() {
        let k = |r: &[&str]| DeedKey::new(&[1; 20], 10, "transfer", &r.iter().map(|s| s.to_string()).collect::<Vec<_>>());
        assert_ne!(k(&["a b", "c"]), k(&["a", "b c"]));
        assert_ne!(k(&["a"]), k(&["a", ""]));
        assert!(k(&[]).on(&[1; 20], 10) && !k(&[]).on(&[1; 20], 1) && !k(&[]).on(&[2; 20], 10));
    }

    #[test]
    fn a_row_reads_back_and_one_that_does_not_is_refused_whole() {
        let fees = Fees { max_fee: 9, priority: 1, gas_limit: 31_500, from_chain: true, data: 0 };
        let (raw, tx) = Unsigned { nonce: 4, ..fees.draft(10, [3; 20], u128::from(u64::MAX) + 1, &[1, 2]) }.sign(&[5; 32]).expect("signed");
        let s = Signed::of_raw(&raw, &["a".into(), "b".into()]).expect("reads");
        assert_eq!((s.nonce, s.tx, s.to, s.value, s.data.as_slice(), s.max_fee, s.tip, s.limit), (4, tx, [3; 20], u128::from(u64::MAX) + 1, &[1u8, 2][..], 9, 1, 31_500));
        let mut r = Row { chain: 10, from: [1; 20], by: "person".into(), again: Again::Rest, time: 7, signed: vec![s], fell: None };
        assert_eq!(rows_of(Some(written(std::slice::from_ref(&r)))), Ok(vec![r.clone()]));
        let k = |s: &str| [DeedKey(s.into())];
        assert!(r.owes(&k("a")) && r.owes(&k("b")) && !r.owes(&k("c")));
        r.fell = Some(Fell { tx, block: 9, ok: true, pieces: vec![Carried { key: "a".into(), did: Some(true), told: true }, Carried { key: "b".into(), did: None, told: false }] });
        assert!(!r.told() && !r.owes(&k("a")) && r.owes(&k("b")), "victim: one told of the second coin only, and to whom the first is then paid twice");
        let b = written(std::slice::from_ref(&r));
        assert_eq!(rows_of(Some(b.clone())), Ok(vec![r]));
        let t = String::from_utf8(b).expect("text");
        for bad in [t.replace("sends/1", "sends/2"), t.replace("\"again\":\"rest\"", "\"again\":\"other\""), t.replace("0x02f8", "0x01f8"), "{}".into()] {
            assert!(rows_of(Some(bad.into_bytes())).is_err(), "victim: one whose record of sent transactions a fault damaged, taken as an empty one and sent again");
        }
        assert_eq!(rows_of(None), Ok(Vec::new()));
    }
}
