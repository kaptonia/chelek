use std::collections::{BTreeMap, BTreeSet};

use chelek_chain::act::Doing;
use chelek_chain::fault::Fault as Unread;
use chelek_chain::finality::{self, Event, Fact, Final, NotFinal, Stands};
use chelek_chain::logs::{self, Log, Topics};
use chelek_chain::view::{self, Said};
use chelek_chain::{At, Net};
use chelek_literals::trace::{mark, Feature};
use chelek_literals::u256::U256;
use chelek_rules::book::{Freeze, Lock};
use chelek_rules::gate::{Backed, Finality, Minting, Order, Unexecuted};
use chelek_rules::issue::Proposed;
use chelek_rules::motion::{Recorded, State};
use chelek_rules::note::Note;
use chelek_rules::read::{Read, Word};

use crate::abi::{self, Val};
use crate::act::Homes;
use crate::ask::{by_two, denies, firm, one, twice, Addr, Batch, Given, Hears, Question};
use crate::company::{book_open, records};
use crate::motion::Reading;
use crate::sol::{self, Ev};
use crate::views::{book as v, company};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct OpenBook {
    chain: u64,
    company: Addr,
    at: Addr,
    alone: Option<bool>,
    sure: bool,
}

impl OpenBook {
    pub fn chain(&self) -> u64 {
        self.chain
    }

    pub fn company(&self) -> Addr {
        self.company
    }

    pub fn at(&self) -> Addr {
        self.at
    }

    pub fn alone(&self) -> Option<bool> {
        self.alone
    }

    pub fn sure(&self) -> bool {
        self.sure
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Shop {
    Open(OpenBook),
    Shut,
    Unread(Unread),
}

pub(crate) fn alone(net: &Net, h: &Homes, at: At) -> Option<bool> {
    firm(records(net, h, at)).known().map(|m| m.is_empty())
}

pub fn shop(net: &Net, h: &Homes, at: At) -> Shop {
    mark(Feature::A5);
    let open = |sure| Shop::Open(OpenBook { chain: net.chain(), company: h.at, at: h.organs.book, alone: alone(net, h, at), sure });
    match book_open(net, h, at) {
        Said::Yes(true, _) => open(true),
        Said::Yes(false, _) | Said::No(..) => Shop::Shut,
        Said::One(true) => open(false),
        Said::One(false) => Shop::Unread(Unread::Unread("single 只有一处答:交易簿的代码".into())),
        Said::Unread(f) => Shop::Unread(f),
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Bid {
    pub id: u64,
    pub bidder: Addr,
    pub payer: Addr,
    pub token: Addr,
    pub price: U256,
    pub seats: U256,
    pub until: u128,
    pub posted: u128,
    pub signers: Vec<Addr>,
}

impl Bid {
    pub fn rules(&self) -> chelek_rules::book::Bid {
        chelek_rules::book::Bid { price: self.price, seats: self.seats, until: self.until, signers: self.signers.clone(), posted: self.posted }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Held {
    pub lock: Lock,
    pub payer: Addr,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Counts {
    pub bids: Read<u64>,
    pub locks: Read<u64>,
    pub freezes: Read<u64>,
}

const NOBODY: Addr = [0; 20];

fn n(w: U256) -> u128 {
    Word(w).count()
}

pub(crate) fn narrow(w: U256) -> Option<u64> {
    let [n, 0, 0, 0] = w.0 else { return None };
    Some(n)
}

fn id(n: u64) -> U256 {
    U256::from_u64(n)
}

pub fn counts(net: &Net, h: &Homes, at: At) -> Counts {
    let o = &h.organs.book;
    let mut b = Batch::default();
    let (x, y, z) = (b.put(v::bid_count(o)), b.put(v::lock_count(o)), b.put(v::freeze_count(o)));
    let a = b.go(net, at);
    let of = |s| a.known(s).known().copied().and_then(narrow).into();
    Counts { bids: of(&x), locks: of(&y), freezes: of(&z) }
}

pub fn bids(net: &Net, h: &Homes, ids: &[u64], at: At) -> Vec<(u64, Read<Option<Bid>>)> {
    let o = &h.organs.book;
    let mut b = Batch::default();
    let rows: Vec<_> = ids.iter().map(|i| (*i, b.put(v::bid_of(o, id(*i))), b.put(v::signers_of(o, id(*i))))).collect();
    let a = b.go(net, at);
    rows.into_iter()
        .map(|(i, bid, signers)| {
            let got = match (denies(a.of(&bid), |b| b.0 == NOBODY), a.known(&signers)) {
                (Read::Is((NOBODY, ..)), _) => Read::Is(None),
                (Read::Is((bidder, payer, token, price, seats, until, posted)), Read::Is(signers)) => Read::Is(Some(Bid { id: i, bidder, payer, token, price, seats, until: n(until), posted: n(posted), signers })),
                _ => Read::Unread,
            };
            (i, got)
        })
        .collect()
}

pub fn locks(net: &Net, h: &Homes, ids: &[u64], at: At) -> Vec<(u64, Read<Option<Held>>)> {
    let o = &h.organs.book;
    let mut b = Batch::default();
    let rows: Vec<_> = ids.iter().map(|i| (*i, b.put(v::lock_of(o, id(*i))), b.put(v::terms_of(o, id(*i))))).collect();
    let a = b.go(net, at);
    rows.into_iter()
        .map(|(i, lock, terms)| {
            let got = match (denies(a.of(&lock), |l| l.0 == NOBODY), a.known(&terms)) {
                (Read::Is((NOBODY, ..)), _) => Read::Is(None),
                (Read::Is((payer, token, amount, payee, deal, signers, until, live, paid)), Read::Is((seats, buyer, bid, posted))) => {
                    narrow(bid).map(|bid| Some(Held { payer, lock: Lock { id: i, token, amount, payee, deal, signers, until: n(until), live, paid, seats, buyer, bid, posted: n(posted) } })).into()
                }
                _ => Read::Unread,
            };
            (i, got)
        })
        .collect()
}

pub fn lock(net: &Net, h: &Homes, i: u64, at: At) -> Read<Option<Held>> {
    locks(net, h, &[i], at).pop().map_or(Read::Unread, |(_, l)| l)
}

fn each<T>(rows: Vec<(u64, Read<T>)>) -> Read<Vec<T>> {
    rows.into_iter().map(|(_, r)| if let Read::Is(x) = r { Some(x) } else { None }).collect::<Option<Vec<T>>>().into()
}

pub fn unbroken<T>(rows: Vec<(u64, Read<Option<T>>)>) -> Read<Vec<T>> {
    match each(rows) {
        Read::Is(l) => l.into_iter().collect::<Option<Vec<T>>>().into(),
        _ => Read::Unread,
    }
}

pub struct Side<'a> {
    pub net: &'a Net,
    pub doing: &'a Doing,
    pub homes: Homes,
    pub at: At,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Behind<'a> {
    Sale { lock: Option<&'a Held>, freeze: &'a Freeze },
    Minting { lock: Option<&'a Held>, id: u64 },
}

#[derive(Debug)]
pub struct Settled {
    deal: [u8; 32],
    chain: u64,
    proof: Final,
}

impl Settled {
    pub fn is_of(&self, deal: &[u8; 32]) -> bool {
        self.deal == *deal && self.proof.holds()
    }

    pub fn chain(&self) -> u64 {
        self.chain
    }
}

#[derive(Debug)]
pub struct Standing {
    pub backed: Read<Backed>,
    pub settled: Option<Settled>,
    pub why: Option<NotFinal>,
}

impl Side<'_> {
    pub fn now(&self) -> Read<u128> {
        view::now(self.net, self.at).ok().map(u128::from).into()
    }

    fn logs(&self, who: Addr, kinds: &[Ev], place: usize, any: &[[u8; 32]]) -> Option<(Vec<Log>, bool)> {
        let topics = Topics::of(&kinds.iter().map(Ev::topic0).collect::<Vec<_>>()).and_then(|t| t.at(place, any)).ok()?;
        let from = self.net.standard_from().ok()?;
        let r = logs::of(self.doing, self.net, &[who], &topics, from, self.at, &mut |_| true).ok()?;
        let whole = r.complete();
        Some((r.logs, whole))
    }

    pub fn tied(&self, freeze: u64) -> Read<Option<u64>> {
        let got = firm(view::slot(self.net, &self.homes.organs.book, self.homes.generation.slots.tied(freeze), self.at));
        match got {
            Read::Is(w) => narrow(U256::from_be(&w)).map(|n| (n != 0).then_some(n)).into(),
            _ => Read::Unread,
        }
    }

    pub fn ties(&self, of: &[Freeze], hears: Hears) -> Read<Vec<(u64, u64)>> {
        let mut out = Vec::new();
        for f in of {
            match self.tied(f.id) {
                Read::Is(None) => {}
                Read::Unread if hears == Hears::Shown => {}
                Read::Is(Some(n)) => match lock(self.net, &self.homes, n, self.at) {
                    Read::Is(Some(k)) if k.lock.deal == f.deal && k.lock.bid != 0 && k.lock.seats == f.seats => out.push((f.id, n)),
                    _ => return Read::Unread,
                },
                _ => return Read::Unread,
            }
        }
        Read::Is(out)
    }

    fn standing_rows(&self, ids: &[u64], hears: Hears) -> Vec<(u64, Read<Option<Freeze>>)> {
        let o = &self.homes.organs.book;
        let mut b = Batch::default();
        let rows: Vec<_> = ids.iter().map(|i| (*i, b.put(v::freeze_of(o, id(*i))))).collect();
        let a = b.go(self.net, self.at);
        rows.into_iter()
            .map(|(i, s)| {
                let got = match hears.read(a.of(&s), |f| f.0 == NOBODY) {
                    Read::Is((NOBODY, ..)) => Read::Is(None),
                    Read::Is((seller, to, seats, deal, signers, until, live)) => Read::Is(Some(Freeze { id: i, seller, to, seats, deal, signers, until: n(until), live, moved: if live { Read::Moot } else { Read::Unread } })),
                    _ => Read::Unread,
                };
                (i, got)
            })
            .collect()
    }

    fn how_each_ended(&self, all: &mut [&mut Freeze]) {
        let now = self.now();
        let mut left = Vec::new();
        for f in all.iter_mut().filter(|f| !f.live) {
            f.moved = match (self.tied(f.id), now) {
                (Read::Is(Some(n)), _) => match lock(self.net, &self.homes, n, self.at) {
                    Read::Is(Some(k)) => Read::Is(k.lock.paid),
                    _ => Read::Unread,
                },
                (_, Read::Is(now)) if now <= f.until => Read::Is(true),
                _ => Read::Unread,
            };
            if f.moved == Read::Unread {
                left.push(id(f.id).to_be());
            }
        }
        if left.is_empty() {
            return;
        }
        let Some((logs, _)) = self.logs(self.homes.organs.book, &[sol::book::EV_RELEASED, sol::book::EV_THAWED], 1, &left) else { return };
        for f in all.iter_mut().filter(|f| !f.live && f.moved == Read::Unread) {
            let told = logs.iter().find(|l| l.topics.get(1) == Some(&id(f.id).to_be()));
            f.moved = told.map(|l| l.topics.first() == Some(&sol::book::EV_RELEASED.topic0())).into();
        }
    }

    pub fn freezes(&self, ids: &[u64]) -> Vec<(u64, Read<Option<Freeze>>)> {
        let mut rows = self.standing_rows(ids, Hears::Shown);
        let mut ended: Vec<&mut Freeze> = rows.iter_mut().filter_map(|(_, r)| if let Read::Is(Some(f)) = r { Some(f) } else { None }).collect();
        self.how_each_ended(&mut ended);
        rows
    }

    pub fn freeze(&self, i: u64) -> Read<Option<Freeze>> {
        self.freezes(&[i]).pop().map_or(Read::Unread, |(_, f)| f)
    }

    pub fn holds(&self, deal: &[u8; 32], hears: Hears) -> Read<Vec<Freeze>> {
        mark(Feature::A5);
        let said = one(self.net, v::freeze_count(&self.homes.organs.book), self.at);
        let sure = by_two(&said);
        let Read::Is(count) = hears.read(said, U256::is_zero) else { return Read::Unread };
        let Some(count) = narrow(count) else { return Read::Unread };
        let rows = self.standing_rows(&(1..=count).collect::<Vec<_>>(), hears);
        let Read::Is(mut all) = unbroken(rows) else { return Read::Unread };
        all.retain(|f| f.deal == *deal);
        if all.is_empty() && !sure {
            return Read::Unread;
        }
        self.how_each_ended(&mut all.iter_mut().collect::<Vec<_>>());
        Read::Is(all)
    }

    pub fn noted(&self, deal: &[u8; 32], hears: Hears) -> Read<Vec<u64>> {
        let (c, o) = (&self.homes.at, &self.homes.organs.book);
        let said = one(self.net, company::proposal_count(c), self.at);
        let mut sure = by_two(&said);
        let Read::Is(count) = hears.read(said, U256::is_zero) else { return Read::Unread };
        let Some(count) = narrow(count) else { return Read::Unread };
        let mut b = Batch::default();
        let rows: Vec<_> = (0..count).map(|i| (i, b.put(company::calls_of(c, id(i))), b.put(company::issue_of(c, id(i))))).collect();
        let a = b.go(self.net, self.at);
        let mut out = Vec::new();
        for (i, calls, issue) in &rows {
            let brought = a.of(issue);
            let two = by_two(&brought);
            let (Read::Is(calls), Read::Is(issue)) = (hears.read(a.of(calls), |_| false), hears.read(brought, |_| false)) else { return Read::Unread };
            if Note::mints(&calls, &issue, o) == Some(*deal) {
                out.push(*i);
            } else {
                sure &= two || calls.first().and_then(|c| Note::deal_on(c, o)) != Some(*deal);
            }
        }
        if out.is_empty() && !sure { Read::Unread } else { Read::Is(out) }
    }

    pub fn unexecuted(&self) -> Read<Vec<Unexecuted>> {
        let c = &self.homes.at;
        let (Read::Is(count), Read::Is(now)) = (twice(one(self.net, company::proposal_count(c), self.at)), self.now()) else { return Read::Unread };
        let Some(count) = narrow(count) else { return Read::Unread };
        let mut b = Batch::default();
        let rows: Vec<_> = (0..count).map(|i| (i, b.put(company::proposal_of(c, id(i))), b.put(company::calls_of(c, id(i))))).collect();
        let a = b.go(self.net, self.at);
        let mut out = Vec::new();
        for (i, p, calls) in &rows {
            let (Read::Is(p), Read::Is(calls)) = (a.twice(p), a.twice(calls)) else { return Read::Unread };
            if matches!(p.record.state, Recorded::Pending | Recorded::Final) && p.record.expiry >= now {
                out.push(Unexecuted { id: *i, expiry: p.record.expiry, calls });
            }
        }
        Read::Is(out)
    }

    fn whole<T>(&self, to: Addr, q: Question<T>) -> Result<Stands, NotFinal> {
        match view::call(self.net, &to, q.data(), self.at) {
            Said::Yes(reads, _) | Said::One(reads) => Ok(Stands { to, data: q.data().to_vec(), reads }),
            Said::No(..) => Err(NotFinal::Unread(Unread::Execution("reverted 这一读被合约拒了".into()))),
            Said::Unread(f) => Err(NotFinal::Unread(f)),
        }
    }

    fn fact(&self, who: Addr, ev: Ev, rest: &[[u8; 32]], data: &[Val], views: Vec<Stands>) -> Result<Fact, NotFinal> {
        let topics: Vec<[u8; 32]> = [&[ev.topic0()][..], rest].concat();
        let not_seen = || NotFinal::Unread(Unread::Unread(format!("logs 没有读到 {} 的那一笔", ev.name)));
        let (logs, _) = self.logs(who, &[ev], 1, &rest[..1]).ok_or_else(not_seen)?;
        let data = abi::encode(data);
        let of_this = |l: &&Log| l.topics == topics && l.data == data;
        let tx = logs.iter().find(of_this).ok_or_else(not_seen)?.tx;
        Ok(Fact { tx, events: vec![Event { address: who, topics, data }], views })
    }

    fn of_lock(&self, k: &Held) -> Result<Fact, NotFinal> {
        let (o, l) = (self.homes.organs.book, &k.lock);
        let until = U256([l.until as u64, (l.until >> 64) as u64, 0, 0]);
        let views = vec![self.whole(o, v::lock_of(&o, id(l.id)))?, self.whole(o, v::terms_of(&o, id(l.id)))?];
        self.fact(o, sol::book::EV_LOCKED, &[id(l.id).to_be(), l.deal], &[k.payer.val(), l.token.val(), l.amount.val(), l.payee.val(), until.val()], views)
    }

    fn of_freeze(&self, f: &Freeze) -> Result<Fact, NotFinal> {
        let o = self.homes.organs.book;
        let until = U256([f.until as u64, (f.until >> 64) as u64, 0, 0]);
        self.fact(o, sol::book::EV_FROZEN, &[id(f.id).to_be(), f.deal, logs::indexed(&f.seller)], &[f.to.val(), f.seats.val(), until.val()], vec![self.whole(o, v::freeze_of(&o, id(f.id)))?])
    }

    fn of_minting(&self, i: u64) -> Result<Fact, NotFinal> {
        let c = self.homes.at;
        let views = vec![self.whole(c, company::proposal_of(&c, id(i)))?, self.whole(c, company::standing(&c))?];
        self.fact(c, sol::company::EV_FINALIZED, &[id(i).to_be()], &[], views)
    }

    pub fn backed(&self, what: &Behind<'_>) -> Standing {
        mark(Feature::A5);
        let (on, held) = match what {
            Behind::Sale { lock, freeze } => (freeze.id, *lock),
            Behind::Minting { lock, id } => (*id, *lock),
        };
        let facts = || -> Result<Vec<Fact>, NotFinal> {
            let first = match what {
                Behind::Sale { freeze, .. } => self.of_freeze(freeze)?,
                Behind::Minting { id, .. } => self.of_minting(*id)?,
            };
            Ok(held.map(|k| self.of_lock(k)).transpose()?.into_iter().chain([first]).collect())
        };
        let got = facts().and_then(|f| finality::stand(self.net, &f));
        let said = |said| Read::Is(Backed { id: on, lock: held.map(|k| k.lock.id), said });
        match got {
            Ok(proof) => {
                let deal = held.map(|k| k.lock.deal);
                Standing { backed: said(Finality::Whole), settled: deal.map(|deal| Settled { deal, chain: self.net.chain(), proof }), why: None }
            }
            Err(e) => {
                let backed = match &e {
                    NotFinal::Waiting { .. } => said(Finality::Waiting),
                    NotFinal::OneAnswer { .. } => said(Finality::OneNode),
                    NotFinal::Differ { .. } | NotFinal::Unlike { .. } => said(Finality::NodesDiffer),
                    NotFinal::Unread(_) => Read::Unread,
                };
                Standing { backed, settled: None, why: Some(e) }
            }
        }
    }

    pub fn placed(&self, bid: u64) -> Read<U256> {
        let of = |kind: Ev| self.logs(self.homes.organs.book, &[kind], 1, &[id(bid).to_be()]);
        let first = of(sol::book::EV_BID_PLACED).and_then(|(l, _)| Some(seats_in(l.first()?, sol::book::EV_BID_PLACED, 4)?));
        first.into()
    }

    pub fn filled(&self, bid: u64) -> Read<U256> {
        let Some((l, whole)) = self.logs(self.homes.organs.book, &[sol::book::EV_FILLED], 1, &[id(bid).to_be()]) else { return Read::Unread };
        let each: Option<Vec<U256>> = l.iter().map(|l| seats_in(l, sol::book::EV_FILLED, 3)).collect();
        let sum = |all: Vec<U256>| all.into_iter().fold(U256::ZERO, |a, b| a.overflowing_add(&b).0);
        each.filter(|_| whole).map(sum).into()
    }

    pub fn withdrawn(&self, bid: u64) -> Read<bool> {
        match self.logs(self.homes.organs.book, &[sol::book::EV_WITHDRAWN], 1, &[id(bid).to_be()]) {
            Some((l, _)) if !l.is_empty() => Read::Is(true),
            Some((_, true)) => Read::Is(false),
            _ => Read::Unread,
        }
    }
}

fn seats_in(l: &Log, kind: Ev, column: usize) -> Option<U256> {
    let got = crate::event::decode(&l.topics, &l.data).ok().filter(|g| g.name == kind.name)?;
    got.at(column).ok()?.word().ok().map(|w| U256::from_be(&w))
}

pub fn order_of(k: &Held, bid: Option<&Bid>, tied: Option<&Freeze>) -> Read<Order> {
    let l = &k.lock;
    let signers = if l.is_subscription() { Some(l.signers.clone()) } else { tied.map(|f| f.signers.clone()) };
    let Some(signers) = signers else { return Read::Unread };
    if let Some(b) = bid {
        return Read::Is(Order { token: b.token, price: b.price, seats: l.seats, buyer: b.bidder, signers });
    }
    let each = narrow(l.seats).filter(|n| *n != 0).map(|n| l.amount.div_rem_small(n)).filter(|(_, rest)| *rest == 0);
    each.map(|(price, _)| Order { token: l.token, price, seats: l.seats, buyer: l.buyer, signers }).into()
}

pub fn proposed(r: &Reading, state: State) -> Read<Proposed> {
    match &r.motion.record {
        Read::Is(p) => Read::Is(Proposed { id: r.motion.id, state, is_final: p.state == Recorded::Final, deadline: p.deadline }),
        _ => Read::Unread,
    }
}

pub fn minting(r: &Reading, state: State) -> Read<Minting> {
    if !r.twice {
        return Read::Unread;
    }
    match (proposed(r, state), &r.motion.record, &r.motion.calls, &r.motion.issue) {
        (Read::Is(said), Read::Is(p), Read::Is(calls), Read::Is(issue)) => Read::Is(Minting { said, expiry: p.expiry, calls: calls.clone(), issue: issue.clone(), share: p.share }),
        _ => Read::Unread,
    }
}

pub fn indexed(rows: Vec<(u64, Read<Option<Held>>)>) -> Read<BTreeMap<u64, Held>> {
    match unbroken(rows) {
        Read::Is(l) => Read::Is(l.into_iter().map(|k| (k.lock.id, k)).collect()),
        _ => Read::Unread,
    }
}

pub fn mine(net: &Net, to: &Addr, keys: &BTreeSet<Addr>, at: At) -> Read<bool> {
    twice(crate::succession::current(net, to, at)).known().map(|k| keys.contains(k)).into()
}
