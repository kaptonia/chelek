use std::collections::BTreeMap;

use chelek_literals::standard::{GENERATIONS, SUCCESSION};
use chelek_literals::u256::U256;
use chelek_proposal::{Call, Minted};

use crate::action::{Action, BookAct, Kind, UpperAct, WalletAct};
use crate::book::Lock;
use crate::cause::{Blocked, Cause, Lack, Needless, Shut, Stuck, Void};
use crate::copies::Verdict as Register;
use crate::note::Note;
use crate::read::{less, more, sum, times, At, Colour, Place, Read, Told, Word, SEATS_MAX};
use crate::refusal::Refusal;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Recorded {
    Pending,
    Executed,
    Objected,
    Final,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Record {
    pub state: Recorded,
    pub structural: bool,
    pub deadline: u128,
    pub expiry: u128,
    pub token: At,
    pub share: U256,
    pub affirmed: u128,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Organs {
    pub wallet: At,
    pub ledger: At,
    pub book: At,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Stand {
    pub id: u64,
    pub expiry: u128,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Appointment {
    pub active: bool,
    pub epoch: u32,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Payer {
    pub current: Read<At>,
    pub consented: Read<bool>,
    pub balance: Read<U256>,
    pub allowance: Read<U256>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Funder {
    pub holder: At,
    pub seats: u128,
    pub binding: Read<Option<(At, bool)>>,
    pub balance: Read<U256>,
    pub allowance: Read<U256>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Retention {
    pub bps: u16,
    pub cap: U256,
    pub period: u32,
    pub start: u64,
    pub retained: U256,
}

const ARRIVAL_MAX: U256 = U256([0, 1 << 32, 0, 0]);

impl Retention {
    fn takes(&self, unbooked: &U256, now: u128) -> U256 {
        let arrival = if more(unbooked, &ARRIVAL_MAX) { &ARRIVAL_MAX } else { unbooked };
        let share = arrival.mul_div_small(u64::from(self.bps), 10_000).unwrap_or(U256::ZERO);
        if self.cap.is_zero() {
            return share;
        }
        let renewed = now >= u128::from(self.start) + u128::from(self.period);
        let room = if renewed { self.cap } else { less(&self.cap, &self.retained) };
        if more(&share, &room) { room } else { share }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Purse {
    pub balance: Read<U256>,
    pub unbooked: Read<U256>,
    pub retention: Read<Retention>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Dry {
    Passed,
    Refused(Refusal),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Period {
    pub active: bool,
    pub ended: bool,
    pub after_end: bool,
    pub paid: bool,
    pub earlier_unpaid: bool,
    pub begun: bool,
    pub same_amount: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Venue {
    pub over: Option<Needless>,
    pub order_moved: bool,
    pub contract_moved: bool,
    pub short_of: Option<At>,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Outside {
    pub superseded: Read<bool>,
    pub period: Read<Period>,
    pub venue: Read<Venue>,
    pub upper: Read<State>,
    pub rolls_same: Read<bool>,
    pub twin: Read<Option<State>>,
    pub trades_open: Read<bool>,
    pub shut: Read<Option<Shut>>,
    pub already_frozen: Read<bool>,
    pub already_issued: Read<bool>,
    pub bid_open: Read<bool>,
    pub free_seats: Read<U256>,
    pub unbound: Read<Option<At>>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Me {
    pub key: At,
    pub current: Read<bool>,
    pub seats: Read<u128>,
    pub former: Read<Vec<(At, u128)>>,
    pub through: Read<bool>,
    pub upper_voice: Read<bool>,
    pub payer_voice: Read<bool>,
    pub funds_myself: Read<bool>,
    pub to_sign: Read<bool>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Motion {
    pub company: Place,
    pub organs: Organs,
    pub id: u64,
    pub now: Read<u128>,
    pub record: Read<Record>,
    pub calls: Read<Vec<Call>>,
    pub actions: Read<Vec<Action>>,
    pub issue: Read<Vec<Minted>>,
    pub affirmers: Read<Vec<At>>,
    pub seats_at_posting: Read<u128>,
    pub seats: Read<u128>,
    pub standing: Read<Option<Stand>>,
    pub successor: Read<Option<At>>,
    pub epoch: Read<u32>,
    pub appointment: Read<Appointment>,
    pub count: Read<u128>,
    pub eth: Read<U256>,
    pub payers: BTreeMap<At, Payer>,
    pub funders: Read<Vec<Funder>>,
    pub purses: BTreeMap<At, Purse>,
    pub subscription: Read<Option<Lock>>,
    pub receipt: Read<bool>,
    pub register: Read<Register>,
    pub alone: Read<bool>,
    pub other_chain_refused: Read<bool>,
    pub finalize: Read<Dry>,
    pub execute: Read<Dry>,
    pub stuck: Read<Option<Stuck>>,
    pub kind: Option<Kind>,
    pub outside: Outside,
    pub me: Me,
}

macro_rules! columns {
    ($($member:ident $word:literal),+ $(,)?) => {
        #[derive(Clone, Copy, Debug, PartialEq, Eq)]
        pub enum Column {
            $($member),+
        }

        impl Column {
            pub const fn word(self) -> &'static str {
                match self {
                    $(Column::$member => $word),+
                }
            }
        }
    };
}

columns! {
    Now "now",
    Record "record",
    Calls "calls",
    Actions "actions",
    Issue "issue",
    Affirmers "affirmers",
    SeatsAtPosting "seatsAtPosting",
    Seats "seats",
    Standing "standing",
    Successor "successor",
    Epoch "epoch",
    Appointment "appointment",
    Count "count",
    Eth "eth",
    Payer "payer",
    Funders "funders",
    Purse "purse",
    Subscription "subscription",
    Receipt "receipt",
    Register "register",
    Alone "alone",
    OtherChains "otherChains",
    Finalize "finalize",
    Execute "execute",
    Outside "outside",
    Me "me",
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum State {
    Open,
    Need,
    Short,
    Ready,
    Pay,
    Settle,
    Sign,
    NotReady,
    NoNeed,
    Superseded,
    Void,
    Executed,
    Vetoed,
    Expired,
    Unread,
}

impl State {
    pub const ALL: [State; 15] = [
        State::Open,
        State::Need,
        State::Short,
        State::Ready,
        State::Pay,
        State::Settle,
        State::Sign,
        State::NotReady,
        State::NoNeed,
        State::Superseded,
        State::Void,
        State::Executed,
        State::Vetoed,
        State::Expired,
        State::Unread,
    ];

    pub const fn word(self) -> &'static str {
        match self {
            State::Open => "open",
            State::Need => "need",
            State::Short => "short",
            State::Ready => "ready",
            State::Pay => "pay",
            State::Settle => "settle",
            State::Sign => "sign",
            State::NotReady => "notReady",
            State::NoNeed => "noNeed",
            State::Superseded => "superseded",
            State::Void => "void",
            State::Executed => "executed",
            State::Vetoed => "vetoed",
            State::Expired => "expired",
            State::Unread => "unread",
        }
    }

    pub(crate) const fn failed(self) -> bool {
        matches!(self, State::Vetoed | State::Expired | State::Void)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Capsule {
    ToAffirm,
    ToPay,
    ToSign,
    NotReady,
    Ready,
    ToMint,
    ToFinalize,
    AwaitPay,
    AwaitSign,
    AwaitMajority,
    Veto,
    Executed,
    Vetoed,
    Expired,
    Superseded,
    NoNeed,
    Void,
    Unread,
}

impl Capsule {
    pub const fn word(self) -> &'static str {
        match self {
            Capsule::ToAffirm => "to-affirm",
            Capsule::ToPay => "to-pay",
            Capsule::ToSign => "to-sign",
            Capsule::NotReady => "not-ready",
            Capsule::Ready => "ready",
            Capsule::ToMint => "to-mint",
            Capsule::ToFinalize => "to-finalize",
            Capsule::AwaitPay => "await-pay",
            Capsule::AwaitSign => "await-sign",
            Capsule::AwaitMajority => "await-majority",
            Capsule::Veto => "veto-period",
            Capsule::Executed => "executed",
            Capsule::Vetoed => "vetoed",
            Capsule::Expired => "expired",
            Capsule::Superseded => "superseded",
            Capsule::NoNeed => "no-need",
            Capsule::Void => "void",
            Capsule::Unread => "unread",
        }
    }

    pub const fn colour(self) -> Colour {
        match self {
            Capsule::ToAffirm | Capsule::ToPay | Capsule::ToSign | Capsule::NotReady => Colour::Yellow,
            Capsule::Ready | Capsule::ToMint | Capsule::ToFinalize => Colour::Blue,
            Capsule::Executed => Colour::Green,
            Capsule::Vetoed => Colour::Red,
            _ => Colour::Grey,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Key {
    Object,
    ObjectThrough,
    Affirm,
    TakeOver,
    AffirmAsCompany,
    Execute,
    PayIn,
    PayAsCompany,
    Finalize,
    FinalizeAside,
    Mint,
    Dismiss,
    Sweep(At),
    RevokeFunding,
}

impl Key {
    pub const fn word(self) -> &'static str {
        match self {
            Key::Object => "object",
            Key::ObjectThrough => "object-through",
            Key::Affirm => "affirm",
            Key::TakeOver => "take-over",
            Key::AffirmAsCompany => "affirm-as-company",
            Key::Execute => "execute",
            Key::PayIn => "pay-in",
            Key::PayAsCompany => "pay-as-company",
            Key::Finalize => "finalize",
            Key::FinalizeAside => "finalize-aside",
            Key::Mint => "mint",
            Key::Dismiss => "dismiss",
            Key::Sweep(_) => "sweep",
            Key::RevokeFunding => "revoke-funding",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Verdict {
    pub state: State,
    pub capsule: Capsule,
    pub cause: Option<Cause>,
    pub keys: Vec<Key>,
    pub unread: Option<Column>,
    pub owes: Vec<Lack>,
    pub unfinal: Option<Blocked>,
}

type Need<T> = Result<T, Column>;

impl Told for State {
    fn told(&self) -> bool {
        *self != State::Unread
    }
}

impl Told for Register {
    fn told(&self) -> bool {
        *self != Register::Unread
    }
}

impl Told for Record {}
impl Told for Stand {}
impl Told for Appointment {}
impl Told for Retention {}
impl Told for Lock {}
impl Told for Dry {}
impl Told for Period {}
impl Told for Venue {}
impl Told for Shut {}

fn need<T: Told>(r: &Read<T>, c: Column) -> Need<&T> {
    r.known().filter(|v| v.told()).ok_or(c)
}

fn maybe<T: Told>(r: &Read<T>, c: Column) -> Need<Option<&T>> {
    match r {
        Read::Is(v) if v.told() => Ok(Some(v)),
        Read::Moot => Ok(None),
        _ => Err(c),
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Way {
    Fire,
    Pay,
    Finalize,
    MintBare,
    MintSigned,
    Sign,
}

struct Flow {
    token: At,
    paid: bool,
    out: U256,
    inward: U256,
}

struct Case<'a> {
    m: &'a Motion,
    r: &'a Record,
    now: u128,
    calls: &'a [Call],
    issue: &'a [Minted],
    note: Option<Note>,
    by_book: bool,
}

impl<'a> Case<'a> {
    fn open(m: &'a Motion, r: &'a Record, now: u128) -> Need<Case<'a>> {
        let (calls, issue) = (need(&m.calls, Column::Calls)?, need(&m.issue, Column::Issue)?);
        let by_book = Note::by_the_book(issue, &m.organs.book);
        let note = calls.first().and_then(|c| Note::as_the_book_reads(c, &m.organs.book)).filter(|_| by_book);
        Ok(Case { m, r, now, calls, issue, note, by_book })
    }

    fn signed(&self) -> bool {
        self.by_book && self.note.as_ref().is_some_and(|n| !n.signers.is_empty())
    }

    fn gated(&self) -> impl Iterator<Item = &Minted> {
        self.issue.iter().filter(|e| e.gated())
    }

    fn payer(&self) -> Option<At> {
        self.gated().next().map(|e| e.payer)
    }

    fn after(&self) -> bool {
        self.now >= self.r.deadline
    }

    fn pending(&self) -> bool {
        self.r.state == Recorded::Pending
    }

    fn void(&self) -> Need<Option<Void>> {
        let (m, o) = (self.m, &self.m.organs);
        if need(&m.successor, Column::Successor)?.is_some() {
            return Ok(Some(Void::Closed));
        }
        if let Some(payer) = self.payer() {
            if need(&m.seats, Column::Seats)? != need(&m.seats_at_posting, Column::SeatsAtPosting)? {
                return Ok(Some(Void::SeatsChanged));
            }
            for e in self.gated().filter(|e| e.payer != o.book) {
                if *m.payers.get(&e.payer).and_then(|p| p.current.known()).ok_or(Column::Payer)? != e.payer {
                    return Ok(Some(Void::PayerMoved));
                }
            }
            if self.gated().any(|e| e.payer != payer) {
                return Ok(Some(Void::Payers));
            }
        }
        if self.issue.iter().any(|e| [m.company.at, o.wallet, o.ledger].contains(&e.holder)) {
            return Ok(Some(Void::OwnContract));
        }
        if !self.issue.is_empty() {
            let now = need(&m.seats, Column::Seats)?;
            let whole = sum(self.issue.iter().map(|e| &e.seats)).map_or(u128::MAX, |n| Word(n).count().saturating_add(*now));
            if whole > u128::from(SEATS_MAX) {
                return Ok(Some(Void::SeatsOver));
            }
        }
        if self.pending() && *need(&m.epoch, Column::Epoch)? != 0 {
            let seat = need(&m.appointment, Column::Appointment)?;
            if !seat.active {
                return Ok(Some(Void::Dismissed));
            }
            if !m.epoch.is(&seat.epoch) {
                return Ok(Some(Void::Reappointed));
            }
            if self.after() && matches!(need(&m.finalize, Column::Finalize)?, Dry::Refused(r) if r.outer() == "ManagerGone") {
                return Ok(Some(Void::Dismissed));
            }
        }
        if self.by_book {
            if let Some(v) = self.minting()? {
                return Ok(Some(v));
            }
        }
        let value = sum(self.calls.iter().map(|c| &c.value));
        if self.calls.iter().any(|c| !c.value.is_zero() && self.takes_no_ether(&c.to)) {
            return Ok(Some(Void::Eth));
        }
        if value.is_none_or(|v| !v.is_zero()) && !value.is_some_and(|v| m.eth.known().is_some_and(|have| !more(&v, have))) {
            need(&m.eth, Column::Eth)?;
            return Ok(Some(Void::Eth));
        }
        Ok(None)
    }

    fn takes_no_ether(&self, to: &At) -> bool {
        let o = &self.m.organs;
        [self.m.company.at, o.wallet, o.ledger, o.book, SUCCESSION.at].contains(to) || GENERATIONS.iter().any(|g| [g.copies.at, g.clock.at].contains(to))
    }

    fn minting(&self) -> Need<Option<Void>> {
        let m = self.m;
        let Some(note) = &self.note else { return Ok(Some(Void::Note)) };
        let bare = note.signers.is_empty();
        let sub = need(&m.subscription, Column::Subscription)?.as_ref();
        if bare {
            let count = *need(&m.count, Column::Count)?;
            if count != u128::from(m.id) + 1 || sub.is_some_and(|k| k.signers.is_empty() && count > k.posted) {
                return Ok(Some(Void::Slot));
            }
        }
        if self.now > note.last() || sub.is_some_and(|k| !k.paid && (!k.live || self.now > k.until)) {
            return Ok(Some(Void::Late));
        }
        let shaped = match (sub, self.issue) {
            _ if self.calls.first().is_some_and(|c| !c.value.is_zero()) => false,
            (Some(k), [e]) if bare => k.signers.is_empty() && self.calls.len() == 1 && self.r.share.is_zero() && e.holder == k.buyer && e.seats == k.seats && e.amount.is_zero(),
            _ if bare => false,
            (Some(k), _) if k.live && k.signers.is_empty() => false,
            _ => !note.signers.contains(&[0; 20]),
        };
        Ok((!shaped).then_some(Void::Note))
    }

    fn needless(&self) -> Need<Option<Needless>> {
        let o = &self.m.outside;
        Ok(match self.m.kind {
            Some(Kind::Venue) => {
                let period = maybe(&o.period, Column::Outside)?;
                let venue = maybe(&o.venue, Column::Outside)?;
                match period {
                    Some(p) if p.ended => Some(Needless::ContractEnded),
                    Some(p) if p.after_end => Some(Needless::PeriodAfterEnd),
                    Some(p) if p.paid => Some(Needless::PeriodPaid),
                    _ => venue.and_then(|v| v.over),
                }
            }
            Some(k @ (Kind::Contribution | Kind::AffirmUpper)) => {
                let upper = maybe(&o.upper, Column::Outside)?;
                let over = upper.is_some_and(|s| s.failed() || (k == Kind::Contribution && *s == State::Executed));
                over.then_some(Needless::UpperOver)
            }
            _ => None,
        })
    }

    fn majority(&self) -> Need<bool> {
        if !self.r.structural {
            return Ok(true);
        }
        let seats = *need(&self.m.seats, Column::Seats)?;
        let twice = self.r.affirmed.saturating_mul(2);
        let own = twice > seats;
        if !self.after() || !self.pending() {
            return Ok(own);
        }
        Ok(match need(&self.m.finalize, Column::Finalize)? {
            Dry::Passed => true,
            Dry::Refused(r) if r.outer() == "NoMajority" => false,
            Dry::Refused(r) if ["ManagerGone", "SeatsChanged", "Held"].contains(&r.outer()) => true,
            Dry::Refused(_) => own,
        })
    }

    fn unanimous(&self) -> Need<bool> {
        if self.signed() || self.r.affirmed != *need(&self.m.seats, Column::Seats)? {
            return Ok(false);
        }
        Ok(need(&self.m.standing, Column::Standing)?.is_none())
    }

    fn way(&self) -> Need<Way> {
        let done = !self.pending();
        Ok(match (self.by_book, self.signed()) {
            (true, true) if !done => Way::Finalize,
            (true, true) if *need(&self.m.receipt, Column::Receipt)? => Way::MintSigned,
            (true, true) => Way::Sign,
            (true, false) => Way::MintBare,
            _ if self.payer().is_some() => Way::Pay,
            _ => Way::Fire,
        })
    }

    fn priced(&self) -> Option<U256> {
        sum(self.gated().map(|e| &e.amount))
    }

    fn owes(&self) -> Need<Vec<Lack>> {
        let due = self.priced().unwrap_or(U256::MAX);
        let mut out = Vec::new();
        if due.is_zero() || self.m.execute.is(&Dry::Passed) {
            return Ok(out);
        }
        let p = self.payer().and_then(|p| self.m.payers.get(&p)).ok_or(Column::Payer)?;
        if more(&due, need(&p.balance, Column::Payer)?) {
            out.push(Lack::Balance);
        }
        if more(&due, need(&p.allowance, Column::Payer)?) {
            out.push(Lack::Allowance);
        }
        if !*need(&p.consented, Column::Payer)? {
            out.push(Lack::Consent);
        }
        Ok(out)
    }

    fn actions(&self) -> Need<&[Action]> {
        if self.calls.is_empty() {
            return Ok(&[]);
        }
        self.m.actions.known().filter(|a| a.len() == self.calls.len()).map(Vec::as_slice).ok_or(Column::Actions)
    }

    fn flows(&self) -> Need<Vec<Flow>> {
        let mut out: BTreeMap<At, (bool, Option<U256>)> = BTreeMap::new();
        for a in self.actions()? {
            let (token, amount, pays) = match a {
                Action::Wallet(WalletAct::Pay { token, amount, .. }) => (*token, Some(*amount), true),
                Action::UpperBook { act: BookAct::Bid { token, price, seats, payer, .. }, .. } if *payer == self.m.organs.wallet => (*token, times(price, seats), false),
                _ => continue,
            };
            let e = out.entry(token).or_insert((false, Some(U256::ZERO)));
            *e = (e.0 || pays, e.1.zip(amount).and_then(|(a, b)| sum([&a, &b])));
        }
        out.into_iter()
            .map(|(token, (paid, total))| {
                let inward = if token == self.r.token {
                    let shares = times(&self.r.share, &wide(*need(&self.m.seats, Column::Seats)?)).unwrap_or(U256::MAX);
                    sum([&shares, &self.priced().unwrap_or(U256::MAX)]).unwrap_or(U256::MAX)
                } else {
                    U256::ZERO
                };
                Ok(Flow { token, paid, out: total.unwrap_or(U256::MAX), inward })
            })
            .collect()
    }

    fn wallet_short(&self) -> Need<Option<Blocked>> {
        for f in self.flows()? {
            let purse = self.m.purses.get(&f.token).ok_or(Column::Purse)?;
            let mut have = sum([need(&purse.balance, Column::Purse)?, &f.inward]).unwrap_or(U256::MAX);
            if f.paid {
                let kept = need(&purse.retention, Column::Purse)?.takes(need(&purse.unbooked, Column::Purse)?, self.now);
                have = sum([&have, &kept]).unwrap_or(U256::MAX);
            }
            if more(&f.out, &have) {
                return Ok(Some(Blocked::WalletShort { token: f.token, by: less(&f.out, &have) }));
            }
        }
        Ok(None)
    }

    fn unfunded(&self) -> Need<Option<Blocked>> {
        if self.r.share.is_zero() {
            return Ok(None);
        }
        let mut out = Vec::new();
        for f in need(&self.m.funders, Column::Funders)? {
            let due = times(&self.r.share, &wide(f.seats)).unwrap_or(U256::MAX);
            let lack = match need(&f.binding, Column::Funders)? {
                None => Some(Lack::Unbound),
                Some((_, false)) => Some(Lack::Unaccepted),
                Some((_, true)) if more(&due, need(&f.balance, Column::Funders)?) => Some(Lack::Balance),
                Some((_, true)) if more(&due, need(&f.allowance, Column::Funders)?) => Some(Lack::Allowance),
                _ => None,
            };
            out.extend(lack.map(|l| (f.holder, l)));
        }
        Ok((!out.is_empty()).then_some(Blocked::Unfunded(out)))
    }

    fn held(&self) -> Need<Option<Blocked>> {
        if self.issue.is_empty() {
            return Ok(None);
        }
        let other = need(&self.m.standing, Column::Standing)?.filter(|s| s.id != self.m.id);
        Ok(other.map(|s| Blocked::Held { id: s.id, until: s.expiry }))
    }

    fn twin(&self) -> Need<Option<Blocked>> {
        Ok(match need(&self.m.outside.twin, Column::Outside)? {
            Some(State::Ready | State::NotReady) => None,
            Some(State::Open) => Some(Blocked::TwinVeto),
            Some(State::Need | State::Short) => Some(Blocked::TwinShort),
            Some(State::Unread) => return Err(Column::Outside),
            _ => Some(Blocked::TwinOver),
        })
    }

    fn venue(&self) -> Need<Option<Blocked>> {
        let o = &self.m.outside;
        if let Some(p) = maybe(&o.period, Column::Outside)? {
            let why = if !p.active {
                Some(Blocked::ContractIdle)
            } else if p.earlier_unpaid {
                Some(Blocked::PeriodBefore)
            } else if !p.begun {
                Some(Blocked::PeriodAhead)
            } else {
                (!p.same_amount).then_some(Blocked::AmountChanged)
            };
            if why.is_some() {
                return Ok(why);
            }
        }
        Ok(maybe(&o.venue, Column::Outside)?.and_then(|v| match v {
            Venue { order_moved: true, .. } => Some(Blocked::OrderMoved),
            Venue { contract_moved: true, .. } => Some(Blocked::ContractMoved),
            v => v.short_of.map(|token| Blocked::CompanyShort { token }),
        }))
    }

    fn upper(&self) -> Need<Option<Blocked>> {
        let o = &self.m.outside;
        let mut wanted = Vec::new();
        for a in self.actions()? {
            let (until, seats) = match a {
                Action::UpperBook { act: BookAct::Freeze { until, seats, .. } | BookAct::SellAcross { until, seats, .. }, .. } => (Some(until), Some(*seats)),
                Action::UpperBook { act: BookAct::Bid { until, .. }, .. } => (Some(until), None),
                Action::UpperBook { act: BookAct::Sell { seats, .. }, .. } | Action::Upper { act: UpperAct::TransferSeats { seats, .. }, .. } => (None, Some(*seats)),
                _ => (None, None),
            };
            if until.is_some_and(|u| self.now >= Word(*u).count()) {
                return Ok(Some(Blocked::TermOver));
            }
            wanted.extend(seats);
        }
        let k = self.m.kind;
        if matches!(k, Some(Kind::SellUpper | Kind::HoldUpper | Kind::SendUpper)) {
            let free = need(&o.free_seats, Column::Outside)?;
            if more(&sum(&wanted).unwrap_or(U256::MAX), free) {
                return Ok(Some(Blocked::SeatsShort { free: *free }));
            }
        }
        if matches!(k, Some(Kind::HoldUpper | Kind::BuyUpper)) {
            if let Some(Some(who)) = maybe(&o.unbound, Column::Outside)? {
                return Ok(Some(Blocked::Unbound(*who)));
            }
        }
        if k == Some(Kind::SellUpper) && !*need(&o.bid_open, Column::Outside)? {
            return Ok(Some(Blocked::BidGone));
        }
        if matches!(k, Some(Kind::PayUpper | Kind::AffirmUpper)) && maybe(&o.upper, Column::Outside)?.is_some_and(|s| s.failed() || *s == State::Executed) {
            return Ok(Some(Blocked::UpperOver));
        }
        Ok(None)
    }

    fn payer_short(&self) -> Need<Option<Blocked>> {
        Ok(self.owes()?.contains(&Lack::Balance).then_some(Blocked::PayerShort))
    }

    fn frozen(&self, dry: &Read<Dry>) -> Option<Blocked> {
        let (Read::Is(Dry::Refused(why)), Read::Is(Some(s))) = (dry, &self.m.stuck) else { return None };
        why.last().is_none_or(|n| ["TransferFailed", "PullFailed", "ApproveFailed"].contains(&n)).then_some(Blocked::Frozen(*s))
    }

    fn told(r: &Read<bool>, column: Column, b: Blocked) -> Need<Option<Blocked>> {
        Ok(maybe(r, column)?.is_some_and(|v| *v).then_some(b))
    }

    fn trades(&self) -> Need<Option<Blocked>> {
        if *need(&self.m.register, Column::Register)? == Register::Residual {
            return Ok(None);
        }
        Ok(need(&self.m.outside.trades_open, Column::Outside)?.then_some(Blocked::TradesOpen))
    }

    fn copies(&self) -> Need<Option<Blocked>> {
        match need(&self.m.register, Column::Register)? {
            Register::Aligned | Register::Single | Register::Residual => Ok(None),
            Register::Unread => Err(Column::Register),
            _ => Ok(Some(Blocked::CopiesApart)),
        }
    }

    fn signers(&self) -> Option<Blocked> {
        let (Some(n), Some(Some(k))) = (self.note.as_ref().filter(|n| !n.signers.is_empty()), self.m.subscription.known()) else { return None };
        (k.live && k.signers != n.signers).then_some(Blocked::SignersDiffer)
    }

    fn first(&self, way: Way, dry: &Read<Dry>) -> Need<Option<Blocked>> {
        let (m, o, k) = (self.m, &self.m.outside, self.m.kind);
        let passed = dry.is(&Dry::Passed);
        let fires = way != Way::Finalize;
        let trades = matches!(k, Some(Kind::BuyUpper | Kind::SellUpper | Kind::HoldUpper));
        let rows: [(bool, &dyn Fn() -> Need<Option<Blocked>>); 18] = [
            (!passed, &|| self.held()),
            (!passed && fires, &|| self.unfunded()),
            (!passed && fires, &|| self.wallet_short()),
            (!passed, &|| Ok(self.frozen(dry))),
            (!passed && way == Way::Pay, &|| self.payer_short()),
            (k == Some(Kind::Upgrade), &|| Ok((!need(&o.rolls_same, Column::Outside)?).then_some(Blocked::RollsDiffer))),
            (!passed && k == Some(Kind::Upgrade), &|| self.twin()),
            (!passed && k == Some(Kind::Venue), &|| self.venue()),
            (k == Some(Kind::DropChain), &|| self.trades()),
            (!self.issue.is_empty(), &|| self.copies()),
            (trades, &|| Ok(need(&o.shut, Column::Outside)?.map(Blocked::Shut))),
            (k == Some(Kind::HoldUpper), &|| Case::told(&o.already_frozen, Column::Outside, Blocked::AlreadyFrozen)),
            (k == Some(Kind::Issue), &|| Case::told(&o.already_issued, Column::Outside, Blocked::AlreadyIssued)),
            (self.by_book && way != Way::MintSigned, &|| Case::told(&m.other_chain_refused, Column::OtherChains, Blocked::OtherChainRefused)),
            (!passed && way == Way::MintBare, &|| Ok((!need(&m.alone, Column::Alone)?).then_some(Blocked::NotAlone))),
            (matches!(way, Way::Sign | Way::MintSigned), &|| Ok(self.signers())),
            (!passed && fires, &|| self.upper()),
            (!passed, &|| self.refused(way, dry)),
        ];
        for (asked, row) in rows {
            if asked {
                if let Some(b) = row()? {
                    return Ok(Some(b));
                }
            }
        }
        Ok(None)
    }

    fn refused(&self, way: Way, dry: &Read<Dry>) -> Need<Option<Blocked>> {
        match dry {
            _ if matches!(way, Way::Sign | Way::MintSigned) || (way == Way::Pay && !self.owes()?.is_empty()) => Ok(None),
            Read::Is(Dry::Refused(why)) => Ok(Some(Blocked::Refused(why.clone()))),
            Read::Is(Dry::Passed) => Ok(None),
            _ => Err(if way == Way::Finalize { Column::Finalize } else { Column::Execute }),
        }
    }

    fn blocked(&self, way: Way) -> Need<Option<Blocked>> {
        self.first(way, match way {
            Way::Finalize => &self.m.finalize,
            Way::Sign | Way::MintSigned => &Read::Moot,
            _ => &self.m.execute,
        })
    }

    fn unfinal(&self) -> Need<Option<Blocked>> {
        if !self.issue.is_empty() && need(&self.m.seats, Column::Seats)? != need(&self.m.seats_at_posting, Column::SeatsAtPosting)? {
            return Ok(Some(Blocked::SeatsMoved));
        }
        self.held()
    }

    fn voices(&self, short: bool) -> Need<Vec<Key>> {
        let me = &self.m.me;
        let mut out = Vec::new();
        if !self.pending() || (self.after() && !short) {
            return Ok(out);
        }
        let said = need(&self.m.affirmers, Column::Affirmers)?;
        let direct = *need(&me.seats, Column::Me)? > 0 && !said.contains(&me.key);
        let former = need(&me.former, Column::Me)?.iter().any(|(k, n)| *n > 0 && !said.contains(k));
        if (direct || former) && *need(&me.current, Column::Me)? {
            out.push(if direct { Key::Affirm } else { Key::TakeOver });
        }
        if *need(&me.upper_voice, Column::Me)? {
            out.push(Key::AffirmAsCompany);
        }
        Ok(out)
    }

    fn objects(&self) -> Need<Vec<Key>> {
        let me = &self.m.me;
        if !self.pending() || self.after() {
            return Ok(Vec::new());
        }
        if *need(&me.seats, Column::Me)? > 0 && *need(&me.current, Column::Me)? {
            return Ok(vec![Key::Object]);
        }
        Ok(if *need(&me.through, Column::Me)? { vec![Key::ObjectThrough] } else { Vec::new() })
    }

    fn stops(&self) -> Need<Vec<Key>> {
        let (m, me) = (self.m, &self.m.me);
        let mut out = Vec::new();
        if !self.after() || *need(&me.seats, Column::Me)? == 0 || !*need(&me.current, Column::Me)? {
            return Ok(out);
        }
        if self.pending() && *need(&m.epoch, Column::Epoch)? != 0 {
            out.push(Key::Dismiss);
        }
        out.extend(self.flows()?.iter().filter(|f| more(&f.out, &f.inward)).map(|f| Key::Sweep(f.token)));
        if !self.r.share.is_zero() && *need(&me.funds_myself, Column::Me)? {
            out.push(Key::RevokeFunding);
        }
        Ok(out)
    }
}

fn wide(n: u128) -> U256 {
    U256([n as u64, (n >> 64) as u64, 0, 0])
}

fn plain(state: State, capsule: Capsule) -> Verdict {
    Verdict { state, capsule, cause: None, keys: Vec::new(), unread: None, owes: Vec::new(), unfinal: None }
}

fn weigh(m: &Motion) -> Need<Verdict> {
    let r = need(&m.record, Column::Record)?;
    match r.state {
        Recorded::Executed => return Ok(plain(State::Executed, Capsule::Executed)),
        Recorded::Objected => return Ok(plain(State::Vetoed, Capsule::Vetoed)),
        _ => {}
    }
    let now = *need(&m.now, Column::Now)?;
    if now > r.expiry {
        return Ok(plain(State::Expired, Capsule::Expired));
    }
    let c = Case::open(m, r, now)?;
    let ended = |state, capsule, cause, keys| Ok(Verdict { cause, keys, ..plain(state, capsule) });
    if let Some(v) = c.void()? {
        let keys = if v == Void::Closed { Vec::new() } else { c.objects()? };
        return ended(State::Void, Capsule::Void, Some(Cause::Void(v)), keys);
    }
    if m.kind == Some(Kind::Upgrade) && *need(&m.outside.superseded, Column::Outside)? {
        return ended(State::Superseded, Capsule::Superseded, Some(Cause::Superseded), c.objects()?);
    }
    if let Some(n) = c.needless()? {
        return ended(State::NoNeed, Capsule::NoNeed, Some(Cause::Needless(n)), c.objects()?);
    }

    let majority = !c.pending() || c.majority()?;
    let passes = !c.pending() || (c.after() && majority) || (!c.after() && c.unanimous()?);
    let mut keys = c.objects()?;
    keys.extend(c.voices(!majority)?);
    if !passes {
        let mine = keys.iter().any(|k| matches!(k, Key::Affirm | Key::TakeOver));
        return ended(
            match (majority, c.after()) {
                (true, _) => State::Open,
                (false, false) => State::Need,
                (false, true) => State::Short,
            },
            match (majority, mine) {
                (true, _) => Capsule::Veto,
                (false, true) => Capsule::ToAffirm,
                (false, false) => Capsule::AwaitMajority,
            },
            None,
            keys,
        );
    }

    let way = c.way()?;
    let blocked = c.blocked(way)?;
    let owes = if way == Way::Pay { c.owes()? } else { Vec::new() };
    let mut verdict = Verdict { owes, ..plain(State::NotReady, Capsule::NotReady) };
    if blocked.is_none() {
        let payer = c.payer();
        let (state, capsule, key) = match way {
            Way::Fire => (State::Ready, Capsule::Ready, Some(Key::Execute)),
            Way::MintBare => (if c.pending() { State::Settle } else { State::Sign }, Capsule::ToMint, Some(Key::Mint)),
            Way::MintSigned => (State::Sign, Capsule::ToMint, Some(Key::Mint)),
            Way::Finalize => (State::Settle, Capsule::ToFinalize, Some(Key::Finalize)),
            Way::Sign => (State::Sign, if *need(&m.me.to_sign, Column::Me)? { Capsule::ToSign } else { Capsule::AwaitSign }, None),
            Way::Pay if payer == Some(m.me.key) => (State::Pay, Capsule::ToPay, Some(Key::PayIn)),
            Way::Pay => (State::Pay, Capsule::AwaitPay, need(&m.me.payer_voice, Column::Me)?.then_some(Key::PayAsCompany)),
        };
        verdict = Verdict { state, capsule, ..verdict };
        keys.extend(key);
    }
    if c.pending() && c.after() && !c.by_book && verdict.state != State::Ready {
        verdict.unfinal = c.unfinal()?;
        if verdict.unfinal.is_none() {
            keys.push(Key::FinalizeAside);
        }
    }
    keys.extend(c.stops()?);
    Ok(Verdict { cause: blocked.map(Cause::Blocked), keys, ..verdict })
}

pub fn judge(m: &Motion) -> Verdict {
    weigh(m).unwrap_or_else(|column| Verdict { unread: Some(column), ..plain(State::Unread, Capsule::Unread) })
}
