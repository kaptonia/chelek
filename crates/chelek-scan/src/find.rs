use std::collections::{BTreeMap, BTreeSet};

use chelek_chain::act::Doing;
use chelek_chain::fault::Fault as Unread;
use chelek_chain::finality;
use chelek_chain::logs::{self, indexed, Discovery, Log, Topics};
use chelek_chain::view::{self, Said};
use chelek_chain::{At, Net};
use chelek_literals::json::In;
use chelek_literals::standard::{generation_of, GENERATIONS};
use chelek_literals::u256::U256;
use chelek_seal::pen::Pen;
use chelek_standard::act::Homes;
use chelek_standard::ask::{Addr, Batch};
use chelek_standard::company::{recognise, Seen};
use chelek_standard::present::Presence;
use chelek_standard::sol::{book, company as events, Ev};
use chelek_standard::views::{company as v, wallet};

use crate::history::{self, When};
use crate::reading::{fixed, number, small, text};
use crate::{codes, strangers};

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Asking {
    Founded,
    First,
    Second,
    Third,
}

impl Asking {
    pub const ALL: [Asking; 4] = [Asking::Founded, Asking::First, Asking::Second, Asking::Third];

    pub const fn word(self) -> &'static str {
        match self {
            Asking::Founded => "founded",
            Asking::First => "first",
            Asking::Second => "second",
            Asking::Third => "third",
        }
    }

    fn of(word: &str) -> Option<Asking> {
        Asking::ALL.into_iter().find(|a| a.word() == word)
    }

    fn named(self) -> Option<(usize, &'static [Ev])> {
        const FIRST: [Ev; 5] = [events::EV_TRANSFERRED, events::EV_MINTED, events::EV_BOUND, events::EV_FUNDING_ACCEPTED, events::EV_APPOINTED];
        const SECOND: [Ev; 3] = [events::EV_TRANSFERRED, events::EV_FUNDING_ACCEPTED, book::EV_BID_PLACED];
        const THIRD: [Ev; 2] = [book::EV_SUBSCRIBED, book::EV_FROZEN];
        match self {
            Asking::Founded => None,
            Asking::First => Some((1, &FIRST)),
            Asking::Second => Some((2, &SECOND)),
            Asking::Third => Some((3, &THIRD)),
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Progress {
    pub founded: Option<u64>,
    pub companies: BTreeMap<Addr, BTreeSet<Addr>>,
    pub through: BTreeMap<(Asking, Addr), u64>,
    pub named: BTreeMap<Addr, BTreeSet<Asking>>,
    pub checked: BTreeMap<Asking, When>,
}

impl Progress {
    pub fn written(&self) -> In {
        let row = |cells: Vec<(&str, In)>| In::Obj(cells.into_iter().map(|(k, v)| (k.to_string(), v)).collect());
        let all = |l: &BTreeSet<Addr>| In::Arr(l.iter().map(|a| text(a)).collect());
        row(vec![
            ("founded", self.founded.map_or(In::Null, number)),
            ("companies", In::Arr(self.companies.iter().map(|(c, asked)| row(vec![("at", text(c)), ("asked", all(asked))])).collect())),
            ("through", In::Arr(self.through.iter().map(|((q, who), b)| row(vec![("ask", In::Str(q.word().into())), ("who", text(who)), ("block", number(*b))])).collect())),
            ("named", In::Arr(self.named.iter().map(|(c, by)| row(vec![("at", text(c)), ("by", In::Arr(by.iter().map(|q| In::Str(q.word().into())).collect()))])).collect())),
            ("checked", In::Arr(self.checked.iter().map(|(q, w)| row(vec![("ask", In::Str(q.word().into())), ("block", number(w.block)), ("time", number(w.time))])).collect())),
        ])
    }

    pub fn read(v: &In) -> Option<Progress> {
        let rows = |k: &str| v.get(k).and_then(In::as_arr);
        let ask = |v: &In| Asking::of(v.as_str()?);
        Some(Progress {
            founded: match v.get("founded")? {
                In::Null => None,
                n => Some(small(n)?),
            },
            companies: rows("companies")?.iter().map(|r| Some((fixed(r.get("at")?)?, r.get("asked")?.as_arr()?.iter().map(fixed).collect::<Option<_>>()?))).collect::<Option<_>>()?,
            through: rows("through")?.iter().map(|r| Some(((ask(r.get("ask")?)?, fixed(r.get("who")?)?), small(r.get("block")?)?))).collect::<Option<_>>()?,
            named: rows("named")?.iter().map(|r| Some((fixed(r.get("at")?)?, r.get("by")?.as_arr()?.iter().map(ask).collect::<Option<_>>()?))).collect::<Option<_>>()?,
            checked: rows("checked")?.iter().map(|r| Some((ask(r.get("ask")?)?, When { block: small(r.get("block")?)?, time: small(r.get("time")?)? }))).collect::<Option<_>>()?,
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum As {
    Holder,
    Manager,
    Former,
}

impl As {
    pub const fn word(self) -> &'static str {
        match self {
            As::Holder => "holder",
            As::Manager => "manager",
            As::Former => "former",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Listed {
    pub at: Addr,
    pub standing: As,
    pub by: BTreeSet<Asking>,
    pub discovered: bool,
    pub seats: Vec<(Addr, U256)>,
    pub managers: Vec<Addr>,
    pub due: Vec<(Addr, Addr, U256)>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Answer {
    pub asked: Asking,
    pub checked: Option<When>,
    pub why: Option<Unread>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Report {
    pub listed: Vec<Listed>,
    pub answers: Vec<Answer>,
    pub unread: Vec<(Addr, Unread)>,
}

pub struct Search<'a> {
    pub net: &'a Net,
    pub doing: &'a Doing,
    pub ground: &'a Presence,
    pub at: At,
    pub keys: &'a [Addr],
    pub companies: &'a [Addr],
    pub added: &'a [Addr],
    pub coins: &'a [Addr],
    pub pen: Option<&'a Pen>,
}

enum Whose {
    Company(Homes),
    Nobody,
    Unread(Unread),
}

impl Search<'_> {
    fn subjects(&self) -> BTreeSet<Addr> {
        let uppers = self.companies.iter();
        self.keys.iter().chain(uppers).copied().collect()
    }

    fn asks(&self, q: Asking, on: &Progress) -> Result<Vec<(Vec<Addr>, Discovery)>, Unread> {
        let start = self.net.standard_from()?;
        let Some((place, kinds)) = q.named() else {
            let from = on.founded.map_or(start, |b| b + 1);
            return Ok(vec![(Vec::new(), Discovery { topics: Topics::of(&[events::EV_FOUNDED.topic0()])?, from })]);
        };
        let mut groups: BTreeMap<u64, Vec<Addr>> = BTreeMap::new();
        for who in self.subjects() {
            let reached = on.through.get(&(q, who)).copied();
            groups.entry(reached.map_or(start, |b| b + 1)).or_default().push(who);
        }
        let topics: Vec<[u8; 32]> = kinds.iter().map(Ev::topic0).collect();
        groups
            .into_iter()
            .map(|(from, all)| {
                let named: Vec<[u8; 32]> = all.iter().map(indexed).collect();
                Ok((all, Discovery { topics: Topics::of(&topics)?.at(place, &named)?, from }))
            })
            .collect()
    }

    fn whose(&self, who: &Addr, known_ones: &codes::Record) -> Whose {
        let (net, at) = (self.net, self.at);
        if let Some(homes) = self.ground.met.owner(who) {
            return Whose::Company(homes);
        }
        let said = match view::call(net, who, wallet::company(who).data(), at) {
            Said::Yes(b, _) => wallet::company(who).answered(&b).ok(),
            Said::No(..) => None,
            Said::One(_) => return Whose::Unread(Unread::Unread("single 只有一处答:发出者的公司".into())),
            Said::Unread(f) => return Whose::Unread(f),
        };
        let seen = |a: &Addr| known_ones.contains(&(net.chain(), chelek::hexfmt::encode(a)));
        let c = said.unwrap_or(*who);
        if seen(&c) && seen(who) {
            if let Some(homes) = GENERATIONS.into_iter().map(|g| Homes::of(&c, g)).find(|h| [h.at, h.organs.wallet, h.organs.ledger, h.organs.book].contains(who)) {
                return Whose::Company(homes);
            }
        }
        match recognise(net, self.ground, &c, None, at) {
            Seen::Company { homes, .. } if [homes.at, homes.organs.wallet, homes.organs.ledger, homes.organs.book].contains(who) => Whose::Company(homes),
            Seen::Unread(f) => Whose::Unread(f),
            Seen::Lacks(_) => Whose::Unread(Unread::Unread("ground 这条链缺标准合约".into())),
            _ => Whose::Nobody,
        }
    }

    fn one_question(&self, q: Asking, settled: Option<u64>, on: &mut Progress, unread: &mut Vec<(Addr, Unread)>, emitters: &mut BTreeMap<Addr, Option<Addr>>) -> Result<(), Unread> {
        let index = self.net.has_index().ok_or_else(|| Unread::LogIndex(format!("index 链 {} 没有配置日志索引节点", self.net.chain())))?;
        let mut held = Ok(());
        for (who, ask) in self.asks(q, on)? {
            let logs = match logs::found(&index, std::slice::from_ref(&ask), self.at) {
                Ok(l) => l.into_iter().flatten().collect::<Vec<Log>>(),
                Err(f) => {
                    held = Err(f);
                    continue;
                }
            };
            let whole = if q == Asking::Founded { self.founded(&logs, on, unread) } else { self.emitted(q, &logs, on, unread, emitters) };
            let Some(settled) = settled.filter(|_| whole) else { continue };
            if q == Asking::Founded {
                on.founded = Some(on.founded.unwrap_or(0).max(settled));
            }
            for a in who {
                let was = on.through.entry((q, a)).or_insert(0);
                *was = (*was).max(settled);
            }
        }
        held
    }

    fn founded(&self, logs: &[Log], on: &mut Progress, unread: &mut Vec<(Addr, Unread)>) -> bool {
        let (chain, by) = (self.net.chain(), strangers::generations());
        let not_ones = strangers::known();
        let fresh: BTreeSet<Addr> = logs.iter().map(|l| l.address).filter(|a| !on.companies.contains_key(a) && !strangers::holds(&not_ones, chain, a, &by)).collect();
        let mut b = Batch::default();
        let asked: Vec<_> = fresh.into_iter().map(|a| (a, b.bytes(&v::founding_salt(&a)))).collect();
        let a = b.go(self.net, self.at);
        let (mut nobody, mut whole) = (Vec::new(), true);
        for (who, slot) in &asked {
            let salt = match a.raw(*slot) {
                Said::Yes(s, _) => <[u8; 32]>::try_from(s).ok(),
                Said::No(..) => None,
                Said::One(_) => {
                    unread.push((*who, Unread::Unread("single 只有一处答:创立盐".into())));
                    whole = false;
                    continue;
                }
                Said::Unread(f) => {
                    unread.push((*who, f));
                    whole = false;
                    continue;
                }
            };
            if salt.is_some_and(|s| generation_of(who, &s).is_some()) {
                on.companies.entry(*who).or_default();
            } else {
                nobody.push(*who);
            }
        }
        if let Some(pen) = self.pen {
            strangers::keep(pen, chain, &nobody, &by);
        }
        whole
    }

    fn emitted(&self, q: Asking, logs: &[Log], on: &mut Progress, unread: &mut Vec<(Addr, Unread)>, emitters: &mut BTreeMap<Addr, Option<Addr>>) -> bool {
        let (chain, by) = (self.net.chain(), strangers::generations());
        let (known_ones, not_ones) = (codes::known(), strangers::known());
        let (mut fresh, mut nobody, mut whole) = (Vec::new(), Vec::new(), true);
        let from: BTreeSet<Addr> = logs.iter().map(|l| l.address).collect();
        for e in from {
            let whose = match emitters.get(&e) {
                Some(w) => *w,
                None if strangers::holds(&not_ones, chain, &e, &by) => None,
                None => match self.whose(&e, &known_ones) {
                    Whose::Company(h) => {
                        fresh.extend([h.at, h.organs.wallet, h.organs.ledger, h.organs.book].map(|a| chelek::hexfmt::encode(&a)));
                        Some(h.at)
                    }
                    Whose::Nobody => {
                        nobody.push(e);
                        None
                    }
                    Whose::Unread(f) => {
                        unread.push((e, f));
                        whole = false;
                        continue;
                    }
                },
            };
            emitters.insert(e, whose);
            if let Some(c) = whose {
                on.named.entry(c).or_default().insert(q);
            }
        }
        if let Some(pen) = self.pen {
            codes::keep(pen, chain, &fresh);
            strangers::keep(pen, chain, &nobody, &by);
        }
        whole
    }

    fn whose_seats(&self, on: &mut Progress, unread: &mut Vec<(Addr, Unread)>) {
        let all = self.subjects();
        let mut b = Batch::default();
        let mut asked = Vec::new();
        for (c, was) in &on.companies {
            for who in all.difference(was) {
                asked.push((*c, *who, b.put(v::seats_of(c, *who))));
            }
        }
        if asked.is_empty() {
            return;
        }
        let a = b.go(self.net, self.at);
        for (c, who, slot) in &asked {
            let n = match a.of(slot) {
                Said::Yes(n, _) => {
                    on.companies.entry(*c).or_default().insert(*who);
                    n
                }
                Said::One(n) if !n.is_zero() => n,
                Said::One(_) => {
                    unread.push((*c, Unread::Unread("single 只有一处答:席数".into())));
                    continue;
                }
                Said::No(r, _) => {
                    unread.push((*c, Unread::Execution(format!("reverted {}", r.said))));
                    continue;
                }
                Said::Unread(f) => {
                    unread.push((*c, f));
                    continue;
                }
            };
            if !n.is_zero() {
                on.named.entry(*c).or_default().insert(Asking::Founded);
            }
        }
    }

    fn listed(&self, on: &Progress, unread: &mut Vec<(Addr, Unread)>) -> Vec<Listed> {
        let all: Vec<Addr> = self.subjects().into_iter().collect();
        let mut b = Batch::default();
        let rows: Vec<_> = on.named.keys().map(|c| (*c, all.iter().map(|w| (*w, b.put(v::seats_of(c, *w)), b.put(v::manager_of(c, *w)))).collect::<Vec<_>>())).collect();
        let a = b.go(self.net, self.at);
        let (mut out, mut gone) = (Vec::new(), Vec::new());
        for (c, each) in &rows {
            let (mut seats, mut managers, mut whole) = (Vec::new(), Vec::new(), true);
            for (w, n, m) in each {
                match (a.firm(n).known(), a.of(m).yes()) {
                    (Some(n), Some((active, _, _))) => {
                        if !n.is_zero() {
                            seats.push((*w, *n));
                        }
                        if *active {
                            managers.push(*w);
                        }
                    }
                    _ => whole = false,
                }
            }
            if !whole {
                if !unread.iter().any(|(at, _)| at == c) {
                    unread.push((*c, Unread::Unread("view 这家公司的席数没有读全".into())));
                }
                if seats.is_empty() {
                    continue;
                }
            }
            let standing = if !seats.is_empty() { As::Holder } else if !managers.is_empty() { As::Manager } else { As::Former };
            let row = self.row(*c, standing, on, seats, managers);
            if standing == As::Former { gone.push(row) } else { out.push(row) }
        }
        out.extend(self.former(gone, &all, unread));
        out.sort_by_key(|l| (l.standing, l.at));
        out
    }

    fn row(&self, at: Addr, standing: As, on: &Progress, seats: Vec<(Addr, U256)>, managers: Vec<Addr>) -> Listed {
        let by = on.named.get(&at).cloned().unwrap_or_default();
        let alone = by.iter().eq([&Asking::Founded]);
        Listed { at, standing, discovered: alone && !self.added.contains(&at), by, seats, managers, due: Vec::new() }
    }

    fn former(&self, gone: Vec<Listed>, all: &[Addr], unread: &mut Vec<(Addr, Unread)>) -> Vec<Listed> {
        if gone.is_empty() {
            return Vec::new();
        }
        let who: Vec<Addr> = gone.iter().map(|l| l.at).collect();
        let from = self.net.standard_from().unwrap_or(0);
        let told = history::read(self.doing, self.net, &history::Asked { who: &who, kinds: &[events::EV_BOOKED], named: None, from }, self.at);
        let mut coins: BTreeMap<Addr, BTreeSet<Addr>> = who.iter().map(|c| (*c, self.coins.iter().copied().collect())).collect();
        for l in &told.logs {
            if let (Some(set), Some(Ok(coin))) = (coins.get_mut(&l.address), l.topics.get(1).map(|w| <Addr>::try_from(&w[12..]))) {
                set.insert(coin);
            }
        }
        let mut b = Batch::default();
        let rows: Vec<_> = gone
            .into_iter()
            .map(|l| {
                let each: Vec<_> = coins[&l.at].iter().flat_map(|t| all.iter().map(|w| (*w, *t))).map(|(w, t)| (w, t, b.put(v::attributed(&l.at, w, t)))).collect();
                (l, each)
            })
            .collect();
        let a = b.go(self.net, self.at);
        let mut out = Vec::new();
        for (mut l, each) in rows {
            let mut whole = told.span.whole();
            for (w, t, slot) in &each {
                match a.firm(slot).known() {
                    Some(n) if !n.is_zero() => l.due.push((*w, *t, *n)),
                    Some(_) => {}
                    None => whole = false,
                }
            }
            if !whole {
                let why = told.span.why.clone().unwrap_or_else(|| Unread::Unread("logs 这家公司入过账的币没有读全".into()));
                unread.push((l.at, why));
            }
            if !l.due.is_empty() {
                out.push(l);
            }
        }
        out
    }

    pub fn run(&self, on: &mut Progress) -> Report {
        crate::mark::mark(crate::mark::FEATURE);
        let settled = finality::height(self.net).ok().map(|f| f.min(self.at.block()));
        let time = view::now(self.net, self.at).ok();
        let (mut unread, mut emitters, mut answers) = (Vec::new(), BTreeMap::new(), Vec::new());
        let mut stopped: Option<Unread> = None;
        for q in Asking::ALL {
            let got = match &stopped {
                _ => self.one_question(q, settled, on, &mut unread, &mut emitters),
            };
            let why = got.err();
            if let (None, Some(time)) = (&why, time) {
                on.checked.insert(q, When { block: self.at.block(), time });
            }
            stopped = stopped.or_else(|| why.clone());
            answers.push(Answer { asked: q, checked: on.checked.get(&q).copied(), why });
        }
        self.whose_seats(on, &mut unread);
        let listed = self.listed(on, &mut unread);
        Report { listed, answers, unread }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn how_far_each_question_got_reads_back_as_it_was_written() {
        let (a, b) = ([1; 20], [2; 20]);
        let p = Progress {
            founded: Some(u64::MAX),
            companies: BTreeMap::from([(a, BTreeSet::from([b])), (b, BTreeSet::new())]),
            through: BTreeMap::from([((Asking::First, a), 7), ((Asking::Third, b), 9)]),
            named: BTreeMap::from([(a, BTreeSet::from([Asking::Founded, Asking::Second]))]),
            checked: BTreeMap::from([(Asking::Second, When { block: 9, time: 1_700_000_000 })]),
        };
        assert_eq!(Progress::read(&p.written()), Some(p));
        assert_eq!(Progress::read(&Progress::default().written()), Some(Progress::default()));
        assert_eq!(Progress::read(&In::Obj(Vec::new())), None);
    }
}
