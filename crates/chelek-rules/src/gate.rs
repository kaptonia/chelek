use std::collections::{BTreeMap, BTreeSet};
use std::sync::OnceLock;

use chelek_literals::law::STRUCTURAL;
use chelek_literals::u256::U256;
use chelek_proposal::act::selector;
use chelek_proposal::{Call, Minted};

use crate::book::{counted, Freeze, Held, Holds, Lock, Wanted};
use crate::copies::{Gap, Register, Verdict};
use crate::issue::{farthest, Proposed};
use crate::note::Note;
use crate::read::{more, times, At, Read, SEATS_MAX};
use crate::receipt::DealName;
use crate::ruler::{other_note, paying_note, APART, HOUR, MARGIN};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Order {
    pub token: At,
    pub price: U256,
    pub seats: U256,
    pub buyer: At,
    pub signers: Vec<At>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Finality {
    Whole,
    Waiting,
    OneNode,
    NodesDiffer,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Backed {
    pub id: u64,
    pub lock: Option<u64>,
    pub said: Finality,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Minting {
    pub said: Proposed,
    pub expiry: u128,
    pub calls: Vec<Call>,
    pub issue: Vec<Minted>,
    pub share: U256,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Unexecuted {
    pub id: u64,
    pub expiry: u128,
    pub calls: Vec<Call>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Leg {
    pub company: At,
    pub book: At,
    pub now: Read<u128>,
    pub to: At,
    pub mine: Read<bool>,
    pub sellers: Vec<At>,
    pub ties: Read<Vec<(u64, u64)>>,
    pub freezes: Read<Vec<Freeze>>,
    pub mintings: Read<Vec<Minting>>,
    pub standing: Read<Option<u64>>,
    pub successor: Read<Option<At>>,
    pub unexecuted: Read<Vec<Unexecuted>>,
    pub seats: Read<u128>,
    pub window: Read<u64>,
    pub backed: Read<Backed>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Trade {
    Sale,
    Subscription,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Signing {
    pub trade: Trade,
    pub paying: u64,
    pub lock: Read<Lock>,
    pub order: Read<Order>,
    pub wallet: At,
    pub payee_takes: Read<bool>,
    pub register: Register,
    pub legs: BTreeMap<u64, Leg>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Unfit {
    Issue,
    Share,
    Call,
    Until,
    Subscription,
    Seats,
}

impl Unfit {
    pub const ALL: [Unfit; 6] = [Unfit::Issue, Unfit::Share, Unfit::Call, Unfit::Until, Unfit::Subscription, Unfit::Seats];

    pub const fn word(self) -> &'static str {
        match self {
            Unfit::Issue => "issue",
            Unfit::Share => "share",
            Unfit::Call => "call",
            Unfit::Until => "until",
            Unfit::Subscription => "subscription",
            Unfit::Seats => "seats",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Subscribed<'a> {
    pub deal: [u8; 32],
    pub to: At,
    pub seats: U256,
    pub signers: &'a [At],
    pub until: u128,
    pub paying: bool,
}

pub fn unfit(m: &Minting, book: &At, of: &Subscribed<'_>, seats: u128) -> Vec<Unfit> {
    let mut out = Vec::new();
    let one = matches!(m.issue.as_slice(), [e] if e.holder == of.to && e.payer == *book && e.seats == of.seats && e.amount.is_zero());
    if !one {
        out.push(Unfit::Issue);
    }
    if !m.share.is_zero() {
        out.push(Unfit::Share);
    }
    let note = match m.calls.as_slice() {
        [c] if c.value.is_zero() => Note::as_written(c, book),
        _ => None,
    };
    if !note.as_ref().is_some_and(|n| n.deal == of.deal && n.signers == of.signers) {
        out.push(Unfit::Call);
    }
    let until = if of.paying { paying_note(of.until) } else { other_note(of.until) };
    if !note.is_some_and(|n| n.last() == until && (!of.paying || until >= m.expiry)) {
        out.push(Unfit::Until);
    }
    if of.paying && of.until < m.expiry.saturating_add(APART) {
        out.push(Unfit::Subscription);
    }
    if more(&of.seats, &U256::from_u64(u64::try_from(u128::from(SEATS_MAX).saturating_sub(seats)).unwrap_or(0))) {
        out.push(Unfit::Seats);
    }
    out
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Refusal {
    Unread(u64),
    NotLocked,
    NotFrozen(u64),
    FreezeOver(u64),
    NotReady(u64),
    Expired(u64),
    TimeShort(u64),
    SignersDiffer(u64),
    CopiesApart,
    Closed(u64),
    Closing(u64),
    Misshapen(u64),
    SeatsDiffer,
    TermShort,
    SeatsOver(u64),
    WalletRefuses,
    SellerRefuses,
    Waiting(u64),
    OneNode(u64),
    NodesDiffer(u64),
}

impl Refusal {
    pub const fn row(self) -> u8 {
        match self {
            Refusal::Unread(_) => 0,
            Refusal::NotLocked => 1,
            Refusal::NotFrozen(_) | Refusal::FreezeOver(_) => 2,
            Refusal::NotReady(_) | Refusal::Expired(_) => 3,
            Refusal::TimeShort(_) => 4,
            Refusal::SignersDiffer(_) => 5,
            Refusal::CopiesApart => 6,
            Refusal::Closed(_) | Refusal::Closing(_) => 7,
            Refusal::Misshapen(_) => 8,
            Refusal::SeatsDiffer => 9,
            Refusal::TermShort => 10,
            Refusal::SeatsOver(_) => 11,
            Refusal::WalletRefuses | Refusal::SellerRefuses => 12,
            Refusal::Waiting(_) | Refusal::OneNode(_) | Refusal::NodesDiffer(_) => 13,
        }
    }

    pub const fn word(self) -> &'static str {
        match self {
            Refusal::Unread(_) => "unread",
            Refusal::NotLocked => "not-locked",
            Refusal::NotFrozen(_) => "not-frozen",
            Refusal::FreezeOver(_) => "freeze-over",
            Refusal::NotReady(_) => "not-ready",
            Refusal::Expired(_) => "expired",
            Refusal::TimeShort(_) => "time-short",
            Refusal::SignersDiffer(_) => "signers-differ",
            Refusal::CopiesApart => "copies-apart",
            Refusal::Closed(_) => "closed",
            Refusal::Closing(_) => "closing",
            Refusal::Misshapen(_) => "misshapen",
            Refusal::SeatsDiffer => "seats-differ",
            Refusal::TermShort => "term-short",
            Refusal::SeatsOver(_) => "seats-over",
            Refusal::WalletRefuses => "wallet-refuses",
            Refusal::SellerRefuses => "seller-refuses",
            Refusal::Waiting(_) => "waiting",
            Refusal::OneNode(_) => "one-node",
            Refusal::NodesDiffer(_) => "nodes-differ",
        }
    }

    pub const fn chain(self) -> Option<u64> {
        match self {
            Refusal::Unread(c)
            | Refusal::NotFrozen(c)
            | Refusal::FreezeOver(c)
            | Refusal::NotReady(c)
            | Refusal::Expired(c)
            | Refusal::TimeShort(c)
            | Refusal::SignersDiffer(c)
            | Refusal::Closed(c)
            | Refusal::Closing(c)
            | Refusal::Misshapen(c)
            | Refusal::SeatsOver(c)
            | Refusal::Waiting(c)
            | Refusal::OneNode(c)
            | Refusal::NodesDiffer(c) => Some(c),
            _ => None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Gate {
    pub refusals: Vec<Refusal>,
    pub on: BTreeMap<u64, u64>,
    pub sign_before: Option<u128>,
    pub short_window: Vec<u64>,
}

impl Gate {
    pub fn may_sign(&self) -> bool {
        self.refusals.is_empty()
    }
}

fn names_successor(calls: &[Call], company: &At) -> bool {
    static FOUR: OnceLock<Option<[u8; 4]>> = OnceLock::new();
    let four = FOUR.get_or_init(|| STRUCTURAL.iter().find(|s| s.starts_with("setSuccessor")).map(|s| selector(s)));
    calls.iter().any(|c| c.to == *company && c.selector() == *four)
}

struct Walk<'a> {
    of: &'a Signing,
    lock: &'a Lock,
    order: &'a Order,
    signers: &'a [At],
    out: BTreeSet<Refusal>,
    on: BTreeMap<u64, u64>,
    ends: Vec<u128>,
}

impl Walk<'_> {
    fn money(&mut self) {
        let (s, k, o) = (self.of, self.lock, self.order);
        let book = s.legs.get(&s.paying).map(|l| l.book);
        let paid_to_company = s.trade == Trade::Sale || k.payee == s.wallet;
        let subscribes = (s.trade == Trade::Subscription) == k.is_subscription();
        let priced = times(&o.price, &o.seats) == Some(k.amount);
        let named = book.map(|b| DealName::of(s.paying, &b, k.id).0) == Some(k.deal);
        let same = k.token == o.token && k.seats == o.seats && k.buyer == o.buyer;
        if !(k.live && subscribes && paid_to_company && priced && named && same && !self.signers.is_empty()) {
            self.out.insert(Refusal::NotLocked);
        }
    }

    fn sale(&mut self, chain: u64, leg: &Leg) -> Option<()> {
        let now = *leg.now.known()?;
        let paying = chain == self.of.paying;
        let want = Wanted { deal: self.lock.deal, to: leg.to, seats: self.order.seats, signers: self.signers };
        let of = Holds { list: leg.freezes.known()?, ties: paying.then_some(&leg.ties), lock: self.lock.id, sellers: &leg.sellers };
        let refusal = match counted(&of, &want, now)? {
            _ if !*leg.mine.known()? => Refusal::NotFrozen(chain),
            Held::Yes(f) => {
                self.on.insert(chain, f.id);
                self.ends(chain, now, if paying { f.until.min(self.lock.until) } else { f.until });
                return Some(());
            }
            Held::Over(_) | Held::Moved(_) => Refusal::FreezeOver(chain),
            Held::OtherSigners => Refusal::SignersDiffer(chain),
            Held::No => Refusal::NotFrozen(chain),
        };
        self.out.insert(refusal);
        Some(())
    }

    fn subscription(&mut self, chain: u64, leg: &Leg) -> Option<()> {
        let now = *leg.now.known()?;
        let (all, standing) = (leg.mintings.known()?, *leg.standing.known()?);
        let said: Vec<Proposed> = all.iter().map(|m| m.said).collect();
        let Some(m) = farthest(&said, standing).and_then(|p| all.iter().find(|m| m.said.id == p.id)) else {
            self.out.insert(Refusal::NotReady(chain));
            return Some(());
        };
        self.on.insert(chain, m.said.id);
        if now > m.expiry {
            self.out.insert(Refusal::Expired(chain));
        } else if !m.said.stands(standing) {
            self.out.insert(Refusal::NotReady(chain));
        }
        let seats = *leg.seats.known()?;
        let of = Subscribed { deal: self.lock.deal, to: leg.to, seats: self.order.seats, signers: self.signers, until: self.lock.until, paying: chain == self.of.paying };
        for u in unfit(m, &leg.book, &of, seats) {
            self.out.insert(match u {
                Unfit::Subscription => Refusal::TermShort,
                Unfit::Seats => Refusal::SeatsOver(chain),
                _ => Refusal::Misshapen(chain),
            });
        }
        if !*leg.mine.known()? {
            self.out.insert(Refusal::Misshapen(chain));
        }
        let note = m.calls.first().and_then(|c| Note::as_the_book_reads(c, &leg.book));
        if note.as_ref().is_some_and(|n| n.signers != self.signers) {
            self.out.insert(Refusal::SignersDiffer(chain));
        }
        self.ends(chain, now, note.map_or(m.expiry, |n| n.last().min(m.expiry)));
        Some(())
    }

    fn ends(&mut self, chain: u64, now: u128, end: u128) {
        self.ends.push(end);
        if now.saturating_add(MARGIN) >= end {
            self.out.insert(Refusal::TimeShort(chain));
        }
    }

    fn company(&mut self, chain: u64, leg: &Leg) -> Option<()> {
        if leg.successor.known()?.is_some() {
            self.out.insert(Refusal::Closed(chain));
        }
        let now = *leg.now.known()?;
        if leg.unexecuted.known()?.iter().any(|p| p.expiry >= now && names_successor(&p.calls, &leg.company)) {
            self.out.insert(Refusal::Closing(chain));
        }
        let Some(on) = self.on.get(&chain).copied() else { return leg.window.known().map(|_| ()) };
        let lock = (chain == self.of.paying).then_some(self.lock.id);
        let backed = *leg.backed.known()?;
        let of_this = backed.id == on && (lock.is_none() || backed.lock == lock);
        match if of_this { backed.said } else { Finality::Waiting } {
            Finality::Whole => {}
            Finality::Waiting => drop(self.out.insert(Refusal::Waiting(chain))),
            Finality::OneNode => drop(self.out.insert(Refusal::OneNode(chain))),
            Finality::NodesDiffer => drop(self.out.insert(Refusal::NodesDiffer(chain))),
        }
        leg.window.known().map(|_| ())
    }

    fn leg(&mut self, chain: u64, leg: &Leg) -> Option<()> {
        match self.of.trade {
            Trade::Sale => self.sale(chain, leg),
            Trade::Subscription => self.subscription(chain, leg),
        }?;
        self.company(chain, leg)
    }

    fn whole(&mut self) {
        let s = self.of;
        if self.signers != self.order.signers.as_slice() || (s.trade == Trade::Subscription && self.lock.signers != self.order.signers) {
            self.out.insert(Refusal::SignersDiffer(s.paying));
        }
        match s.register.verdict {
            Verdict::Single | Verdict::Aligned => {}
            Verdict::Unread => {
                let chains = s.register.gaps.iter().map(|(Gap::NotSet(c) | Gap::NotRead(c))| *c);
                self.out.extend(chains.chain(s.register.gaps.is_empty().then_some(s.paying)).map(Refusal::Unread));
            }
            Verdict::Closed => drop(self.out.insert(Refusal::Closed(s.paying))),
            Verdict::NotACompany | Verdict::Apart | Verdict::Residual => drop(self.out.insert(Refusal::CopiesApart)),
        }
        if s.trade == Trade::Subscription {
            let seats: BTreeSet<&u128> = s.legs.values().filter_map(|l| l.seats.known()).collect();
            if seats.len() > 1 {
                self.out.insert(Refusal::SeatsDiffer);
            }
        }
        match s.payee_takes {
            Read::Is(true) => {}
            Read::Is(false) => drop(self.out.insert(if s.trade == Trade::Sale { Refusal::SellerRefuses } else { Refusal::WalletRefuses })),
            _ => drop(self.out.insert(Refusal::Unread(s.paying))),
        }
    }
}

fn named_by<'a>(s: &'a Signing, lock: &Lock, order: &'a Order) -> Option<&'a [At]> {
    if s.trade == Trade::Subscription {
        return Some(&order.signers);
    }
    let leg = s.legs.get(&s.paying)?;
    let tied = Holds { list: leg.freezes.known()?, ties: Some(&leg.ties), lock: lock.id, sellers: &leg.sellers }.tied()?;
    Some(tied.signers.as_slice()).filter(|l| !l.is_empty() && !order.signers.is_empty())
}

pub fn gate(s: &Signing) -> Gate {
    let short_window = s.legs.iter().filter(|(_, l)| l.window.known().is_some_and(|w| u128::from(*w) < HOUR)).map(|(c, _)| *c).collect();
    let unread = |short_window| Gate { refusals: vec![Refusal::Unread(s.paying)], on: BTreeMap::new(), sign_before: None, short_window };
    let (Some(lock), Some(order)) = (s.lock.known(), s.order.known()) else { return unread(short_window) };
    let Some(signers) = named_by(s, lock, order) else { return unread(short_window) };
    let mut w = Walk { of: s, lock, order, signers, out: BTreeSet::new(), on: BTreeMap::new(), ends: Vec::new() };
    w.money();
    let copies: BTreeMap<u64, At> = s.register.copies.iter().map(|p| (p.chain, p.at)).collect();
    let mut chains: BTreeSet<u64> = if copies.is_empty() { s.legs.keys().copied().collect() } else { copies.keys().copied().collect() };
    chains.insert(s.paying);
    for chain in chains {
        let on = s.legs.get(&chain).filter(|l| copies.is_empty() || copies.get(&chain) == Some(&l.company));
        if on.and_then(|l| w.leg(chain, l)).is_none() {
            w.out.insert(Refusal::Unread(chain));
        }
    }
    w.whole();
    let sign_before = crate::ruler::sign_by(w.ends);
    let mut refusals: Vec<Refusal> = w.out.into_iter().collect();
    refusals.sort_by_key(|r| (r.row(), r.chain()));
    Gate { refusals, on: w.on, sign_before, short_window }
}
