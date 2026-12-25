use chelek_literals::u256::U256;
use chelek_proposal::Call;

use crate::note::Note;
use crate::read::{more, sum, At, Colour, Read};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Bid {
    pub price: U256,
    pub seats: U256,
    pub until: u128,
    pub signers: Vec<At>,
    pub posted: u128,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Lock {
    pub id: u64,
    pub token: At,
    pub amount: U256,
    pub payee: At,
    pub deal: [u8; 32],
    pub signers: Vec<At>,
    pub until: u128,
    pub live: bool,
    pub paid: bool,
    pub seats: U256,
    pub buyer: At,
    pub bid: u64,
    pub posted: u128,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Freeze {
    pub id: u64,
    pub seller: At,
    pub to: At,
    pub seats: U256,
    pub deal: [u8; 32],
    pub signers: Vec<At>,
    pub until: u128,
    pub live: bool,
    pub moved: Read<bool>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LockState {
    Held,
    Paid,
    BackToBid,
    BackToPayer,
    Back,
}

impl Lock {
    pub fn is_subscription(&self) -> bool {
        self.bid == 0
    }

    pub fn returned(&self) -> bool {
        !self.live && !self.paid
    }

    pub fn state(&self, restored: Read<bool>) -> LockState {
        match (self.live, self.paid, restored) {
            (true, ..) => LockState::Held,
            (_, true, _) => LockState::Paid,
            _ if self.is_subscription() => LockState::BackToPayer,
            (.., Read::Is(true)) => LockState::BackToBid,
            (.., Read::Is(false)) => LockState::BackToPayer,
            _ => LockState::Back,
        }
    }

    pub fn refund(&self, now: u128, count: Read<u128>, goes: Read<bool>) -> Refund {
        if !self.live {
            return Refund::Never;
        }
        let bare = self.is_subscription() && self.signers.is_empty();
        let when = match count {
            _ if now > self.until => Refund::Now,
            Read::Is(n) if bare && n > self.posted => Refund::Now,
            Read::Unread if bare => Refund::Unread,
            _ => Refund::After(self.until),
        };
        when.unless_stuck(goes)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Collect {
    Pays,
    Ended,
    Over,
    WithTheSeats,
    NoReceipt,
    Frozen,
    Unread,
}

impl Collect {
    pub const fn word(self) -> &'static str {
        match self {
            Collect::Pays => "pays",
            Collect::Ended => "ended",
            Collect::Over => "over",
            Collect::WithTheSeats => "with-the-seats",
            Collect::NoReceipt => "no-receipt",
            Collect::Frozen => "frozen",
            Collect::Unread => "unread",
        }
    }
}

pub fn collect(k: &Lock, book: &At, now: u128, standing: &Read<Option<Vec<Call>>>, receipt: Read<bool>, takes: Read<bool>) -> Collect {
    if !k.live {
        return Collect::Ended;
    }
    if now > k.until {
        return Collect::Over;
    }
    let Some(standing) = standing.known() else { return Collect::Unread };
    let named = standing.as_ref().and_then(|calls| Note::deal_on(calls.first()?, book));
    if named == Some(k.deal) {
        return Collect::WithTheSeats;
    }
    match (receipt, takes) {
        _ if k.signers.is_empty() => Collect::NoReceipt,
        (Read::Is(false), _) => Collect::NoReceipt,
        (_, Read::Is(false)) => Collect::Frozen,
        (Read::Is(true), Read::Is(_) | Read::Moot) => Collect::Pays,
        _ => Collect::Unread,
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FreezeState {
    Standing,
    ToRelease,
    Moved,
    Released,
    Ended,
}

impl Freeze {
    pub fn stands(&self, now: u128) -> bool {
        self.live && now <= self.until
    }

    pub fn state(&self, now: u128) -> FreezeState {
        match (self.live, self.moved) {
            (true, _) if self.stands(now) => FreezeState::Standing,
            (true, _) => FreezeState::ToRelease,
            (_, Read::Is(true)) => FreezeState::Moved,
            (_, Read::Is(false)) => FreezeState::Released,
            _ => FreezeState::Ended,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BidState {
    Open,
    Part,
    Busy,
    Filled,
    Void,
    Late,
    Back,
    Stuck,
    Unread,
}

impl BidState {
    pub const ALL: [BidState; 9] = [BidState::Open, BidState::Part, BidState::Busy, BidState::Filled, BidState::Void, BidState::Late, BidState::Back, BidState::Stuck, BidState::Unread];

    pub const fn word(self) -> &'static str {
        match self {
            BidState::Open => "open",
            BidState::Part => "part",
            BidState::Busy => "busy",
            BidState::Filled => "filled",
            BidState::Void => "void",
            BidState::Late => "late",
            BidState::Back => "back",
            BidState::Stuck => "chains",
            BidState::Unread => "unread",
        }
    }

    pub const fn colour(self) -> Colour {
        match self {
            BidState::Open | BidState::Part | BidState::Busy => Colour::Blue,
            BidState::Filled => Colour::Green,
            _ => Colour::Grey,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Refund {
    Never,
    Now,
    After(u128),
    Frozen,
    Unread,
}

impl Refund {
    fn unless_stuck(self, goes: Read<bool>) -> Refund {
        match (self, goes) {
            (Refund::Now | Refund::After(_), Read::Is(false)) => Refund::Frozen,
            (Refund::Now | Refund::After(_), Read::Unread) => Refund::Unread,
            _ => self,
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Standing {
    pub now: Read<u128>,
    pub bid: Read<Option<Bid>>,
    pub placed: Read<U256>,
    pub filled: Read<U256>,
    pub withdrawn: Read<bool>,
    pub locks: Read<Vec<Lock>>,
    pub count: Read<u128>,
    pub alone: Read<bool>,
    pub closed: Read<bool>,
    pub goes: Read<bool>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct BidAnswer {
    pub state: BidState,
    pub refund: Refund,
    pub busy: U256,
    pub sold: Read<U256>,
}

fn weigh(s: &Standing) -> Option<(BidState, Refund)> {
    let settling = |l: &Vec<Lock>| l.iter().any(|k| k.live);
    let paid = |l: &Vec<Lock>| l.iter().any(|k| k.paid);
    let done = |state| Some((state, Refund::Never));
    let bid = match s.bid.known()? {
        Some(b) if !b.seats.is_zero() => b,
        _ if settling(s.locks.known()?) => return done(BidState::Busy),
        _ if paid(s.locks.known()?) => return done(BidState::Filled),
        Some(_) => return done(BidState::Back),
        None if s.placed.known().is_some() && s.placed == s.filled => return done(BidState::Filled),
        None if s.withdrawn.is(&true) => return done(BidState::Back),
        None => return None,
    };
    let now = *s.now.known()?;
    let bare = bid.signers.is_empty();
    if bare && *s.count.known()? > bid.posted {
        return Some((BidState::Void, Refund::Now));
    }
    if now > bid.until {
        return Some((BidState::Late, Refund::Now));
    }
    let after = Refund::After(bid.until);
    if *s.closed.known()? || (bare && !*s.alone.known()?) {
        return Some((BidState::Stuck, after));
    }
    let taken = s.placed.known().is_some_and(|p| more(p, &bid.seats));
    let state = if settling(s.locks.known()?) { BidState::Busy } else if taken { BidState::Part } else { BidState::Open };
    Some((state, after))
}

fn sold(s: &Standing) -> Read<U256> {
    match (s.locks.known(), s.bid.known()) {
        (None, _) => Read::Unread,
        (Some(l), _) if !l.is_empty() => sum(l.iter().filter(|k| k.paid).map(|k| &k.seats)).into(),
        (_, Some(Some(b))) if !b.signers.is_empty() => Read::Is(U256::ZERO),
        _ => s.filled,
    }
}

pub fn bid_state(s: &Standing) -> BidAnswer {
    let busy = s.locks.known().and_then(|l| sum(l.iter().filter(|k| k.live).map(|k| &k.seats))).unwrap_or(U256::ZERO);
    let (state, refund) = weigh(s).unwrap_or((BidState::Unread, Refund::Unread));
    BidAnswer { state, refund: refund.unless_stuck(s.goes), busy, sold: sold(s) }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Wanted<'a> {
    pub deal: [u8; 32],
    pub to: At,
    pub seats: U256,
    pub signers: &'a [At],
}

impl Wanted<'_> {
    fn same_deal(&self, f: &Freeze) -> bool {
        f.deal == self.deal
    }

    fn same_seats(&self, f: &Freeze) -> bool {
        self.same_deal(f) && f.to == self.to && f.seats == self.seats
    }

    fn same(&self, f: &Freeze) -> bool {
        self.same_seats(f) && f.signers == self.signers
    }
}

pub fn frozen_by<'a>(list: &'a [Freeze], seller: &At, want: &Wanted<'_>, now: u128) -> Option<&'a Freeze> {
    list.iter().filter(|f| (f.seller == *seller) && want.same(f) && f.stands(now)).max_by_key(|f| f.until)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Held<'a> {
    Moved(&'a Freeze),
    Yes(&'a Freeze),
    Over(&'a Freeze),
    OtherSigners,
    No,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Holds<'a> {
    pub list: &'a [Freeze],
    pub ties: Option<&'a Read<Vec<(u64, u64)>>>,
    pub lock: u64,
    pub sellers: &'a [At],
}

impl<'a> Holds<'a> {
    pub fn tied(&self) -> Option<&'a Freeze> {
        let id = *pays(self.ties?, self.lock).known()?;
        self.list.iter().find(|f| f.id == id)
    }

    fn best(of: &[&'a Freeze], now: u128) -> Option<Held<'a>> {
        let longest = |of: Vec<&'a Freeze>| of.into_iter().max_by_key(|f| f.until);
        if let Some(f) = of.iter().find(|f| f.state(now) == FreezeState::Moved) {
            return Some(Held::Moved(f));
        }
        if of.iter().any(|f| f.state(now) == FreezeState::Ended) {
            return None;
        }
        let up = longest(of.iter().copied().filter(|f| f.stands(now)).collect());
        Some(up.map(Held::Yes).or(longest(of.to_vec()).map(Held::Over)).unwrap_or(Held::No))
    }
}

pub fn counted<'a>(of: &Holds<'a>, want: &Wanted<'_>, now: u128) -> Option<Held<'a>> {
    if of.ties.is_some() {
        let f = of.tied()?;
        return if want.same(f) { Holds::best(&[f], now) } else { Some(Held::No) };
    }
    let same: Vec<&Freeze> = of.list.iter().filter(|f| want.same(f)).collect();
    let own: Vec<&Freeze> = same.iter().copied().filter(|f| of.sellers.contains(&f.seller)).collect();
    if !own.is_empty() {
        return Holds::best(&own, now);
    }
    Some(match Holds::best(&same, now)? {
        Held::Over(_) | Held::No if of.list.iter().any(|f| want.same_seats(f) && f.stands(now)) => Held::OtherSigners,
        Held::Over(_) => Held::No,
        held => held,
    })
}

pub fn pays(tied: &Read<Vec<(u64, u64)>>, lock: u64) -> Read<u64> {
    let ties = match tied {
        Read::Is(t) => t,
        _ => return Read::Unread,
    };
    ties.iter().find(|(_, l)| *l == lock).map(|(f, _)| *f).into()
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Slot {
    Waiting,
    Going,
    Taken,
    Gone,
    Closed,
}

pub fn slot(count: u128, posted: u128, last_is_its_minting: bool, closed: bool) -> Slot {
    if count > posted {
        Slot::Gone
    } else if closed {
        Slot::Closed
    } else if last_is_its_minting {
        Slot::Going
    } else if count < posted {
        Slot::Waiting
    } else {
        Slot::Taken
    }
}
