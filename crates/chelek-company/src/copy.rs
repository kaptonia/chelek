use std::collections::{BTreeMap, BTreeSet};

use chelek_chain::act::Doing;
use chelek_chain::view::{self, Said};
use chelek_chain::{At, Net};
use chelek_literals::gas::View;
use chelek_literals::law;
use chelek_literals::u256::U256;
use chelek_proposal::{Call, Minted};
use chelek_rules::action::{Action, OwnAct, WalletAct};
use chelek_rules::book::Freeze;
use chelek_rules::motion::{Recorded, Retention};
use chelek_rules::read::{Place, Read, Word};
use chelek_scan::history::{self, Span, When};
use chelek_standard::act::{decode, Homes, Known};
use chelek_standard::ask::{firm, known, Addr, Answers, Batch, Hears, Slot};
use chelek_standard::company::{book_open, records};
use chelek_standard::market::{self, Bid, Held, Side};
use chelek_standard::motion::epoch_in;
use chelek_standard::sol;
use chelek_standard::succession;
use chelek_standard::views::{company as v, succession as s, token, Proposal};

use crate::kept::Lasting;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Posted {
    pub id: u64,
    pub proposer: Addr,
    pub state: Recorded,
    pub structural: bool,
    pub deadline: u128,
    pub expiry: u128,
    pub token: Addr,
    pub share: U256,
    pub window: u128,
    pub digest: [u8; 32],
    pub file_hash: [u8; 32],
    pub calls: Vec<Call>,
    pub issue: Vec<Minted>,
    pub affirmers: Vec<Addr>,
    pub seats_at_posting: u128,
    pub epoch: u32,
    pub affirmed: Read<u128>,
}

impl Posted {
    pub fn settled(&self) -> bool {
        matches!(self.state, Recorded::Executed | Recorded::Objected)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Seated {
    pub at: Addr,
    pub seats: Read<u128>,
    pub on_hold: Read<(u128, u128)>,
    pub current: Read<Addr>,
    pub binding: Read<(Addr, Addr, bool)>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Manager {
    pub named: Addr,
    pub root: Addr,
    pub active: bool,
    pub epoch: u32,
    pub tags: Vec<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Coin {
    pub at: Addr,
    pub company: Read<U256>,
    pub wallet: Read<U256>,
    pub ledger: Read<U256>,
    pub book: Read<U256>,
    pub owed: Read<U256>,
    pub retention: Read<Retention>,
    pub allowed: Vec<(Addr, Read<U256>)>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Books {
    pub open: Read<bool>,
    pub bids: Read<Vec<Bid>>,
    pub locks: Read<Vec<Held>>,
    pub freezes: Read<Vec<Freeze>>,
    pub ties: Read<Vec<(u64, u64)>>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Copy {
    pub place: Place,
    pub homes: Homes,
    pub when: Option<When>,
    pub salt: Read<[u8; 32]>,
    pub charter_hash: Read<[u8; 32]>,
    pub window: Read<u128>,
    pub schedule: Read<(U256, Box<[[u8; 32]; 40]>, U256)>,
    pub seats: Read<u128>,
    pub standing: Read<Option<u64>>,
    pub successor: Read<Option<Addr>>,
    pub records: Read<BTreeMap<u64, Addr>>,
    pub roster: Read<Vec<Seated>>,
    pub proposals: Vec<(u64, Read<Posted>)>,
    pub twice: BTreeSet<u64>,
    pub count: Read<u64>,
    pub managers: Read<Vec<Manager>>,
    pub coins: Vec<Coin>,
    pub booked: Span,
    pub books: Books,
}

impl Copy {
    pub fn whole(&self) -> bool {
        self.count.known().is_some_and(|n| *n == self.proposals.len() as u64) && self.proposals.iter().all(|(_, p)| p.known().is_some())
    }
}

pub struct Look<'a> {
    pub net: &'a Net,
    pub doing: &'a Doing,
    pub homes: Homes,
    pub at: At,
    pub coins: &'a [Addr],
    pub lasting: &'a Lasting,
}

const NOBODY: Addr = [0; 20];

fn n(w: U256) -> u128 {
    Word(w).count()
}

fn narrow(w: U256) -> Option<u64> {
    let [n, 0, 0, 0] = w.0 else { return None };
    Some(n)
}

fn then<T, U>(r: Read<T>, f: impl FnOnce(T) -> U) -> Read<U> {
    match r {
        Read::Is(x) => Read::Is(f(x)),
        Read::Moot => Read::Moot,
        Read::Unread => Read::Unread,
    }
}

fn each<T>(rows: Vec<(u64, Read<Option<T>>)>) -> Read<Vec<T>> {
    let all: Option<Vec<Option<T>>> = rows.into_iter().map(|(_, r)| if let Read::Is(x) = r { Some(x) } else { None }).collect();
    all.map(|l| l.into_iter().flatten().collect()).into()
}

impl Look<'_> {
    fn posted(&self, count: u64, people: u64) -> (Vec<(u64, Read<Posted>)>, Batch, Vec<Asked>) {
        let c = &self.homes.at;
        let mut b = Batch::default();
        let (mut have, mut asked) = (Vec::new(), Vec::new());
        for id in 0..count {
            if let Some(p) = self.lasting.of(id) {
                have.push((id, Read::Is(p.clone())));
                continue;
            }
            let w = U256::from_u64(id);
            asked.push(Asked {
                id,
                proposal: b.put(v::proposal_of(c, w).of(View::Proposal, people)),
                calls: b.put(v::calls_of(c, w)),
                issue: b.put(v::issue_of(c, w)),
                affirmers: b.put(v::affirmers_of(c, w).of(View::Affirmers, people)),
                seats: b.put(v::seats_at_posting(c, w)),
            });
        }
        (have, b, asked)
    }

    fn epochs(&self, ids: &[u64]) -> BTreeMap<u64, Said<[u8; 32]>> {
        let at: Option<Vec<[u8; 32]>> = ids.iter().map(|id| self.homes.generation.slots.proposal(*id)).collect();
        let Some(at) = at else { return BTreeMap::new() };
        let said = view::slots(self.net, &self.homes.at, &at, self.at);
        ids.iter().copied().zip(said).collect()
    }

    fn actions(&self, p: &Posted, k: &Known) -> Vec<Action> {
        p.calls.iter().map(|c| decode(c, k)).collect()
    }

    fn managers(&self, named: &BTreeSet<Addr>) -> Read<Vec<Manager>> {
        let c = &self.homes.at;
        let mut b = Batch::default();
        let rows: Vec<_> = named.iter().map(|m| (*m, b.bytes(&s::root(&law::SUCCESSION_BOOK_BYTES, *m)), b.put(v::manager_of(c, *m)))).collect();
        let a = b.go(self.net, self.at);
        let mut roots = BTreeSet::new();
        let mut out = Vec::new();
        for (m, root, is) in &rows {
            let (Read::Is(root), Read::Is((active, epoch, tags))) = (known(succession::as_the_contracts_read(*m, a.raw(*root))), a.known(is)) else { return Read::Unread };
            if roots.insert(root) {
                out.push(Manager { named: *m, root, active, epoch, tags });
            }
        }
        Read::Is(out)
    }

    fn coins(&self, all: &BTreeSet<Addr>, allowed: &BTreeSet<(Addr, Addr)>) -> Vec<Coin> {
        let (c, o) = (&self.homes.at, self.homes.organs);
        let mut b = Batch::default();
        let rows: Vec<_> = all
            .iter()
            .map(|t| {
                let held = [*c, o.wallet, o.ledger, o.book].map(|w| b.put(token::balance(t, w)));
                let spenders: Vec<_> = allowed.iter().filter(|(coin, _)| coin == t).map(|(_, who)| (*who, b.put(token::allowance(t, o.wallet, *who)))).collect();
                (*t, held, b.put(v::owed(c, *t)), b.put(v::retention(c, *t)), spenders)
            })
            .collect();
        let a = b.go(self.net, self.at);
        rows.iter()
            .map(|(t, [x, w, l, k], owed, keep, spenders)| Coin {
                at: *t,
                company: a.known(x),
                wallet: a.known(w),
                ledger: a.known(l),
                book: a.known(k),
                owed: a.known(owed),
                retention: then(a.known(keep), |r| r.0),
                allowed: spenders.iter().map(|(who, s)| (*who, a.known(s))).collect(),
            })
            .collect()
    }

    fn books(&self) -> Books {
        let open = known(book_open(self.net, &self.homes, self.at));
        if open != Read::Is(true) {
            return if open.is(&false) { Books { open, bids: Read::Moot, locks: Read::Moot, freezes: Read::Moot, ties: Read::Moot } } else { Books { open, bids: Read::Unread, locks: Read::Unread, freezes: Read::Unread, ties: Read::Unread } };
        }
        let side = Side { net: self.net, doing: self.doing, homes: self.homes, at: self.at };
        let counts = market::counts(self.net, &self.homes, self.at);
        let ids = |n: &Read<u64>| n.known().map(|n| (1..=*n).collect::<Vec<u64>>());
        let bids = ids(&counts.bids).map_or(Read::Unread, |i| each(market::bids(self.net, &self.homes, &i, self.at)));
        let locks = ids(&counts.locks).map_or(Read::Unread, |i| market::unbroken(market::locks(self.net, &self.homes, &i, self.at)));
        let freezes = ids(&counts.freezes).map_or(Read::Unread, |i| market::unbroken(side.freezes(&i)));
        let ties = match &freezes {
            Read::Is(l) => side.ties(l, Hears::Two),
            _ => Read::Unread,
        };
        Books { open, bids, locks, freezes, ties }
    }

    pub fn read(&self) -> Copy {
        crate::mark::mark(crate::mark::FEATURE);
        let (net, at, c) = (self.net, self.at, &self.homes.at);
        let mut b = Batch::default();
        let (salt, charter, window, schedule) = (b.put(v::founding_salt(c)), b.put(v::charter_hash(c)), b.put(v::window(c)), b.put(v::schedule(c)));
        let (seats, standing, successor, count, holders) = (b.put(v::seat_count(c)), b.put(v::standing(c)), b.put(v::successor(c)), b.put(v::proposal_count(c)), b.put(v::holders(c)));
        let a = b.go(net, at);
        let count: Read<u64> = a.known(&count).known().copied().and_then(narrow).into();
        let people: Read<Vec<Addr>> = a.known(&holders);
        let many = people.known().map_or(200, |l| l.len() as u64).max(1);

        let (mut proposals, mut b, asked) = self.posted(count.known().copied().unwrap_or(0), many);
        let rows: Vec<_> = people
            .known()
            .into_iter()
            .flatten()
            .map(|h| (*h, b.put(v::seats_of(c, *h)), b.put(v::held_seats(c, *h, self.homes.organs.book)), b.bytes(&s::current(&law::SUCCESSION_BOOK_BYTES, *h)), b.put(v::binding_of(c, *h))))
            .collect();
        let second = b.go(net, at);
        let slots = self.epochs(&asked.iter().map(|a| a.id).collect::<Vec<_>>());
        let mut twice: BTreeSet<u64> = proposals.iter().map(|(id, _)| *id).collect();
        for x in &asked {
            let slot = slots.get(&x.id);
            if x.twice(&second) && slot.is_some_and(by_two) {
                twice.insert(x.id);
            }
            proposals.push((x.id, x.told(&second, slot.cloned().map(known).and_then(|w| w.known().copied()).as_ref()).into()));
        }
        proposals.sort_by_key(|(id, _)| *id);
        let seated = |(h, seats, held, current, bound): &(Addr, _, _, usize, _)| Seated {
            at: *h,
            seats: then(second.known(seats), n),
            on_hold: then(second.known(held), |(book, all): (U256, U256)| (n(book), n(all))),
            current: known(succession::as_the_contracts_read(*h, second.raw(*current))),
            binding: second.known(bound),
        };
        let roster = then(people, |_| rows.iter().map(seated).collect());

        let k = Known { own: Some(self.homes), tokens: self.coins.to_vec(), ..Known::default() };
        let (mut named, mut coins, mut allowed) = (BTreeSet::new(), self.coins.iter().copied().collect::<BTreeSet<Addr>>(), BTreeSet::new());
        for p in proposals.iter().filter_map(|(_, p)| p.known()) {
            if p.token != NOBODY {
                coins.insert(p.token);
            }
            for act in self.actions(p, &k) {
                match act {
                    Action::Wallet(WalletAct::Pay { token, .. } | WalletAct::Sweep { token }) => drop(coins.insert(token)),
                    Action::Own(OwnAct::SetRetention(keep)) => drop(coins.insert(keep.token())),
                    Action::Wallet(WalletAct::Allow { token, spender, .. }) if p.state == Recorded::Executed => {
                        coins.insert(token);
                        allowed.insert((token, spender));
                    }
                    Action::Own(OwnAct::Appoint { who, .. }) if p.state == Recorded::Executed => drop(named.insert(who)),
                    _ => {}
                }
            }
        }
        let every = count.known().is_some_and(|n| *n == proposals.len() as u64) && proposals.iter().all(|(_, p)| p.known().is_some());
        let told = history::read(self.doing, net, &history::Asked { who: &[*c], kinds: &[sol::company::EV_BOOKED], named: None, from: net.standard_from().unwrap_or(0) }, at);
        coins.extend(told.logs.iter().filter_map(|l| <Addr>::try_from(&l.topics.get(1)?[12..]).ok()));

        Copy {
            place: Place { chain: net.chain(), at: *c },
            homes: self.homes,
            when: view::now(net, at).ok().map(|time| When { block: at.block(), time }),
            salt: a.known(&salt),
            charter_hash: a.known(&charter),
            window: then(a.known(&window), n),
            schedule: then(a.known(&schedule), |(offset, mask, watched)| (offset, Box::new(mask), watched)),
            seats: then(a.known(&seats), n),
            standing: then(a.known(&standing), |x| narrow(x).and_then(|x| x.checked_sub(1))),
            successor: then(a.firm(&successor), |x| (x != NOBODY).then_some(x)),
            records: firm(records(net, &self.homes, at)),
            roster,
            managers: if every { self.managers(&named) } else { Read::Unread },
            coins: self.coins(&coins, &allowed),
            booked: told.span,
            books: self.books(),
            proposals,
            twice,
            count,
        }
    }
}

fn by_two<T, N>(s: &Said<T, N>) -> bool {
    matches!(s, Said::Yes(..))
}

struct Asked {
    id: u64,
    proposal: Slot<Proposal>,
    calls: Slot<Vec<Call>>,
    issue: Slot<Vec<Minted>>,
    affirmers: Slot<Vec<Addr>>,
    seats: Slot<U256>,
}

impl Asked {
    fn twice(&self, a: &Answers) -> bool {
        by_two(&a.of(&self.proposal)) && by_two(&a.of(&self.calls)) && by_two(&a.of(&self.issue)) && by_two(&a.of(&self.affirmers)) && by_two(&a.of(&self.seats))
    }

    fn told(&self, a: &Answers, slot: Option<&[u8; 32]>) -> Option<Posted> {
        let (Read::Is(p), Read::Is(calls), Read::Is(issue), Read::Is(affirmers), Read::Is(seats)) = (a.known(&self.proposal), a.known(&self.calls), a.known(&self.issue), a.known(&self.affirmers), a.known(&self.seats)) else { return None };
        let r = p.record;
        let over = matches!(r.state, Recorded::Executed | Recorded::Objected);
        Some(Posted {
            id: self.id,
            proposer: p.proposer,
            state: r.state,
            structural: r.structural,
            deadline: r.deadline,
            expiry: r.expiry,
            token: r.token,
            share: r.share,
            window: p.window,
            digest: p.digest,
            file_hash: p.file_hash,
            calls,
            issue,
            affirmers,
            seats_at_posting: n(seats),
            epoch: epoch_in(slot?, &p.proposer, r.state, r.structural)?,
            affirmed: if over { Read::Moot } else { Read::Is(r.affirmed) },
        })
    }
}
