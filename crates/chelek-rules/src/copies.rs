use std::collections::{BTreeMap, BTreeSet};

use crate::read::{At, Place, Read};

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Company {
    pub standard: Read<bool>,
    pub successor: Read<Option<At>>,
    pub current: Read<At>,
    pub records: Read<BTreeMap<u64, At>>,
    pub predecessor: Read<Option<At>>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Copies {
    pub chains: BTreeSet<u64>,
    pub read: BTreeMap<Place, Company>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Verdict {
    Unread,
    NotACompany,
    Closed,
    Apart,
    Residual,
    Single,
    Aligned,
}

impl Verdict {
    pub const ALL: [Verdict; 7] = [Verdict::Unread, Verdict::NotACompany, Verdict::Closed, Verdict::Apart, Verdict::Residual, Verdict::Single, Verdict::Aligned];

    pub const fn word(self) -> &'static str {
        match self {
            Verdict::Unread => "unread",
            Verdict::NotACompany => "not-a-company",
            Verdict::Closed => "closed",
            Verdict::Apart => "apart",
            Verdict::Residual => "residual",
            Verdict::Single => "single",
            Verdict::Aligned => "aligned",
        }
    }

    pub const fn settles(self) -> bool {
        matches!(self, Verdict::Single | Verdict::Aligned)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Cause {
    OneSided { by: Place, of: Place },
    OldAddress { by: Place, old: Place, now: Place },
    NotACompany { by: Place, of: Place },
    PairMissing { one: Place, other: Place },
    TwoOnOneChain { one: Place, other: Place },
    Closed { at: Place },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Gap {
    NotSet(u64),
    NotRead(u64),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Register {
    pub verdict: Verdict,
    pub copies: Vec<Place>,
    pub writable: Vec<Place>,
    pub causes: Vec<Cause>,
    pub gaps: Vec<Gap>,
    pub heir: Read<Place>,
}

impl Register {
    fn alone(verdict: Verdict, gaps: Vec<Gap>, heir: Read<Place>) -> Register {
        Register { verdict, copies: Vec::new(), writable: Vec::new(), causes: Vec::new(), gaps, heir }
    }
}

#[derive(Default)]
struct Line {
    tips: BTreeMap<Place, Vec<(Place, Place)>>,
    strangers: Vec<Place>,
    gaps: Vec<(Option<u64>, Gap)>,
}

impl Line {
    fn unsure(&self, chain: u64) -> impl Iterator<Item = Gap> + '_ {
        self.gaps.iter().filter(move |(on, _)| on.is_none_or(|c| c == chain)).map(|(_, g)| *g)
    }
}

impl Copies {
    fn gap(&self, chain: u64) -> Gap {
        if self.chains.contains(&chain) { Gap::NotRead(chain) } else { Gap::NotSet(chain) }
    }

    fn part<T>(&self, p: Place, of: impl Fn(&Company) -> &Read<T>) -> Result<&T, Gap> {
        self.read.get(&p).and_then(|c| of(c).known()).ok_or_else(|| self.gap(p.chain))
    }

    fn step(&self, p: Place) -> Result<Option<Place>, Gap> {
        let Some(to) = *self.part(p, |c| &c.successor)? else { return Ok(None) };
        let next = Place { at: to, ..p };
        let one_record = self.part(p, |c| &c.current)? == self.part(next, |c| &c.current)?;
        Ok(one_record.then_some(next))
    }

    pub fn tip(&self, from: Place) -> Result<Place, Gap> {
        let (mut p, mut seen) = (from, BTreeSet::from([from]));
        while let Some(next) = self.step(p)? {
            if !seen.insert(next) {
                break;
            }
            p = next;
        }
        Ok(p)
    }

    fn line(&self, tip: Place) -> Result<Vec<Place>, Gap> {
        let mut line = vec![tip];
        while let Some(before) = *self.part(line[line.len() - 1], |c| &c.predecessor)? {
            let (before, after) = (Place { at: before, ..tip }, line[line.len() - 1]);
            if line.contains(&before) || self.step(before)? != Some(after) {
                break;
            }
            line.push(before);
        }
        Ok(line)
    }

    fn resolve(&self, named: Place) -> Result<Option<Place>, Gap> {
        if !*self.part(named, |c| &c.standard)? {
            return Ok(None);
        }
        let tip = self.tip(named)?;
        Ok(self.part(tip, |c| &c.standard)?.then_some(tip))
    }

    fn claims(&self, tip: Place) -> Line {
        let mut out = Line::default();
        let line = self.line(tip).unwrap_or_else(|g| {
            out.gaps.push((None, g));
            vec![tip]
        });
        for by in line {
            let records = match self.part(by, |c| &c.records) {
                Ok(r) => r,
                Err(g) => {
                    out.gaps.push((None, g));
                    continue;
                }
            };
            for (chain, at) in records {
                let named = Place { chain: *chain, at: *at };
                match self.resolve(named) {
                    Ok(Some(t)) => out.tips.entry(t).or_default().push((by, named)),
                    Ok(None) if by == tip => out.strangers.push(named),
                    Ok(None) => {}
                    Err(g) => out.gaps.push((Some(*chain), g)),
                }
            }
        }
        out
    }

    fn matched(&self, x: Place, y: Place) -> bool {
        let good = |p: Place| self.read.get(&p).is_some_and(|c| c.standard.is(&true) && c.successor.is(&None));
        let names = |p: Place, q: Place| self.read.get(&p).and_then(|c| c.records.known()).is_some_and(|r| r.get(&q.chain) == Some(&q.at));
        x.chain != y.chain && good(x) && good(y) && names(x, y) && names(y, x)
    }
}

pub fn register(of: &Copies, anchor: Place) -> Register {
    let own = |g| Register::alone(Verdict::Unread, vec![g], Read::Unread);
    match of.part(anchor, |c| &c.standard) {
        Err(g) => return own(g),
        Ok(false) => return Register::alone(Verdict::NotACompany, Vec::new(), Read::Moot),
        Ok(true) => {}
    }
    match of.part(anchor, |c| &c.successor) {
        Err(g) => return own(g),
        Ok(Some(_)) => {
            return match of.tip(anchor) {
                Ok(p) => Register::alone(Verdict::Closed, Vec::new(), if p == anchor { Read::Moot } else { Read::Is(p) }),
                Err(g) => Register::alone(Verdict::Closed, vec![g], Read::Unread),
            };
        }
        Ok(_) => {}
    }

    let (mut gaps, mut causes) = (BTreeSet::new(), BTreeSet::new());
    let mut lines: BTreeMap<Place, Line> = BTreeMap::from([(anchor, of.claims(anchor))]);
    let (mut members, mut next) = (BTreeSet::new(), vec![anchor]);
    while let Some(here) = next.pop() {
        if !members.insert(here) {
            continue;
        }
        if of.read.get(&here).is_some_and(|c| matches!(c.successor, Read::Is(Some(_)))) {
            causes.insert(Cause::Closed { at: here });
        }
        let line = &lines[&here];
        gaps.extend(line.gaps.iter().map(|(_, g)| *g));
        causes.extend(line.strangers.iter().map(|named| Cause::NotACompany { by: here, of: *named }));
        let named: Vec<(Place, Vec<Place>)> = line.tips.iter().map(|(t, by)| (*t, by.iter().filter(|(who, _)| *who == here).map(|(_, n)| *n).collect())).collect();
        for (tip, own) in named {
            let back = lines.entry(tip).or_insert_with(|| of.claims(tip));
            let mutual = back.tips.contains_key(&here);
            if !mutual && back.unsure(here.chain).next().is_some() {
                gaps.extend(back.unsure(here.chain));
                continue;
            }
            for named in own {
                if !mutual {
                    causes.insert(Cause::OneSided { by: here, of: named });
                } else if named != tip {
                    causes.insert(Cause::OldAddress { by: here, old: named, now: tip });
                }
            }
            if mutual {
                next.push(tip);
            }
        }
    }

    let copies: Vec<Place> = members.into_iter().collect();
    let good = |x: Place, y: Place| of.matched(x, y);
    for (i, one) in copies.iter().enumerate() {
        for other in &copies[i + 1..] {
            if one.chain == other.chain {
                causes.insert(Cause::TwoOnOneChain { one: *one, other: *other });
            } else if !good(*one, *other) {
                causes.insert(Cause::PairMissing { one: *one, other: *other });
            }
        }
    }
    let writable = copies.iter().copied().filter(|x| copies.iter().all(|y| x == y || good(*x, *y))).collect();
    let records = of.read.get(&anchor).and_then(|c| c.records.known()).is_some_and(|r| !r.is_empty());
    let verdict = match copies.as_slice() {
        _ if !gaps.is_empty() => Verdict::Unread,
        [_] if records => Verdict::Residual,
        [_] => Verdict::Single,
        _ if !causes.is_empty() => Verdict::Apart,
        _ => Verdict::Aligned,
    };
    Register { verdict, copies, writable, causes: causes.into_iter().collect(), gaps: gaps.into_iter().collect(), heir: Read::Moot }
}

pub fn firm(of: &Copies, company: Place) -> Result<Place, Gap> {
    let tip = of.tip(company)?;
    let r = register(of, tip);
    match r.verdict {
        Verdict::Unread => Err(r.gaps.first().copied().unwrap_or(Gap::NotRead(tip.chain))),
        _ if r.writable.contains(&tip) => Ok(r.writable[0]),
        _ => Ok(tip),
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Amend {
    Record { chain: u64, at: At },
    Replace { chain: u64, from: At, to: At },
    Strike { chain: u64, at: At },
}

pub fn amends(records: &BTreeMap<u64, At>, others: &[Place]) -> Vec<Amend> {
    let mut out = Vec::new();
    for p in others {
        match records.get(&p.chain) {
            None => out.push(Amend::Record { chain: p.chain, at: p.at }),
            Some(at) if *at != p.at => out.push(Amend::Replace { chain: p.chain, from: *at, to: p.at }),
            Some(_) => {}
        }
    }
    out.extend(records.iter().filter(|(chain, _)| !others.iter().any(|p| p.chain == **chain)).map(|(chain, at)| Amend::Strike { chain: *chain, at: *at }));
    out
}
