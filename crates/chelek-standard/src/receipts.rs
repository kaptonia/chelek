use std::collections::BTreeSet;

use chelek::cryptox::is_low_s;
use chelek_chain::act::Doing;
use chelek_chain::fault::Fault as Unread;
use chelek_chain::logs::{self, Log, Topics};
use chelek_chain::txs::{self, Tx};
use chelek_chain::view::Said;
use chelek_chain::{At, Net};
use chelek_literals::trace::{mark, Feature};
use chelek_literals::u256::U256;
use chelek_rules::note::Note;
use chelek_rules::read::Read;
use chelek_rules::receipt::{DealName, Receipt};

use crate::act::Homes;
use crate::ask::{known, one, Addr, Batch};
use crate::sol::{self, Fun};
use crate::views::{book, company};

pub const SHOWS: [Fun; 3] = [sol::book::RELEASE, sol::book::MINT, sol::book::COLLECT];

const LEN: usize = 65;

type Bytes32 = [u8; 32];

fn place(b: &[u8], at: usize) -> Option<usize> {
    let word: Bytes32 = b.get(at..at.checked_add(32)?)?.try_into().ok()?;
    let [n, 0, 0, 0] = U256::from_be(&word).0 else { return None };
    usize::try_from(n).ok()
}

pub fn second(data: &[u8]) -> Option<Vec<Vec<u8>>> {
    let four = data.get(..4)?;
    if !SHOWS.iter().any(|f| f.selector() == *four) {
        return None;
    }
    let b = &data[4..];
    let list = place(b, 32)?;
    let n = place(b, list)?;
    let heads = list.checked_add(32)?;
    if n > b.len().checked_sub(heads)? / 32 {
        return None;
    }
    (0..n)
        .map(|i| {
            let at = heads.checked_add(place(b, heads + i * 32)?)?;
            let from = at.checked_add(32)?;
            Some(b.get(from..from.checked_add(place(b, at)?)?)?.to_vec())
        })
        .collect()
}

pub fn shows(to: &Addr, data: &[u8]) -> bool {
    let t = Tx { block: None, from: [0; 20], to: Some(*to), value: 0, input: data.to_vec() };
    txs::calls_of(&t).iter().any(|(_, d)| second(d).is_none_or(|s| !s.is_empty()) && d.get(..4).is_some_and(|four| SHOWS.iter().any(|f| f.selector() == *four)))
}

fn sound(sig: &[u8]) -> Option<Receipt> {
    let whole: [u8; LEN] = sig.try_into().ok()?;
    ((27..=28).contains(&whole[64]) && is_low_s(whole[32..64].try_into().ok()?)).then_some(Receipt(whole))
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Gathered {
    pub deal: DealName,
    pub signers: Vec<Addr>,
    pub held: Vec<Option<Receipt>>,
}

impl Gathered {
    pub fn new(deal: DealName, signers: Vec<Addr>, held: Vec<Option<Receipt>>) -> Gathered {
        let good = |i: usize| held.get(i).copied().flatten().filter(|r| deal.signed_by(r) == Some(signers[i]));
        let held = (0..signers.len()).map(good).collect();
        Gathered { deal, signers, held }
    }

    pub fn add(&mut self, r: &Receipt) -> Option<usize> {
        let who = self.deal.signed_by(r)?;
        let at = self.signers.iter().position(|s| *s == who)?;
        self.held[at].get_or_insert(*r);
        Some(at)
    }

    pub fn missing(&self) -> Vec<Addr> {
        self.deal.missing(&self.signers, &self.held)
    }

    pub fn whole(&self) -> Option<Vec<Vec<u8>>> {
        let all: Option<Vec<Vec<u8>>> = self.held.iter().map(|h| h.map(|r| r.0.to_vec())).collect();
        all.filter(|l| !l.is_empty())
    }

    pub fn from_input(&mut self, at: &Addr, t: &Tx) -> bool {
        let before = self.missing().len();
        for (_, data) in txs::calls_of(t).iter().filter(|(to, _)| to == at) {
            for r in second(data).unwrap_or_default().iter().filter_map(|s| sound(s)) {
                self.add(&r);
            }
        }
        if !self.missing().is_empty() {
            for w in t.input.windows(LEN) {
                if let Some(r) = sound(w) {
                    self.add(&r);
                }
            }
        }
        self.missing().len() < before
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Shown {
    Whole,
    NotTaken,
    None,
    Unread(Unread),
}

fn stands_on_it(net: &Net, h: &Homes, signers: &[Addr], l: &Log, at: At) -> Option<bool> {
    let id = U256::from_be(l.topics.get(1)?);
    let named = |r: Read<Vec<Addr>>| r.known().map(|s| s == signers);
    let o = &h.organs.book;
    match l.topics.first()? {
        t if *t == sol::book::EV_RELEASED.topic0() => named(known(one(net, book::freeze_of(o, id), at).map(|f| f.4))),
        t if *t == sol::book::EV_MINT_FIRED.topic0() => {
            let calls = known(one(net, company::calls_of(&h.at, id), at));
            calls.known().map(|c| c.first().and_then(|c| Note::as_the_book_reads(c, o)).is_some_and(|n| n.signers == signers))
        }
        _ => named(known(one(net, book::lock_of(o, id), at).map(|k| k.5))),
    }
}

pub fn from_the_chain(doing: &Doing, net: &Net, h: &Homes, of: &mut Gathered, from: u64, at: At) -> Shown {
    mark(Feature::A5);
    let kinds = [sol::book::EV_RELEASED, sol::book::EV_MINT_FIRED, sol::book::EV_COLLECTED].map(|e| e.topic0());
    let topics = match Topics::of(&kinds).and_then(|t| t.at(2, &[of.deal.0])) {
        Ok(t) => t,
        Err(f) => return Shown::Unread(f),
    };
    let read = match logs::of(doing, net, &[h.organs.book], &topics, from, at, &mut |_| true) {
        Ok(r) => r,
        Err(f) => return Shown::Unread(f),
    };
    let mut tried = BTreeSet::new();
    let mut unread = None;
    let mut shown = false;
    for l in read.logs.iter().filter(|l| tried.insert(l.tx)) {
        match txs::transaction(net, &l.tx) {
            Said::Yes(t, _) | Said::One(t) => {
                of.from_input(&h.organs.book, &t);
            }
            Said::No(..) => unread = Some(Unread::Unread("not-reached 节点没有这一笔".into())),
            Said::Unread(f) => unread = Some(f),
        }
        if !of.missing().is_empty() {
            match stands_on_it(net, h, &of.signers, l, at) {
                Some(it) => shown |= it,
                None => unread = Some(Unread::Unread("logs 这一条凭的是谁的签收没有读到".into())),
            }
        }
        if of.missing().is_empty() {
            break;
        }
    }
    match unread {
        _ if of.missing().is_empty() => Shown::Whole,
        _ if shown => Shown::NotTaken,
        Some(f) => Shown::Unread(f),
        None if read.complete() => Shown::None,
        None => Shown::Unread(Unread::Unread("logs 这一段还没有读全".into())),
    }
}

pub fn same_digest(net: &Net, h: &Homes, deal: &DealName, at: At) -> Read<bool> {
    let o = &h.organs.book;
    let mut b = Batch::default();
    let (d, r) = (b.put(book::receipt_domain(o)), b.put(book::receipt_digest(o, deal.0)));
    let a = b.go(net, at);
    match (a.known(&d), a.known(&r)) {
        (Read::Is(d), Read::Is(r)) => Read::Is(d == DealName::domain() && r == deal.digest()),
        _ => Read::Unread,
    }
}
