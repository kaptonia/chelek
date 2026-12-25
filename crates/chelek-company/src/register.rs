use std::collections::{BTreeMap, BTreeSet};

use chelek_chain::view::{self, Said};
use chelek_chain::{At, Net};
use chelek_literals::law;
use chelek_rules::copies::{Company, Copies};
use chelek_rules::person::{Keys, Roll};
use chelek_rules::read::{Place, Read, Word};
use chelek_standard::ask::{denies, known, one, Addr, Batch};
use chelek_standard::act::Homes;
use chelek_standard::company::{facts, recognise, successors, End};
use chelek_standard::present::Presence;
use chelek_standard::succession;
use chelek_standard::views::{company as v, succession as s};

pub const MOST_PLACES: usize = 256;

#[derive(Clone, Copy)]
pub struct World<'a> {
    pub net: &'a Net,
    pub ground: &'a Presence,
    pub at: At,
}

fn on<'a>(worlds: &'a [World<'a>], chain: u64) -> Option<&'a World<'a>> {
    worlds.iter().find(|w| w.net.chain() == chain)
}

pub fn holders(w: &World<'_>, company: &Addr) -> Read<Vec<(Addr, u64)>> {
    let Read::Is(all) = known(one(w.net, v::holders(company), w.at)) else { return Read::Unread };
    let mut b = Batch::default();
    let rows: Vec<_> = all.iter().map(|h| (*h, b.put(v::seats_of(company, *h)))).collect();
    let a = b.go(w.net, w.at);
    let seats = |x: chelek_literals::u256::U256| u64::try_from(Word(x).count()).ok();
    rows.iter().map(|(h, n)| Some((*h, a.known(n).known().copied().and_then(seats)?))).collect::<Option<Vec<_>>>().into()
}

pub fn generations(w: &World<'_>, who: &Addr) -> Read<Vec<Homes>> {
    crate::mark::mark(crate::mark::FEATURE);
    let Read::Is(first) = denies(succession::root(w.net, who, w.at), |r| r == who) else { return Read::Unread };
    let Some(from) = recognise(w.net, w.ground, &first, None, w.at).homes() else { return Read::Unread };
    let (line, end) = successors(w.net, w.ground, &from, w.at);
    let whole = line.iter().any(|h| h.at == *who) && !matches!(end, End::Unread(_));
    whole.then_some(line).into()
}

fn no_company(w: &World<'_>, all: &[Addr]) -> BTreeSet<Addr> {
    let said = view::codes(w.net, all, w.at);
    all.iter().zip(said).filter(|(_, c)| matches!(c, Said::No(..))).map(|(a, _)| *a).collect()
}

pub fn copies(worlds: &[World<'_>], anchor: Place, also: &[Place]) -> Copies {
    crate::mark::mark(crate::mark::FEATURE);
    let mut out = Copies { chains: worlds.iter().map(|w| w.net.chain()).collect(), read: BTreeMap::new() };
    for w in worlds {
        let here: Vec<Addr> = also.iter().filter(|p| p.chain == w.net.chain()).map(|p| p.at).collect();
        for plain in no_company(w, &here) {
            out.read.insert(Place { chain: w.net.chain(), at: plain }, Company { standard: Read::Is(false), ..Company::default() });
        }
    }
    let mut next: Vec<Place> = also.iter().rev().copied().chain([anchor]).collect();
    while let Some(p) = next.pop() {
        if out.read.contains_key(&p) || out.read.values().filter(|c| c.standard != Read::Is(false)).count() >= MOST_PLACES {
            continue;
        }
        let Some(w) = on(worlds, p.chain) else { continue };
        let f = facts(w.net, w.ground, &p.at, w.at);
        let beside = [f.successor.known(), f.predecessor.known()].into_iter().flatten().flatten();
        next.extend(beside.map(|a| Place { at: *a, ..p }));
        next.extend(f.records.known().into_iter().flatten().map(|(chain, at)| Place { chain: *chain, at: *at }));
        out.read.insert(p, f);
    }
    out
}

pub fn keys(worlds: &[World<'_>], who: &[Addr]) -> Keys {
    crate::mark::mark(crate::mark::FEATURE);
    let book = law::SUCCESSION_BOOK_BYTES;
    let mut out = Keys { chains: worlds.iter().map(|w| w.net.chain()).collect(), current: BTreeMap::new() };
    let mut seen: BTreeSet<Addr> = who.iter().copied().collect();
    let mut next: Vec<Addr> = seen.iter().copied().collect();
    while !next.is_empty() {
        let mut found = Vec::new();
        for w in worlds {
            let mut b = Batch::default();
            let rows: Vec<_> = next.iter().map(|k| (*k, b.bytes(&s::current(&book, *k)))).collect();
            let a = b.go(w.net, w.at);
            for (k, i) in &rows {
                if let Read::Is(now) = denies(succession::as_the_contracts_read(*k, a.raw(*i)), |now| now == k) {
                    out.current.insert(Place { chain: w.net.chain(), at: *k }, now);
                    found.push(now);
                }
            }
        }
        next = found.into_iter().filter(|k| seen.insert(*k)).collect();
    }
    out
}

pub struct Merging {
    pub rolls: Vec<Roll>,
    pub keys: Keys,
    pub companies: Copies,
}

pub fn merging(worlds: &[World<'_>], anchor: Place, places: &[Place]) -> Merging {
    let rolls: Vec<Roll> = places.iter().map(|p| Roll { chain: p.chain, holders: on(worlds, p.chain).map_or(Read::Unread, |w| holders(w, &p.at)) }).collect();
    let mut all = Vec::new();
    let mut also = Vec::new();
    for r in &rolls {
        for (h, _) in r.holders.known().into_iter().flatten() {
            all.push(*h);
            also.push(Place { chain: r.chain, at: *h });
        }
    }
    Merging { keys: keys(worlds, &all), companies: copies(worlds, anchor, &also), rolls }
}
