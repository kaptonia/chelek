use std::collections::BTreeMap;

use chelek_charter::address::Logics;
use chelek_charter::Charter;
use chelek_chain::fault::Fault as Unread;
use chelek_chain::view::{self, Revert, Said};
use chelek_chain::{At, Net};
use chelek_literals::standard::{generation_of, Generation, GENERATIONS};
use chelek_literals::u256::U256;
use chelek_rules::copies::Company as Facts;
use chelek_rules::read::Read;

use crate::act::{Homes, Known};
use crate::ask::{denies, firm, twice, one, Addr, Batch};
use crate::present::{code_hash, Contract, Presence, Short};
use crate::succession;
use crate::views::{company as v, copies, wallet};

#[derive(Clone, Debug, PartialEq)]
pub enum Seen {
    Company { homes: Homes, salt: [u8; 32] },
    NotOne,
    Unfounded(Homes),
    Lacks(Vec<Contract>),
    Unread(Unread),
}

impl Seen {
    pub const fn word(&self) -> &'static str {
        match self {
            Seen::Company { .. } => "company",
            Seen::NotOne => "not-one",
            Seen::Unfounded(_) => "unfounded",
            Seen::Lacks(_) => "lacks",
            Seen::Unread(_) => "unread",
        }
    }

    pub fn homes(&self) -> Option<Homes> {
        match self {
            Seen::Company { homes, .. } => Some(*homes),
            _ => None,
        }
    }
}

fn single(what: &str) -> Seen {
    Seen::Unread(Unread::Unread(format!("single 只有一处答:{what}")))
}

pub(crate) fn expected(charter: &Charter, g: &'static Generation) -> Homes {
    Homes::of(&charter.addresses(&Logics::from(g)).company, g)
}

pub fn recognise(net: &Net, ground: &Presence, who: &Addr, charter: Option<&Charter>, at: At) -> Seen {
    crate::mark::mark(crate::mark::FEATURE);
    if let Some((homes, salt)) = ground.met.company(who) {
        return Seen::Company { homes, salt };
    }
    let seen = asked(net, ground, who, charter, at);
    match &seen {
        Seen::Company { salt, .. } => ground.ear.company(who, Some(*salt)),
        Seen::NotOne | Seen::Unfounded(_) => ground.ear.company(who, None),
        Seen::Lacks(_) | Seen::Unread(_) => {}
    }
    seen
}

fn asked(net: &Net, ground: &Presence, who: &Addr, charter: Option<&Charter>, at: At) -> Seen {
    match ground.need(&[Contract::Deployer, Contract::Company]) {
        Err(Short::Lacks(gone)) => return Seen::Lacks(gone),
        Err(Short::Unread(f)) => return Seen::Unread(f),
        Ok(()) => {}
    }
    let code = match view::code(net, who, at) {
        Said::Yes(c, _) => c,
        Said::One(_) => return single("该地址的代码"),
        Said::No(..) => return Seen::NotOne,
        Said::Unread(f) => return Seen::Unread(f),
    };
    let runs = |g: &Generation| g.company.proxy_code_hash == Some(code_hash(&code).as_str());
    let salt: [u8; 32] = match view::call(net, who, v::founding_salt(who).data(), at) {
        Said::Yes(b, _) => match b.try_into() {
            Ok(w) => w,
            Err(_) => return Seen::NotOne,
        },
        Said::One(_) => return single("该地址的创立盐"),
        Said::No(..) => return Seen::NotOne,
        Said::Unread(f) => return Seen::Unread(f),
    };
    if salt == [0; 32] {
        let named = charter.and_then(|c| GENERATIONS.into_iter().map(|g| expected(c, g)).find(|h| h.at == *who && runs(h.generation)));
        return named.map_or(Seen::NotOne, Seen::Unfounded);
    }
    let Some(g) = generation_of(who, &salt) else { return Seen::NotOne };
    confirmed(net, Homes::of(who, g), &code, salt, at)
}

fn confirmed(net: &Net, homes: Homes, code: &[u8], salt: [u8; 32], at: At) -> Seen {
    let (g, o) = (homes.generation, homes.organs);
    let mut b = Batch::default();
    let (w, l) = (b.put(v::wallet(&homes.at)), b.put(v::ledger(&homes.at)));
    let a = b.go(net, at);
    let runs = |who: &Addr, want: Option<&str>| match view::code(net, who, at) {
        Said::Yes(c, _) => Ok(want == Some(code_hash(&c).as_str())),
        Said::No(..) => Ok(false),
        Said::One(_) => Err(Unread::Unread("single 只有一处答:器官的代码".into())),
        Said::Unread(f) => Err(f),
    };
    let named = |s: Said<Addr, Revert>, want: Addr| match s {
        Said::Yes(x, _) => Ok(x == want),
        Said::No(..) => Ok(false),
        Said::One(_) => Err(Unread::Unread("single 只有一处答:器官的地址".into())),
        Said::Unread(f) => Err(f),
    };
    let all = || -> Result<bool, Unread> {
        Ok(g.company.proxy_code_hash == Some(code_hash(code).as_str())
            && named(a.of(&w), o.wallet)?
            && named(a.of(&l), o.ledger)?
            && runs(&o.wallet, g.wallet.proxy_code_hash)?
            && runs(&o.ledger, g.ledger.proxy_code_hash)?)
    };
    match all() {
        Ok(true) => Seen::Company { homes, salt },
        Ok(false) => Seen::Unread(Unread::Endpoint("malformed 地址由盐推得出,而代码或器官不是标准的".into())),
        Err(f) => Seen::Unread(f),
    }
}

pub fn book_open(net: &Net, homes: &Homes, at: At) -> Said<bool> {
    let want = homes.generation.book.proxy_code_hash;
    match view::code(net, &homes.organs.book, at) {
        Said::Yes(c, two) if want == Some(code_hash(&c).as_str()) => Said::Yes(true, two),
        Said::One(c) if want == Some(code_hash(&c).as_str()) => Said::One(true),
        Said::Yes(..) | Said::One(_) => Said::Unread(Unread::Endpoint("malformed 交易簿地址上的代码不是标准的".into())),
        Said::No((), two) => Said::Yes(false, two),
        Said::Unread(f) => Said::Unread(f),
    }
}

#[derive(Clone, Debug, PartialEq)]
pub enum End {
    Stands,
    NotThisVersion(Addr),
    NotItsHeir(Addr),
    Unread(Unread),
}

fn one_record(net: &Net, one: &Addr, other: &Addr, at: At) -> Result<bool, Unread> {
    let of = |who: &Addr| match succession::current(net, who, at) {
        Said::Yes(a, _) | Said::One(a) => Ok(a),
        Said::No(..) => Err(Unread::Execution("reverted current".into())),
        Said::Unread(f) => Err(f),
    };
    Ok(of(one)? == of(other)?)
}

pub fn successors(net: &Net, ground: &Presence, from: &Homes, at: At) -> (Vec<Homes>, End) {
    let mut line = vec![*from];
    loop {
        let here = line[line.len() - 1];
        let next = match one(net, v::successor(&here.at), at) {
            Said::One(a) if a == [0; 20] => return (line, End::Unread(Unread::Unread("single 只有一处答:没有后继".into()))),
            Said::Yes(a, _) | Said::One(a) => a,
            Said::No(..) => return (line, End::Unread(Unread::Execution("reverted successor".into()))),
            Said::Unread(f) => return (line, End::Unread(f)),
        };
        if next == [0; 20] || line.iter().any(|h| h.at == next) {
            return (line, End::Stands);
        }
        match recognise(net, ground, &next, None, at) {
            Seen::Company { homes, .. } => match one_record(net, &here.at, &next, at) {
                Ok(true) => line.push(homes),
                Ok(false) => return (line, End::NotItsHeir(next)),
                Err(f) => return (line, End::Unread(f)),
            },
            Seen::Unread(f) => return (line, End::Unread(f)),
            _ => return (line, End::NotThisVersion(next)),
        }
    }
}

pub fn predecessor(net: &Net, ground: &Presence, who: &Addr, at: At) -> Read<Option<Addr>> {
    let Read::Is(first) = denies(succession::root(net, who, at), |r| r == who) else { return Read::Unread };
    if first == *who {
        return Read::Is(None);
    }
    let Some(from) = recognise(net, ground, &first, None, at).homes() else { return Read::Unread };
    let (line, _) = successors(net, ground, &from, at);
    let here = line.iter().position(|h| h.at == *who);
    here.and_then(|i| i.checked_sub(1)).and_then(|i| line.get(i)).map(|h| Some(h.at)).into()
}

pub fn records(net: &Net, company: &Homes, at: At) -> Said<BTreeMap<u64, Addr>> {
    let book = company.generation.copies.at;
    let (chains, mut two, mut single) = match one(net, copies::chains_of(&book, company.at), at) {
        Said::Yes(c, t) => (c, Some(t), false),
        Said::One(c) => (c, None, true),
        Said::No(r, _) => return Said::Unread(Unread::Execution(format!("reverted {}", r.said))),
        Said::Unread(f) => {
            return match view::code(net, &book, at) {
                Said::No((), two) => Said::Yes(BTreeMap::new(), two),
                _ => Said::Unread(f),
            }
        }
    };
    let mut narrow = Vec::new();
    for c in chains {
        match c.0 {
            [n, 0, 0, 0] => narrow.push(n),
            _ => return Said::Unread(Unread::Endpoint(format!("malformed 登记着的链号 {} 过了 64 位,没有这样的链", c.to_dec()))),
        }
    }
    let mut b = Batch::default();
    let asked: Vec<(u64, _)> = narrow.iter().map(|n| (*n, b.put(copies::copy_of(&book, company.at, U256::from_u64(*n))))).collect();
    let a = b.go(net, at);
    let mut out = BTreeMap::new();
    for (chain, s) in &asked {
        match a.of(s) {
            Said::Yes(x, t) => (two, _) = (two.map(|was| if t.places() < was.places() { t } else { was }), out.insert(*chain, x)),
            Said::One(x) => (single, _) = (true, out.insert(*chain, x)),
            Said::No(r, _) => return Said::Unread(Unread::Execution(format!("reverted {}", r.said))),
            Said::Unread(f) => return Said::Unread(f),
        }
    }
    match two.filter(|_| !single) {
        Some(t) => Said::Yes(out, t),
        None => Said::One(out),
    }
}

pub fn facts(net: &Net, ground: &Presence, who: &Addr, at: At) -> Facts {
    let seen = recognise(net, ground, who, None, at);
    let Some(homes) = seen.homes() else {
        return Facts { standard: if seen == Seen::NotOne { Read::Is(false) } else { Read::Unread }, ..Facts::default() };
    };
    Facts {
        standard: Read::Is(true),
        successor: twice(one(net, v::successor(who), at).map(|a| (a != [0; 20]).then_some(a))),
        current: twice(succession::current(net, who, at)),
        records: twice(records(net, &homes, at)),
        predecessor: predecessor(net, ground, who, at),
    }
}

pub fn copies_of_each_other(one_side: (&Net, &Homes, At), other: (&Net, &Homes, At)) -> Read<bool> {
    let names = |(net, h, at): (&Net, &Homes, At), (far, x): (&Net, &Homes)| -> Read<bool> {
        let q = copies::copy_of(&h.generation.copies.at, h.at, U256::from_u64(far.chain()));
        firm(one(net, q, at).map(|a| a == x.at))
    };
    match (names(one_side, (other.0, other.1)), names(other, (one_side.0, one_side.1))) {
        (Read::Is(a), Read::Is(b)) => Read::Is(a && b),
        _ => Read::Unread,
    }
}

pub fn acquainted(net: &Net, ground: &Presence, own: Option<Homes>, targets: &[Addr], tokens: &[Addr], at: At) -> Result<Known, Unread> {
    let listed = chelek_literals::constants::network_of(net.chain()).map(|n| n.tokens).unwrap_or_default();
    let mut k = Known { own, tokens: tokens.to_vec(), ..Known::default() };
    k.tokens.extend(listed.iter().filter_map(|t| crate::hexes::addr_of("币", t.address).ok()));
    for t in targets {
        if k.face(t) != crate::act::Face::Stranger {
            continue;
        }
        if let Some(homes) = ground.met.owner(t) {
            k.others.push(homes);
            continue;
        }
        let said = match view::call(net, t, wallet::company(t).data(), at) {
            Said::Yes(b, _) | Said::One(b) => wallet::company(t).answered(&b).ok(),
            Said::No(..) => None,
            Said::Unread(f) => return Err(f),
        };
        for who in [Some(*t), said].into_iter().flatten() {
            match recognise(net, ground, &who, None, at) {
                Seen::Company { homes, .. } => {
                    let o = homes.organs;
                    if [homes.at, o.wallet, o.ledger, o.book].contains(t) {
                        k.others.push(homes);
                        break;
                    }
                }
                Seen::Unread(f) => return Err(f),
                _ => {}
            }
        }
    }
    Ok(k)
}
