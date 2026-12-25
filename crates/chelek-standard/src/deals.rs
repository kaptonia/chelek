use std::collections::{BTreeMap, BTreeSet};

use chelek_literals::trace::{mark, Feature};
use chelek_literals::u256::U256;
use chelek_rules::book::{Freeze, Slot};
use chelek_rules::copies::Register;
use chelek_rules::gate::{Backed, Leg, Minting, Order, Signing, Trade};
use chelek_rules::motion::{Motion, State};
use chelek_rules::note::Note;
use chelek_rules::read::{Read, Word};
use chelek_rules::stage::{Carried, Deal, Receipts};

use crate::ask::{by_two, known, Addr, Batch, Hears};
use crate::frozen::Probe;
use crate::market::{bids, lock, mine, minting, order_of, proposed, Bid, Held, Side};
use crate::motion::{self, Given, Look, Reading};
use crate::present::Presence;
use crate::views::company as v;

pub struct Judges<'a> {
    pub state: &'a dyn Fn(&Motion) -> State,
    pub slot: fn(u128, u128, bool, bool) -> Slot,
}

pub struct Party<'a> {
    pub side: Side<'a>,
    pub ground: &'a Presence,
    pub to: Addr,
    pub sellers: Vec<Addr>,
    pub key: Addr,
    pub given: Given,
}

pub struct Asked<'a> {
    pub paying: u64,
    pub lock: u64,
    pub parties: Vec<Party<'a>>,
    pub receipt: Read<Receipts>,
    pub made_up: BTreeSet<u64>,
    pub judges: Judges<'a>,
}

pub struct Paying {
    pub held: Read<Held>,
    pub bid: Read<Option<Bid>>,
}

struct Totals {
    successor: Read<Option<Addr>>,
    count: Read<u128>,
    standing: Read<Option<u64>>,
    seats: Read<u128>,
    window: Read<u64>,
}

fn n(w: &U256) -> u128 {
    Word(*w).count()
}

fn map<T, U>(r: Read<T>, f: impl FnOnce(T) -> U) -> Read<U> {
    match r {
        Read::Is(x) => Read::Is(f(x)),
        Read::Moot => Read::Moot,
        Read::Unread => Read::Unread,
    }
}

impl Party<'_> {
    fn chain(&self) -> u64 {
        self.side.net.chain()
    }

    fn totals(&self, hears: Hears) -> Totals {
        let c = &self.side.homes.at;
        let mut b = Batch::default();
        let (s, count, standing, seats, window) = (b.put(v::successor(c)), b.put(v::proposal_count(c)), b.put(v::standing(c)), b.put(v::seat_count(c)), b.put(v::window(c)));
        let a = b.go(self.side.net, self.side.at);
        let narrow = |w: U256| if let [n, 0, 0, 0] = w.0 { Some(n) } else { None };
        Totals {
            successor: map(hears.read(a.of(&s), |x| *x == [0; 20]), |x| (x != [0; 20]).then_some(x)),
            count: map(hears.read(a.of(&count), U256::is_zero), |x| n(&x)),
            standing: map(hears.read(a.of(&standing), U256::is_zero), |x| narrow(x).and_then(|x| x.checked_sub(1))),
            seats: map(hears.read(a.of(&seats), U256::is_zero), |x| n(&x)),
            window: hears.read(a.of(&window), U256::is_zero).known().copied().and_then(narrow).into(),
        }
    }

    fn minted(&self, deal: &[u8; 32], paying: u64, hears: Hears) -> Read<Vec<Reading>> {
        let s = &self.side;
        let look = Look { net: s.net, doing: s.doing, ground: self.ground, homes: s.homes, at: s.at, earlier: None, key: self.key, former: Vec::new(), given: Given { lock_elsewhere: self.chain() != paying, ..self.given.clone() } };
        map(s.noted(deal, hears), |ids| ids.into_iter().map(|id| motion::read(&look, id)).collect())
    }

    fn holds(&self, deal: &[u8; 32], hears: Hears) -> (Read<Vec<Freeze>>, Read<Vec<(u64, u64)>>) {
        let list = self.side.holds(deal, hears);
        let ties = match &list {
            Read::Is(l) => self.side.ties(l, hears),
            _ => Read::Unread,
        };
        (list, ties)
    }
}

fn all<T>(rows: impl IntoIterator<Item = Read<T>>) -> Read<Vec<T>> {
    rows.into_iter().map(|r| if let Read::Is(x) = r { Some(x) } else { None }).collect::<Option<Vec<T>>>().into()
}

impl Asked<'_> {
    fn payer(&self) -> Option<&Party<'_>> {
        self.parties.iter().find(|p| p.chain() == self.paying)
    }

    pub fn paying(&self) -> Paying {
        let Some(p) = self.payer() else { return Paying { held: Read::Unread, bid: Read::Unread } };
        let s = &p.side;
        let Read::Is(Some(held)) = lock(s.net, &s.homes, self.lock, s.at) else { return Paying { held: Read::Unread, bid: Read::Unread } };
        let bid = if held.lock.bid == 0 { Read::Moot } else { bids(s.net, &s.homes, &[held.lock.bid], s.at).pop().map_or(Read::Unread, |(_, b)| b) };
        Paying { held: Read::Is(held), bid }
    }

    fn taken(&self, k: &Held) -> Read<bool> {
        let Some(p) = self.payer().filter(|_| k.lock.signers.is_empty() && k.lock.bid == 0) else { return Read::Moot };
        let t = p.totals(Hears::Shown);
        let (Read::Is(count), Read::Is(successor)) = (t.count, t.successor) else { return Read::Unread };
        let c = &p.side.homes.at;
        let last = u64::try_from(count).ok().and_then(|n| n.checked_sub(1));
        let its = match last {
            None => false,
            Some(i) => {
                let mut b = Batch::default();
                let (s, e) = (b.put(v::calls_of(c, U256::from_u64(i))), b.put(v::issue_of(c, U256::from_u64(i))));
                let a = b.go(p.side.net, p.side.at);
                let (o, two) = (&p.side.homes.organs.book, by_two(&a.of(&e)));
                match (a.known(&s), a.known(&e)) {
                    (Read::Is(calls), Read::Is(issue)) if two || Note::by_the_book(&issue, o) || calls.first().and_then(|c| Note::deal_on(c, o)) != Some(k.lock.deal) => Note::mints(&calls, &issue, o) == Some(k.lock.deal),
                    _ => return Read::Unread,
                }
            }
        };
        Read::Is(matches!((self.judges.slot)(count, k.lock.posted, its, successor.is_some()), Slot::Taken | Slot::Gone))
    }

    pub fn deal(&self) -> Deal {
        mark(Feature::A5);
        let paying = self.paying();
        let held = paying.held.known();
        let sale = held.is_none_or(|k| k.lock.bid != 0);
        let mut legs = BTreeMap::new();
        let mut closed = Read::Is(false);
        for p in &self.parties {
            let totals = p.totals(Hears::Shown);
            closed = match (closed, totals.successor) {
                (Read::Is(was), Read::Is(s)) => Read::Is(was || s.is_some()),
                _ => Read::Unread,
            };
            let (Some(k), Read::Is(now)) = (held, p.side.now()) else { continue };
            let carried = if sale {
                match p.holds(&k.lock.deal, Hears::Shown) {
                    (Read::Is(freezes), ties) => Carried::Sale { to: p.to, sellers: p.sellers.clone(), ties, freezes },
                    _ => continue,
                }
            } else {
                match p.minted(&k.lock.deal, self.paying, Hears::Shown) {
                    Read::Is(rows) => match all(rows.iter().map(|r| proposed(r, (self.judges.state)(&r.motion)))) {
                        Read::Is(issues) => Carried::Subscription { standing: totals.standing, issues },
                        _ => continue,
                    },
                    _ => continue,
                }
            };
            legs.insert(p.chain(), (now, carried));
        }
        Deal {
            trade: if sale { Trade::Sale } else { Trade::Subscription },
            paying: self.paying,
            lock: map(paying.held.clone(), |k| k.lock),
            receipt: self.receipt,
            closed,
            taken: held.map_or(Read::Unread, |k| self.taken(k)),
            made_up: self.made_up.clone(),
            chains: self.parties.iter().map(Party::chain).collect(),
            legs,
        }
    }

    pub fn signing(&self, register: Register, own: Option<Order>, keys: &BTreeSet<Addr>, backed: &BTreeMap<u64, Backed>) -> Signing {
        mark(Feature::A5);
        let paying = self.paying();
        let held = paying.held.known();
        let sale = held.is_none_or(|k| k.lock.bid != 0);
        let mut legs = BTreeMap::new();
        let mut order = own.map_or(Read::Unread, Read::Is);
        for p in &self.parties {
            let t = p.totals(Hears::Two);
            let of_deal = held.map(|k| k.lock.deal);
            let (freezes, ties) = match of_deal.filter(|_| sale) {
                Some(d) => p.holds(&d, Hears::Two),
                None => (Read::Moot, Read::Moot),
            };
            let mintings: Read<Vec<Minting>> = match of_deal.filter(|_| !sale) {
                Some(d) => match p.minted(&d, self.paying, Hears::Two) {
                    Read::Is(rows) => all(rows.iter().map(|r| minting(r, (self.judges.state)(&r.motion)))),
                    _ => Read::Unread,
                },
                None => Read::Moot,
            };
            if let (Some(k), true, Read::Unread) = (held, p.chain() == self.paying, &order) {
                let tie = ties.known().and_then(|t| t.iter().find(|(_, l)| *l == k.lock.id)).map(|(f, _)| *f);
                let tied = freezes.known().and_then(|l| l.iter().find(|f| Some(f.id) == tie));
                order = order_of(k, paying.bid.known().and_then(Option::as_ref), tied);
            }
            let leg = Leg {
                company: p.side.homes.at,
                book: p.side.homes.organs.book,
                now: p.side.now(),
                to: p.to,
                mine: mine(p.side.net, &p.to, keys, p.side.at),
                sellers: p.sellers.clone(),
                ties,
                freezes,
                mintings,
                standing: t.standing,
                successor: t.successor,
                unexecuted: p.side.unexecuted(),
                seats: t.seats,
                window: t.window,
                backed: backed.get(&p.chain()).copied().map_or(Read::Unread, Read::Is),
            };
            legs.insert(p.chain(), leg);
        }
        let takes = match (held, self.payer()) {
            (Some(k), Some(p)) => {
                let s = &p.side;
                Probe { net: s.net, doing: s.doing, homes: s.homes, token: k.lock.token }.takes_by_two(&s.homes.organs.book, &k.lock.payee, s.at)
            }
            _ => Read::Unread,
        };
        Signing {
            trade: if sale { Trade::Sale } else { Trade::Subscription },
            paying: self.paying,
            lock: map(paying.held.clone(), |k| k.lock),
            order,
            wallet: self.payer().map(|p| p.side.homes.organs.wallet).unwrap_or_default(),
            payee_takes: takes,
            register,
            legs,
        }
    }
}

pub fn goes_back(s: &Side<'_>, k: &Held) -> Read<bool> {
    let back = known(crate::succession::current(s.net, &k.payer, s.at));
    let Read::Is(to) = back else { return Read::Unread };
    Probe { net: s.net, doing: s.doing, homes: s.homes, token: k.lock.token }.takes(&s.homes.organs.book, &to, s.at)
}

pub struct Standing {
    pub bid: Read<Option<Bid>>,
    pub rules: chelek_rules::book::Standing,
}

pub fn standing(s: &Side<'_>, id: u64) -> Standing {
    mark(Feature::A5);
    let bid = bids(s.net, &s.homes, &[id], s.at).pop().map_or(Read::Unread, |(_, b)| b);
    let c = &s.homes.at;
    let mut b = Batch::default();
    let (count, successor, held) = (b.put(v::proposal_count(c)), b.put(v::successor(c)), b.put(crate::views::book::lock_count(&s.homes.organs.book)));
    let a = b.go(s.net, s.at);
    let sure = by_two(&a.of(&held));
    let locks = match a.firm(&held).known().copied().and_then(crate::market::narrow) {
        Some(n) => match crate::market::indexed(crate::market::locks(s.net, &s.homes, &(1..=n).collect::<Vec<_>>(), s.at)) {
            Read::Is(m) => Some(m.into_values().map(|k| k.lock).filter(|k| k.bid == id).collect()).filter(|l: &Vec<_>| sure || !l.is_empty()).into(),
            _ => Read::Unread,
        },
        _ => Read::Unread,
    };
    let goes = match &bid {
        Read::Is(Some(b)) if !b.seats.is_zero() => match known(crate::succession::current(s.net, &b.payer, s.at)) {
            Read::Is(to) => Probe { net: s.net, doing: s.doing, homes: s.homes, token: b.token }.takes(&s.homes.organs.book, &to, s.at),
            _ => Read::Unread,
        },
        _ => Read::Moot,
    };
    let rules = chelek_rules::book::Standing {
        now: s.now(),
        bid: map(bid.clone(), |b| b.map(|b| b.rules())),
        placed: s.placed(id),
        filled: s.filled(id),
        withdrawn: s.withdrawn(id),
        locks,
        count: map(a.firm(&count), |x| n(&x)),
        alone: crate::market::alone(s.net, &s.homes, s.at).into(),
        closed: map(a.firm(&successor), |x| x != [0; 20]),
        goes,
    };
    Standing { bid, rules }
}
