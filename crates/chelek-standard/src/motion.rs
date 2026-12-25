use std::collections::BTreeMap;

use chelek_chain::act::Doing;
use chelek_chain::send::{Again, Deed};
use chelek_chain::view::{self, Said};
use chelek_chain::{At, Net};
use chelek_literals::standard::CURRENT;
use chelek_literals::u256::U256;
use chelek_proposal::{Call, Minted};
use chelek_rules::action::{Action, BookAct, Kind, TokenAct, UpperAct, WalletAct};
use chelek_rules::book::Lock;
use chelek_rules::cause::Stuck;
use chelek_rules::copies::Verdict as Register;
use chelek_rules::motion::{Appointment, Dry, Funder, Me, Motion, Outside, Payer, Purse, Recorded, Stand};
use chelek_rules::note::Note;
use chelek_rules::read::{Place, Read, Word};

use crate::act::{decode, encode, Homes, Known};
use crate::ask::{by_two, denies, firm, known, one, Addr, Batch};
use crate::company::acquainted;
use crate::frozen::{Leg, Probe};
use crate::present::{Contract, Presence};
use crate::refuse::{self, Asked};
use crate::succession;
use crate::views::{book, company as v, copies, succession as s, token};

#[derive(Clone, Debug, Default)]
pub struct Given {
    pub receipt: Read<bool>,
    pub register: Read<Register>,
    pub other_chain_refused: Read<bool>,
    pub kind: Option<Kind>,
    pub outside: Outside,
    pub through: Read<bool>,
    pub upper_voice: Read<bool>,
    pub payer_voice: Read<bool>,
    pub to_sign: Read<bool>,
    pub tokens: Vec<Addr>,
    pub lock_elsewhere: bool,
}

pub struct Look<'a> {
    pub net: &'a Net,
    pub doing: &'a Doing,
    pub ground: &'a Presence,
    pub homes: Homes,
    pub at: At,
    pub earlier: Option<At>,
    pub key: Addr,
    pub former: Vec<Addr>,
    pub given: Given,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Reading {
    pub motion: Motion,
    pub proposer: Read<Addr>,
    pub digest: Read<[u8; 32]>,
    pub file_hash: Read<[u8; 32]>,
    pub window: Read<u128>,
    pub lacks: Vec<Contract>,
    pub twice: bool,
}

fn n(w: U256) -> u128 {
    Word(w).count()
}

fn then<T, U>(r: &Read<T>, f: impl FnOnce(&T) -> U) -> Read<U> {
    match r {
        Read::Is(x) => Read::Is(f(x)),
        Read::Moot => Read::Moot,
        Read::Unread => Read::Unread,
    }
}

const EPOCH_AT: usize = 8;

pub fn epoch_in(slot: &[u8; 32], proposer: &Addr, state: Recorded, structural: bool) -> Option<u32> {
    let states = [Recorded::Pending, Recorded::Executed, Recorded::Objected, Recorded::Final];
    let same = slot[12..] == proposer[..] && states.get(usize::from(slot[7])) == Some(&state) && slot[6] == u8::from(structural) && slot[..6] == [0; 6];
    same.then(|| u32::from_be_bytes([slot[EPOCH_AT], slot[EPOCH_AT + 1], slot[EPOCH_AT + 2], slot[EPOCH_AT + 3]]))
}

impl Look<'_> {
    fn money(&self, m: &mut Motion) {
        let o = self.homes.organs;
        let (Read::Is(record), Read::Is(issue)) = (m.record, m.issue.clone()) else { return };
        let mut b = Batch::default();
        let gated: Vec<Addr> = issue.iter().filter(|e| e.gated() && e.payer != o.book).fold(Vec::new(), |mut all, e| {
            if !all.contains(&e.payer) {
                all.push(e.payer);
            }
            all
        });
        let id = U256::from_u64(m.id);
        let payers: Vec<_> = gated
            .iter()
            .map(|p| (*p, b.bytes(&s::current(&chelek_literals::law::SUCCESSION_BOOK_BYTES, *p)), b.put(v::issue_consented(&self.homes.at, id, *p)), b.put(token::balance(&record.token, *p)), b.put(token::allowance(&record.token, *p, o.wallet))))
            .collect();
        let mut spent: Vec<Addr> = Vec::new();
        for a in m.actions.known().into_iter().flatten() {
            let t = match a {
                Action::Wallet(WalletAct::Pay { token, .. }) => *token,
                Action::UpperBook { act: BookAct::Bid { token, payer, .. }, .. } if *payer == o.wallet => *token,
                _ => continue,
            };
            if !spent.contains(&t) {
                spent.push(t);
            }
        }
        let purses: Vec<_> = spent.iter().map(|t| (*t, b.put(token::balance(t, o.wallet)), b.put(token::balance(t, o.ledger)), b.put(v::owed(&self.homes.at, *t)), b.put(v::retention(&self.homes.at, *t)))).collect();
        let holders = (!record.share.is_zero()).then(|| b.put(v::holders(&self.homes.at)));
        let deal = m.calls.known().and_then(|c| Note::mints(c, &issue, &o.book));
        let lock = deal.map(|d| b.put(book::subscription_of(&o.book, d)));
        let a = b.go(self.net, self.at);

        for (p, current, consented, balance, allowance) in &payers {
            let current = known(succession::as_the_contracts_read(*p, a.raw(*current)));
            m.payers.insert(*p, Payer { current, consented: a.known(consented), balance: a.known(balance), allowance: a.known(allowance) });
        }
        for (t, balance, ledger, owed, keep) in &purses {
            let unbooked = match (a.known(ledger), a.known(owed)) {
                (Read::Is(have), Read::Is(owed)) => Read::Is(have.overflowing_sub(&owed)).known().map(|(d, under)| if *under { U256::ZERO } else { *d }).into(),
                _ => Read::Unread,
            };
            m.purses.insert(*t, Purse { balance: a.known(balance), unbooked, retention: then(&a.known(keep), |r| r.0) });
        }
        m.funders = match &holders {
            None => Read::Moot,
            Some(h) => match a.known(h) {
                Read::Is(all) => Read::Is(self.funders(&all, &record.token)),
                _ => Read::Unread,
            },
        };
        m.subscription = match &lock {
            None => Read::Moot,
            Some(_) if self.given.lock_elsewhere => Read::Is(None),
            Some(id) => match a.firm(id) {
                Read::Is(id) if id.is_zero() => Read::Is(None),
                Read::Is(id) => then(&self.lock(id), |l| Some(l.clone())),
                _ => Read::Unread,
            },
        };
    }

    fn funders(&self, all: &[Addr], coin: &Addr) -> Vec<Funder> {
        let mut b = Batch::default();
        let rows: Vec<_> = all.iter().map(|h| (*h, b.put(v::seats_of(&self.homes.at, *h)), b.put(v::binding_of(&self.homes.at, *h)))).collect();
        let a = b.go(self.net, self.at);
        let mut b = Batch::default();
        let rows: Vec<_> = rows
            .iter()
            .map(|(h, seats, bound)| {
                let bound = then(&a.known(bound), |(f, _, accepted)| (*f != [0; 20]).then_some((*f, *accepted)));
                let purse = bound.known().copied().flatten().map(|(f, _)| (b.put(token::balance(coin, f)), b.put(token::allowance(coin, f, self.homes.organs.wallet))));
                (*h, a.known(seats), bound, purse)
            })
            .collect();
        let a = b.go(self.net, self.at);
        rows.into_iter()
            .map(|(holder, seats, binding, purse)| {
                let (balance, allowance) = purse.map_or((Read::Moot, Read::Moot), |(b, l)| (a.known(&b), a.known(&l)));
                let (seats, binding) = seats.known().map_or((0, Read::Unread), |n| (Word(*n).count(), binding));
                Funder { holder, seats, binding, balance, allowance }
            })
            .collect()
    }

    fn lock(&self, id: U256) -> Read<Lock> {
        let [number, 0, 0, 0] = id.0 else { return Read::Unread };
        match crate::market::lock(self.net, &self.homes, number, self.at) {
            Read::Is(Some(k)) => Read::Is(k.lock),
            _ => Read::Unread,
        }
    }

    fn dry(&self, from: Addr, to: Addr, data: Vec<u8>, here: &Known) -> Read<Dry> {
        let deed = Deed { to, value: 0, data: data.clone(), strict: None, keys: Vec::new(), again: Again::Same, urgent: false, by: String::new() };
        match view::preview(self.net, &from, &deed, self.at) {
            Said::Yes(..) | Said::One(_) => Read::Is(Dry::Passed),
            Said::No(r, _) => refuse::told(&Asked { from, to, data }, &r.data, here, &refuse::Chain { net: self.net, at: self.at }).refusal().map(Dry::Refused).into(),
            Said::Unread(_) => Read::Unread,
        }
    }

    fn tried(&self, m: &mut Motion, here: &Known) {
        let o = self.homes.organs;
        let (Read::Is(r), Read::Is(now), Read::Is(issue)) = (m.record, m.now, m.issue.clone()) else { return };
        if matches!(r.state, Recorded::Executed | Recorded::Objected) || now > r.expiry {
            return;
        }
        let (pending, after) = (r.state == Recorded::Pending, now >= r.deadline);
        let id = U256::from_u64(m.id);
        let write = |a: &Action| encode(a, here).map(|c| (c.to, c.data)).ok();
        let upper = |act| write(&Action::Upper { company: self.homes.at, act });
        if pending && after {
            m.finalize = upper(UpperAct::Finalize { id }).map_or(Read::Unread, |(to, data)| self.dry(self.key, to, data, here));
        }
        let by_book = Note::by_the_book(&issue, &o.book);
        let bare = m.calls.known().and_then(|c| c.first()).and_then(|c| Note::as_the_book_reads(c, &o.book)).is_none_or(|n| n.signers.is_empty());
        if by_book && !bare {
            return;
        }
        let whole = m.seats.is(&r.affirmed) && m.standing.is(&None);
        if pending && !after && !whole {
            return;
        }
        let payer = issue.iter().find(|e: &&Minted| e.gated()).map(|e| e.payer);
        let asked = if by_book {
            write(&Action::UpperBook { company: self.homes.at, act: BookAct::Mint { proposal: id, sigs: Vec::new() } })
        } else {
            upper(UpperAct::Execute { id })
        };
        let from = payer.filter(|p| *p != o.book).unwrap_or(self.key);
        m.execute = asked.map_or(Read::Unread, |(to, data)| self.dry(from, to, data, here));
        if let (Read::Is(Dry::Refused(_)), Some(earlier)) = (&m.execute, self.earlier) {
            m.stuck = Read::Is(self.stuck(m, &r.token, earlier));
        }
    }

    fn stuck(&self, m: &Motion, coin: &Addr, earlier: At) -> Option<Stuck> {
        let Read::Is(Dry::Refused(r)) = &m.execute else { return None };
        let moved = |n: Option<&str>| n.is_none_or(|n| ["TransferFailed", "PullFailed"].contains(&n));
        if !moved(r.last()) {
            return None;
        }
        let o = self.homes.organs;
        let probe = |token: Addr, leg| Probe { net: self.net, doing: self.doing, homes: self.homes, token }.twice(leg, self.at, earlier);
        if let Some((i, _)) = r.inner() {
            return match m.actions.known()?.get(usize::try_from(*i).ok()?)? {
                Action::Wallet(WalletAct::Pay { token, to, .. }) => probe(*token, Leg::FromWallet { to: *to }),
                Action::Token { token, act: TokenAct::Transfer { to, .. } } => probe(*token, Leg::FromCompany { to: *to }),
                Action::UpperBook { company, act: BookAct::Bid { token, payer, .. } } if *payer == o.wallet => probe(*token, Leg::FromWallet { to: Homes::of(company, CURRENT).organs.book }),
                _ => None,
            };
        }
        let by_book = m.issue.known().is_some_and(|issue| Note::by_the_book(issue, &o.book));
        if let (true, "TransferFailed", Some(k)) = (by_book, r.outer(), m.subscription.known().and_then(Option::as_ref)) {
            if let Some(why) = probe(k.token, Leg::FromBook { to: o.wallet }) {
                return Some(why);
            }
        }
        if r.outer() == "TransferFailed" {
            return m.actions.known()?.iter().filter_map(|a| if let Action::Wallet(WalletAct::Pay { token, .. }) = a { Some(*token) } else { None }).find_map(|t| probe(t, Leg::FromLedger { to: o.wallet }));
        }
        let funders = m.funders.known().into_iter().flatten().filter_map(|f| f.binding.known().copied().flatten().map(|(w, _)| (w, Stuck::Funder(f.holder))));
        let payers = m.payers.keys().map(|p| (*p, Stuck::Payer(*p)));
        funders.chain(payers).find_map(|(from, whose)| probe(*coin, Leg::Drawn { from, to: o.wallet, whose }))
    }
}

pub fn read(l: &Look<'_>, id: u64) -> Reading {
    crate::mark::mark(crate::mark::FEATURE);
    let (net, at, c) = (l.net, l.at, &l.homes.at);
    let word = U256::from_u64(id);
    let gen_copies = l.homes.generation.copies.at;
    let mut b = Batch::default();
    let p = b.put(v::proposal_of(c, word));
    let (calls, issue, affirmers, posted) = (b.put(v::calls_of(c, word)), b.put(v::issue_of(c, word)), b.put(v::affirmers_of(c, word)), b.put(v::seats_at_posting(c, word)));
    let (seats, standing, successor, count) = (b.put(v::seat_count(c)), b.put(v::standing(c)), b.put(v::successor(c)), b.put(v::proposal_count(c)));
    let chains = b.bytes(&copies::chains_of(&gen_copies, *c));
    let current = b.bytes(&s::current(&chelek_literals::law::SUCCESSION_BOOK_BYTES, l.key));
    let (mine, bound) = (b.put(v::seats_of(c, l.key)), b.put(v::binding_of(c, l.key)));
    let former: Vec<_> = l.former.iter().map(|k| (*k, b.put(v::seats_of(c, *k)))).collect();
    let a = b.go(net, at);

    let proposal = a.known(&p);
    let raised = a.known(&standing).known().filter(|n| !n.is_zero()).map(|n| n.overflowing_sub(&U256::ONE).0);
    let slot = match l.homes.generation.slots.proposal(id) {
        Some(at_slot) => known(view::slot(net, c, at_slot, at)),
        None => Read::Unread,
    };
    let mut b = Batch::default();
    let manager = proposal.known().map(|p| b.put(v::manager_of(c, p.proposer)));
    let other = raised.map(|n| b.put(v::proposal_of(c, n)));
    let second = b.go(net, at);

    let epoch = match (&proposal, slot) {
        (Read::Is(p), Read::Is(w)) => epoch_in(&w, &p.proposer, p.record.state, p.record.structural).into(),
        _ => Read::Unread,
    };
    let held: Read<Option<Stand>> = match (a.known(&standing), raised, &other) {
        (Read::Is(_), None, _) => Read::Is(None),
        (Read::Is(_), Some(n), Some(o)) => match (n.0, second.known(o)) {
            ([id, 0, 0, 0], Read::Is(o)) => Read::Is(Some(Stand { id, expiry: o.record.expiry })),
            _ => Read::Unread,
        },
        _ => Read::Unread,
    };
    let appointment = match (&epoch, manager) {
        (Read::Is(0), _) => Read::Moot,
        (_, Some(m)) => then(&denies(second.of(&m), |(active, _, _)| !active), |(active, epoch, _)| Appointment { active: *active, epoch: *epoch }),
        _ => Read::Unread,
    };
    let alone = match a.raw(chains).map(|b| b.get(32..64).is_some_and(|n| n != [0; 32])) {
        Said::No(..) => Read::Is(false),
        others => then(&firm(others), |others| !others),
    };
    let twice = [by_two(&a.of(&p)), by_two(&a.of(&calls)), by_two(&a.of(&issue))].iter().all(|x| *x);
    let bound = a.known(&bound);
    let me = Me {
        key: l.key,
        current: then(&known(succession::as_the_contracts_read(l.key, a.raw(current))), |k| *k == l.key),
        seats: then(&a.known(&mine), |x| n(*x)),
        former: former.iter().map(|(k, x)| a.known(x).known().map(|x| (*k, n(*x)))).collect::<Option<Vec<_>>>().into(),
        through: l.given.through,
        upper_voice: l.given.upper_voice,
        payer_voice: l.given.payer_voice,
        funds_myself: then(&bound, |(funding, _, accepted)| *funding == l.key && *accepted),
        to_sign: l.given.to_sign,
    };
    let mut m = Motion {
        company: Place { chain: net.chain(), at: *c },
        organs: l.homes.organs,
        id,
        now: view::now(net, at).ok().map(u128::from).into(),
        record: then(&proposal, |p| p.record),
        calls: a.known(&calls),
        actions: Read::Unread,
        issue: a.known(&issue),
        affirmers: a.known(&affirmers),
        seats_at_posting: then(&a.known(&posted), |x| n(*x)),
        seats: then(&a.known(&seats), |x| n(*x)),
        standing: held,
        successor: then(&a.known(&successor), |x| (*x != [0; 20]).then_some(*x)),
        epoch,
        appointment,
        count: then(&a.known(&count), |x| n(*x)),
        eth: known(view::balance(net, c, at).map(|w| U256([w as u64, (w >> 64) as u64, 0, 0]))),
        payers: BTreeMap::new(),
        funders: Read::Moot,
        purses: BTreeMap::new(),
        subscription: Read::Moot,
        receipt: l.given.receipt,
        register: l.given.register,
        alone,
        other_chain_refused: l.given.other_chain_refused,
        finalize: Read::Moot,
        execute: Read::Moot,
        stuck: Read::Moot,
        kind: l.given.kind,
        outside: l.given.outside,
        me,
    };
    let targets: Vec<Addr> = m.calls.known().into_iter().flatten().map(|c: &Call| c.to).collect();
    let here = acquainted(net, l.ground, Some(l.homes), &targets, &l.given.tokens, at);
    if let (Ok(k), Read::Is(calls)) = (&here, &m.calls) {
        m.actions = Read::Is(calls.iter().map(|c| decode(c, k)).collect());
    }
    let here = here.unwrap_or(Known { own: Some(l.homes), ..Known::default() });
    l.money(&mut m);
    l.tried(&mut m, &here);
    let lacks = l.ground.missing().into_iter().filter(|c| matches!(c, Contract::Succession | Contract::Copies)).collect();
    Reading { motion: m, proposer: then(&proposal, |p| p.proposer), digest: then(&proposal, |p| p.digest), file_hash: then(&proposal, |p| p.file_hash), window: then(&proposal, |p| p.window), lacks, twice }
}

pub fn deadline_now(net: &Net, homes: &Homes, window: U256, at: At) -> Read<(u128, u128)> {
    then(&known(one(net, v::attention_deadline(&homes.at, window), at)), |(d, e)| (n(*d), n(*e)))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_epoch_is_taken_from_a_slot_that_agrees_with_what_the_company_says() {
        let who: Addr = [0x11; 20];
        let slot = |state: u8, structural: u8, epoch: u32, top: u8| {
            let mut w = [0u8; 32];
            (w[0], w[6], w[7]) = (top, structural, state);
            w[8..12].copy_from_slice(&epoch.to_be_bytes());
            w[12..].copy_from_slice(&who);
            w
        };
        assert_eq!(epoch_in(&slot(3, 1, 2, 0), &who, Recorded::Final, true), Some(2));
        assert_eq!(epoch_in(&slot(0, 0, 0, 0), &who, Recorded::Pending, false), Some(0));
        for (w, by, state, structural) in [(slot(3, 1, 2, 0), [0x12; 20], Recorded::Final, true), (slot(3, 1, 2, 0), who, Recorded::Pending, true), (slot(3, 1, 2, 0), who, Recorded::Final, false), (slot(3, 1, 2, 1), who, Recorded::Final, true), (slot(9, 1, 2, 0), who, Recorded::Final, true)] {
            assert_eq!(epoch_in(&w, &by, state, structural), None, "victim: a manager's dead proposal shown alive, read from a slot that is another's");
        }
    }
}
