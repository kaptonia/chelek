use std::collections::{BTreeMap, BTreeSet};

use crate::copies::{firm, Copies, Gap};
use crate::read::{At, Place, Read};

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Keys {
    pub chains: BTreeSet<u64>,
    pub current: BTreeMap<Place, At>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Last {
    pub at: At,
    pub split: bool,
}

impl Keys {
    fn current(&self, chain: u64, at: At) -> Result<At, Gap> {
        self.current.get(&Place { chain, at }).copied().ok_or(Gap::NotRead(chain))
    }

    fn onward(&self, at: At) -> Result<BTreeSet<At>, Gap> {
        self.chains.iter().map(|c| self.current(*c, at)).filter(|r| *r != Ok(at)).collect()
    }

    fn reach(&self, from: At) -> Result<BTreeSet<At>, Gap> {
        let (mut seen, mut next) = (BTreeSet::from([from]), vec![from]);
        while let Some(a) = next.pop() {
            next.extend(self.onward(a)?.into_iter().filter(|b| seen.insert(*b)));
        }
        Ok(seen)
    }
}

pub fn last(keys: &Keys, who: Place) -> Result<Last, Gap> {
    let mut at = keys.current(who.chain, who.at)?;
    let mut seen = BTreeSet::from([at]);
    loop {
        let onward = keys.onward(at)?;
        if onward.is_empty() {
            return Ok(Last { at, split: false });
        }
        let reach: Vec<(At, BTreeSet<At>)> = onward.iter().map(|a| keys.reach(*a).map(|r| (*a, r))).collect::<Result<_, _>>()?;
        let Some((farthest, _)) = reach.iter().find(|(a, _)| reach.iter().all(|(_, r)| r.contains(a))) else {
            return Ok(Last { at, split: true });
        };
        at = *farthest;
        if !seen.insert(at) {
            let ring = keys.reach(at)?.into_iter().map(|a| keys.reach(a).map(|r| (a, r.contains(&at)))).collect::<Result<Vec<_>, _>>()?;
            return Ok(Last { at: ring.into_iter().find(|(_, back)| *back).map_or(at, |(a, _)| a), split: false });
        }
    }
}

pub fn same_person(keys: &Keys, one: Place, other: Place) -> Read<bool> {
    match (last(keys, one), last(keys, other)) {
        (Ok(a), Ok(b)) => Read::Is(a.at == b.at),
        _ => Read::Unread,
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Who {
    Company(Place),
    Person(At),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Roll {
    pub chain: u64,
    pub holders: Read<Vec<(At, u64)>>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Due {
    pub chain: u64,
    pub from: Option<At>,
    pub to: At,
    pub seats: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Difference {
    pub who: Who,
    pub seats: Vec<(u64, u128)>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Rolls {
    Same,
    Differ(Vec<Difference>),
    Unread(Gap),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Merged {
    pub rolls: Rolls,
    pub split: Vec<Place>,
}

fn merged(rolls: &[Roll], keys: &Keys, companies: &Copies, due: &[Due], split: &mut BTreeSet<Place>) -> Result<Vec<Difference>, Gap> {
    let mut name = |chain: u64, at: At| -> Result<Who, Gap> {
        let p = Place { chain, at };
        match companies.read.get(&p).map(|c| &c.standard) {
            Some(Read::Is(true)) => return firm(companies, p).map(Who::Company),
            Some(Read::Is(false)) => {}
            _ => return Err(Gap::NotRead(chain)),
        }
        let l = last(keys, p)?;
        if l.split {
            split.insert(p);
        }
        Ok(Who::Person(l.at))
    };
    let mut seats: BTreeMap<Who, BTreeMap<u64, u128>> = BTreeMap::new();
    for roll in rolls {
        for (at, n) in roll.holders.known().ok_or(Gap::NotRead(roll.chain))? {
            *seats.entry(name(roll.chain, *at)?).or_default().entry(roll.chain).or_default() += u128::from(*n);
        }
    }
    for d in due.iter() {
        if let Some(from) = d.from {
            let left = seats.entry(name(d.chain, from)?).or_default().entry(d.chain).or_default();
            *left = left.checked_sub(u128::from(d.seats)).ok_or(Gap::NotRead(d.chain))?;
        }
        *seats.entry(name(d.chain, d.to)?).or_default().entry(d.chain).or_default() += u128::from(d.seats);
    }
    let on = |by: &BTreeMap<u64, u128>| -> Vec<(u64, u128)> { rolls.iter().map(|r| (r.chain, by.get(&r.chain).copied().unwrap_or(0))).collect() };
    Ok(seats.into_iter().map(|(who, by)| Difference { who, seats: on(&by) }).filter(|d| d.seats.iter().any(|(_, n)| *n != d.seats[0].1)).collect())
}

pub fn rolls(of: &[Roll], keys: &Keys, companies: &Copies, due: &[Due]) -> Merged {
    let mut split = BTreeSet::new();
    let rolls = match merged(of, keys, companies, due, &mut split) {
        Err(g) => Rolls::Unread(g),
        Ok(list) if list.is_empty() => Rolls::Same,
        Ok(list) => Rolls::Differ(list),
    };
    Merged { rolls, split: split.into_iter().collect() }
}
