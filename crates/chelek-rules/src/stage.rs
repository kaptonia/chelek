use std::collections::{BTreeMap, BTreeSet};

use crate::book::{counted, Freeze, Held, Holds, Lock, Wanted};
use crate::gate::Trade;
use crate::issue::{farthest, Proposed};
use crate::motion::State;
use crate::read::{At, Colour, Read};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Stage {
    Done,
    ToThaw,
    Ended,
    ToCarry,
    PartOpen,
    PartOver,
    Late,
    ToSign,
    ToHold,
    Refused,
    Void,
    ToPropose,
    ToMint,
    Voting,
    Unread,
}

impl Stage {
    pub const ALL: [Stage; 15] = [
        Stage::Done,
        Stage::ToThaw,
        Stage::Ended,
        Stage::ToCarry,
        Stage::PartOpen,
        Stage::PartOver,
        Stage::Late,
        Stage::ToSign,
        Stage::ToHold,
        Stage::Refused,
        Stage::Void,
        Stage::ToPropose,
        Stage::ToMint,
        Stage::Voting,
        Stage::Unread,
    ];

    pub const fn word(self) -> &'static str {
        match self {
            Stage::Done => "done",
            Stage::ToThaw => "thaw",
            Stage::Ended => "ended",
            Stage::ToCarry => "carry",
            Stage::PartOpen => "part",
            Stage::PartOver => "partial",
            Stage::Late => "late",
            Stage::ToSign => "sign",
            Stage::ToHold => "hold",
            Stage::Refused | Stage::Void => "refused",
            Stage::ToPropose => "propose",
            Stage::ToMint => "mint",
            Stage::Voting => "vote",
            Stage::Unread => "unread",
        }
    }

    pub const fn colour(self, mine: bool) -> Colour {
        match self {
            Stage::Done => Colour::Green,
            Stage::ToCarry | Stage::ToMint => Colour::Blue,
            Stage::PartOpen | Stage::Refused => Colour::Red,
            Stage::ToSign | Stage::ToHold | Stage::ToPropose | Stage::Voting if mine => Colour::Yellow,
            _ => Colour::Grey,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Carried {
    Sale { to: At, sellers: Vec<At>, ties: Read<Vec<(u64, u64)>>, freezes: Vec<Freeze> },
    Subscription { standing: Read<Option<u64>>, issues: Vec<Proposed> },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Receipts {
    None,
    Gathered,
    Shown,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Deal {
    pub trade: Trade,
    pub paying: u64,
    pub lock: Read<Lock>,
    pub receipt: Read<Receipts>,
    pub closed: Read<bool>,
    pub taken: Read<bool>,
    pub made_up: BTreeSet<u64>,
    pub chains: Vec<u64>,
    pub legs: BTreeMap<u64, (u128, Carried)>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Leg {
    Moved,
    Good,
    Over,
    Dead,
    Voting,
    None,
}

#[derive(Clone, Copy, Debug)]
struct Seen {
    leg: Leg,
    on: Option<u64>,
    on_hold: bool,
}

struct Walk<'a> {
    of: &'a Deal,
    lock: &'a Lock,
    signers: &'a [At],
}

impl<'a> Walk<'a> {
    fn of(d: &'a Deal) -> Option<Walk<'a>> {
        let lock = d.lock.known()?;
        let signers = match (d.trade, d.legs.get(&d.paying)) {
            (Trade::Subscription, _) => &lock.signers,
            (Trade::Sale, Some((_, Carried::Sale { sellers, ties, freezes, .. }))) => &Holds { list: freezes, ties: Some(ties), lock: lock.id, sellers }.tied().filter(|f| !f.signers.is_empty())?.signers,
            _ => return None,
        };
        Some(Walk { of: d, lock, signers })
    }

    fn seen(&self, chain: u64) -> Option<Seen> {
        let (now, carried) = self.of.legs.get(&chain)?;
        let mut s = match carried {
            Carried::Sale { to, sellers, ties, freezes } => {
                let want = Wanted { deal: self.lock.deal, to: *to, seats: self.lock.seats, signers: self.signers };
                let of = Holds { list: freezes, ties: (chain == self.of.paying).then_some(ties), lock: self.lock.id, sellers };
                let tied = of.tied().map(|f| f.id);
                let (leg, on) = match counted(&of, &want, *now)? {
                    Held::Moved(f) => (Leg::Moved, Some(f.id)),
                    Held::Yes(f) => (Leg::Good, Some(f.id)),
                    Held::Over(f) => (Leg::Over, Some(f.id)),
                    Held::OtherSigners | Held::No => (Leg::None, None),
                };
                Seen { leg, on, on_hold: freezes.iter().any(|f| f.live && f.deal == self.lock.deal && (sellers.contains(&f.seller) || tied == Some(f.id))) }
            }
            Carried::Subscription { standing, issues } => {
                let ranked = issues.iter().any(|p| p.is_final) && !issues.iter().any(|p| p.state == State::Executed);
                let first = farthest(issues, if ranked { *standing.known()? } else { None });
                if first.is_some_and(|p| p.state != State::Executed) && issues.iter().any(|p| p.state == State::Unread) {
                    return None;
                }
                let leg = match first.map(|p| p.state) {
                    None => Leg::None,
                    Some(State::Executed) => Leg::Moved,
                    Some(State::Sign | State::Settle | State::Ready) => Leg::Good,
                    Some(s) if s.failed() => Leg::Dead,
                    Some(_) => Leg::Voting,
                };
                Seen { leg, on: first.map(|p| p.id), on_hold: false }
            }
        };
        if self.lock.paid && self.of.made_up.contains(&chain) {
            s.leg = Leg::Moved;
        }
        Some(s)
    }
}

pub fn to_carry(d: &Deal) -> BTreeMap<u64, u64> {
    let Some(w) = Walk::of(d) else { return BTreeMap::new() };
    d.chains.iter().filter_map(|c| Some((*c, w.seen(*c).filter(|s| s.leg == Leg::Good)?.on?))).collect()
}

fn weigh(d: &Deal) -> Option<Stage> {
    let w = Walk::of(d)?;
    let k = w.lock;
    let legs: Vec<Seen> = d.chains.iter().map(|c| w.seen(*c)).collect::<Option<_>>()?;
    let any = |want: Leg| legs.iter().any(|l| l.leg == want);
    let every = |want: Leg| legs.iter().all(|l| l.leg == want);
    let on_hold = legs.iter().any(|l| l.on_hold);
    if k.paid && every(Leg::Moved) {
        return Some(Stage::Done);
    }
    if k.returned() {
        return Some(match () {
            () if any(Leg::Moved) => Stage::PartOpen,
            () if on_hold => Stage::ToThaw,
            () => Stage::Ended,
        });
    }
    let moved = k.paid || any(Leg::Moved);
    let receipt = if moved { Receipts::Shown } else { *d.receipt.known()? };
    let begun = receipt == Receipts::Shown;
    if any(Leg::Good) && (begun || receipt == Receipts::Gathered) {
        return Some(Stage::ToCarry);
    }
    if begun {
        return Some(if k.live || on_hold { Stage::PartOpen } else { Stage::PartOver });
    }
    if d.legs.get(&d.paying)?.0 > k.until || any(Leg::Over) {
        return Some(Stage::Late);
    }
    if d.trade == Trade::Sale {
        return Some(if every(Leg::Good) { Stage::ToSign } else { Stage::ToHold });
    }
    let bare = k.signers.is_empty();
    if every(Leg::None) {
        return Some(match () {
            () if *d.closed.known()? || (bare && *d.taken.known()?) => Stage::Void,
            () => Stage::ToPropose,
        });
    }
    if any(Leg::Dead) || *d.closed.known()? || (bare && *d.taken.known()?) {
        return Some(Stage::Refused);
    }
    Some(match () {
        () if bare && every(Leg::Good) => Stage::ToMint,
        () if !bare && d.legs.values().all(|(_, c)| signs(c)) => Stage::ToSign,
        () => Stage::Voting,
    })
}

fn signs(c: &Carried) -> bool {
    let Carried::Subscription { standing, issues } = c else { return false };
    farthest(issues, standing.known().copied().flatten()).is_some_and(|p| p.state == State::Sign)
}

pub fn stage(d: &Deal) -> Stage {
    weigh(d).unwrap_or(Stage::Unread)
}
