

use zikaron_anchor::scan::{AgreedLogs, Asked, IndexSaid, Lacks, LogFilter, Refusal, Topic};
use zikaron_anchor::wire::W;
use zikaron_anchor::{action, node, patience, tx};

use crate::act::Doing;
use crate::fault::{Fault, R};
use crate::nodes::{Indexed, Net};
use crate::said::{self, NOT_REACHED, OLD_RECEIPT};
use crate::seam::Upto;
use crate::view::{self, At, Said};

pub const PARTS: u64 = 128;
pub const FIRST_WIDTH: u64 = 128_000;
const FAILS_IN_A_ROW: u32 = 2;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Log {
    pub address: [u8; 20],
    pub topics: Vec<[u8; 32]>,
    pub data: Vec<u8>,
    pub block: u64,
    pub block_hash: [u8; 32],
    pub tx: [u8; 32],
    pub index: u64,
}

fn fixed<const N: usize>(w: &W, k: &str) -> Option<[u8; N]> {
    tx::data(w, k)?.try_into().ok()
}

impl Log {
    pub(crate) fn of(w: &W) -> Option<Log> {
        let topics = w.member("topics")?.as_arr()?.iter().map(|t| zikaron::hexfmt::decode(t.as_str()?)?.try_into().ok()).collect::<Option<Vec<[u8; 32]>>>()?;
        Some(Log {
            address: fixed(w, "address")?,
            topics,
            data: tx::data(w, "data")?,
            block: tx::qty_u64(w, "blockNumber")?,
            block_hash: fixed(w, "blockHash")?,
            tx: fixed(w, "transactionHash")?,
            index: tx::qty_u64(w, "logIndex")?,
        })
    }
}

impl Log {
    pub(crate) fn written(&self) -> chelek_literals::json::In {
        use chelek_literals::json::In;
        let hex = |b: &[u8]| In::Str(zikaron::hexfmt::encode(b));
        let quantity = |n: u64| In::Str(format!("0x{n:x}"));
        In::Obj(vec![
            ("address".into(), hex(&self.address)),
            ("blockHash".into(), hex(&self.block_hash)),
            ("blockNumber".into(), quantity(self.block)),
            ("data".into(), hex(&self.data)),
            ("logIndex".into(), quantity(self.index)),
            ("topics".into(), In::Arr(self.topics.iter().map(|t| hex(t)).collect())),
            ("transactionHash".into(), hex(&self.tx)),
        ])
    }
}

pub fn indexed(address: &[u8; 20]) -> [u8; 32] {
    let mut w = [0u8; 32];
    w[12..].copy_from_slice(address);
    w
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Topics(Vec<Vec<[u8; 32]>>);

impl Topics {
    pub fn of(kinds: &[[u8; 32]]) -> R<Topics> {
        if kinds.is_empty() {
            return Err(Fault::Usage("一问日志要点名事件".into()));
        }
        Ok(Topics(vec![kinds.to_vec()]))
    }

    pub fn at(mut self, place: usize, any: &[[u8; 32]]) -> R<Topics> {
        if !(1..=3).contains(&place) || any.is_empty() {
            return Err(Fault::Usage(format!("一问日志的第 {place} 位主题空着")));
        }
        if self.0.len() <= place {
            self.0.resize(place + 1, Vec::new());
        }
        self.0[place] = any.to_vec();
        Ok(self)
    }

    fn filter(&self, addresses: &[[u8; 20]]) -> LogFilter {
        let topics = self
            .0
            .iter()
            .map(|t| match t.as_slice() {
                [] => Topic::Any,
                [one] => Topic::One(*one),
                many => Topic::AnyOf(many.to_vec()),
            })
            .collect();
        LogFilter { addresses: addresses.to_vec(), topics }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Discovery {
    pub topics: Topics,
    pub from: u64,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Read {
    pub logs: Vec<Log>,
    pub gaps: Vec<(u64, u64)>,
    pub through: Option<u64>,
}

impl Read {
    pub fn complete(&self) -> bool {
        self.gaps.is_empty()
    }
}

fn index_fault(net: &Net) -> Fault {
    let misses = action::index_misses(net.chain());
    for m in &misses {
        if let IndexSaid::NotHeld { at, lacks: Lacks::Receipt(tx) } = &m.said {
            return Fault::LogIndex(format!("{OLD_RECEIPT} {} 没有 {tx} 的回执", zikaron_net::sayable(at)));
        }
    }
    let said: Vec<String> = misses.iter().map(|m| m.evidence()).collect();
    Fault::LogIndex(format!("index 链 {} 的日志索引没有答成:{}", net.chain(), said.join(";")))
}

fn refusal(net: &Net, refused: &[(String, Refusal)]) -> Fault {
    let Some((at, r)) = refused.first() else { return Fault::Transport("no-answer 没有一台节点答".into()) };
    let text = format!("scan-refused {} {}", zikaron_net::sayable(at), r.detail());
    match r {
        Refusal::Unanswered { asked: Asked::NoAddress, .. } => index_fault(net),
        Refusal::Unanswered { asked: Asked::OverAsks { .. }, .. } => Fault::OverAsks(text),
        Refusal::Unanswered { asked: Asked::Broke { broke, .. }, .. } => view::fault_at(at, &crate::rpc::Trouble::Transport(broke.clone())),
        Refusal::ChainIdMismatch { .. } => Fault::WrongChain(text),
        _ => Fault::Endpoint(text),
    }
}

fn refuted(chain: u64) -> Vec<(String, String)> {
    let one = |m: zikaron_anchor::scan::IndexMiss| match m.said {
        IndexSaid::NotHeld { at, lacks: Lacks::Log(tx) } => Some((at, tx)),
        _ => None,
    };
    action::index_misses(chain).into_iter().filter_map(one).collect()
}

fn ask(net: &Net, filter: &LogFilter, from: u64, to: u64) -> R<Vec<Log>> {
    let (nodes, _) = node::open_each(net.eps(), net.chain()).map_err(|t| said::fault_of(&t))?;
    let (names, nodes): (Vec<String>, Vec<_>) = nodes.into_iter().map(|(u, ep)| (zikaron_net::sayable(&u), ep)).unzip();
    let before = refuted(net.chain());
    let got: AgreedLogs = crate::scan_agreed(nodes, net.chain(), filter, from, to);
    if got.answered == 0 {
        return Err(refusal(net, &got.refused));
    }
    if !got.agreed {
        if got.answered > 1 {
            return Err(Fault::Disagree(format!("disagree 链 {} 的几台节点给的日志不同:{}", net.chain(), names.join(" ≠ "))));
        }
        if let Some((at, tx)) = refuted(net.chain()).into_iter().find(|x| !before.contains(x)) {
            return Err(Fault::Disagree(format!("disagree 链 {} 的几台节点给的日志不同:{} 上 {tx} 的回执里没有日志索引给的那一条", net.chain(), zikaron_net::sayable(&at))));
        }
    }
    let mut logs = got.logs.iter().map(Log::of).collect::<Option<Vec<_>>>().ok_or_else(|| Fault::Endpoint("malformed eth_getLogs 有一条日志读不成".into()))?;
    logs.sort_by_key(|l| (l.block, l.index));
    logs.dedup();
    Ok(logs)
}

pub fn found(net: &Indexed, asks: &[Discovery], to: At) -> R<Vec<Vec<Log>>> {
    to.on(net)?;
    asks.iter()
        .map(|a| if a.from > to.block() { Ok(Vec::new()) } else { ask(net, &a.topics.filter(&[]), a.from, to.block()) })
        .collect()
}

pub(crate) fn whole(net: &Net, who: &[[u8; 20]], topics: &Topics, from: u64, at: At, to: u64) -> R<Vec<Log>> {
    if who.is_empty() && net.has_index().is_none() {
        return Err(index_fault(net));
    }
    let kept = if who.is_empty() { Vec::new() } else { with_code(net, who, at)? };
    if from > to || (kept.is_empty() && !who.is_empty()) {
        return Ok(Vec::new());
    }
    ask(net, &topics.filter(&kept), from, to)
}

pub fn in_block(net: &Net, who: &[u8; 20], topics: &Topics, block: u64, at: At) -> R<Vec<Log>> {
    at.on(net)?;
    if block > at.block() {
        return Err(Fault::Unread(format!("{NOT_REACHED} 链 {} 的节点尚未同步到第 {block} 块", net.chain())));
    }
    let (from, to) = (block, block);
    whole(net, &[*who], topics, from, at, to)
}

fn with_code(net: &Net, who: &[[u8; 20]], at: At) -> R<Vec<[u8; 20]>> {
    let mut kept = Vec::new();
    for (a, code) in who.iter().zip(view::codes(net, who, at)) {
        match code {
            Said::Yes(..) | Said::One(_) => kept.push(*a),
            Said::No(..) => {}
            Said::Unread(f) => return Err(f),
        }
    }
    Ok(kept)
}

fn width(net: &Net) -> u64 {
    net.eps().iter().filter_map(|e| patience::answered_width(&e.url.place())).max().map_or(FIRST_WIDTH, |w| w.saturating_mul(PARTS)).max(1)
}

pub fn of(doing: &Doing, net: &Net, who: &[[u8; 20]], topics: &Topics, from: u64, to: At, land: &mut dyn FnMut(&Read) -> bool) -> R<Read> {
    to.on(net)?;
    let end = to.block();
    let who = with_code(net, who, to)?;
    if who.is_empty() || from > end {
        return Ok(Read { through: Some(end), ..Read::default() });
    }
    let filter = topics.filter(&who);
    if net.has_index().is_some() {
        if let Ok(logs) = ask(net, &filter, from, end) {
            return Ok(Read { logs, gaps: Vec::new(), through: Some(end) });
        }
    }
    in_trips(doing, net, &filter, from, end, land)
}

fn in_trips(doing: &Doing, net: &Net, filter: &LogFilter, from: u64, end: u64, land: &mut dyn FnMut(&Read) -> bool) -> R<Read> {
    let first = width(net);
    let mut wide = first;
    let mut near = end.saturating_sub(wide - 1).max(from);
    let mut read = Read::default();
    let mut why: Option<Fault> = None;
    loop {
        match doing.trip(near == from, || ask(net, filter, near, end)) {
            Ok(logs) => {
                read.logs = logs;
                break;
            }
            Err(f) if near < end && matches!(f, Fault::OverAsks(_)) => {
                wide = (wide / 2).max(1);
                near = end.saturating_sub(wide - 1).max(from);
            }
            Err(f) => return Err(f),
        }
    }
    if near == from {
        read.through = Some(end);
        return Ok(read);
    }
    let last = near - 1;
    read.gaps = vec![(from, last)];
    if !land(&read) {
        return Ok(read);
    }
    let mut at = from;
    let mut early: Vec<Log> = Vec::new();
    let mut holes: Vec<(u64, u64)> = Vec::new();
    let mut fails = 0;
    wide = wide.max(width(net).min(wide.saturating_mul(2)));
    let full = first.max(wide);
    while at <= last {
        let stop = at.saturating_add(wide - 1).min(last);
        match doing.trip(holes.is_empty(), || ask(net, filter, at, stop)) {
            Ok(logs) => {
                fails = 0;
                early.extend(logs);
                wide = wide.max(full.min(width(net)).min(wide.saturating_mul(2)));
                if holes.is_empty() {
                    read.through = Some(stop);
                }
            }
            Err(Fault::OverAsks(_)) if stop > at => {
                wide = (wide / 2).max(1);
                continue;
            }
            Err(f) => {
                fails += 1;
                why = Some(f);
                holes.push((at, stop));
                if fails >= FAILS_IN_A_ROW {
                    break;
                }
            }
        }
        at = stop + 1;
        let mut so_far = read.clone();
        so_far.logs = early.iter().chain(&read.logs).cloned().collect();
        so_far.gaps = joined(&holes, (at <= last).then_some((at, last)));
        if so_far.gaps.is_empty() {
            so_far.through = Some(end);
        }
        if !land(&so_far) {
            return Ok(so_far);
        }
    }
    read.gaps = joined(&holes, (at <= last && fails >= FAILS_IN_A_ROW).then(|| (at, last)));
    if early.is_empty() && read.logs.is_empty() && read.through.is_none() && !read.gaps.is_empty() {
        return Err(why.unwrap_or_else(|| Fault::Unread("logs 一段也没有读成".into())));
    }
    if read.gaps.is_empty() {
        read.through = Some(end);
    }
    early.extend(std::mem::take(&mut read.logs));
    read.logs = early;
    Ok(read)
}

fn joined(holes: &[(u64, u64)], rest: Option<(u64, u64)>) -> Vec<(u64, u64)> {
    let mut out: Vec<(u64, u64)> = Vec::new();
    for (a, b) in holes.iter().copied().chain(rest) {
        match out.last_mut() {
            Some(l) if a <= l.1.saturating_add(1) => l.1 = l.1.max(b),
            _ => out.push((a, b)),
        }
    }
    out
}


#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LogAsk {
    pub addrs: Vec<String>,
    pub topics: Vec<Vec<String>>,
    pub from: u64,
    pub to: Upto,
}

impl LogAsk {
    pub fn named(addr: Option<&str>, topics: Vec<Vec<String>>, at: usize, from: u64, to: Upto) -> R<LogAsk> {
        if at == 0 || topics.get(at).is_none_or(Vec::is_empty) {
            return Err(Fault::Usage(format!("取日志要点名主体:主题位 {at} 空着")));
        }
        Ok(LogAsk { addrs: addr.map(str::to_string).into_iter().collect(), topics, from, to })
    }

    pub(crate) fn rest(&self) -> String {
        let list = |v: &[String]| match v {
            [] => "null".to_string(),
            [one] => format!("\"{}\"", one.to_ascii_lowercase()),
            many => format!("[{}]", many.iter().map(|x| format!("\"{}\"", x.to_ascii_lowercase())).collect::<Vec<_>>().join(",")),
        };
        let addr = if self.addrs.is_empty() { String::new() } else { format!(",\"address\":{}", list(&self.addrs)) };
        format!("{addr},\"topics\":[{}]", self.topics.iter().map(|t| list(t)).collect::<Vec<_>>().join(","))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_question_names_its_events_and_a_place_it_names_is_never_empty() {
        assert!(Topics::of(&[]).is_err());
        let t = Topics::of(&[[1; 32], [2; 32]]).expect("named");
        for (place, any) in [(0, vec![[3; 32]]), (4, vec![[3; 32]]), (2, Vec::new())] {
            assert!(t.clone().at(place, &any).is_err(), "victim: one of the first book of an empty home, for whom the whole chain's events are asked");
        }
        let t = t.at(2, &[indexed(&[9; 20])]).expect("placed");
        let f = t.filter(&[]);
        assert!(matches!(&f.topics[..], [Topic::AnyOf(k), Topic::Any, Topic::One(w)] if k.len() == 2 && w[12..] == [9; 20]));
    }

    #[test]
    fn stretches_not_read_are_told_as_few_as_they_are() {
        assert_eq!(joined(&[(5, 9), (10, 20), (30, 40)], Some((41, 50))), [(5, 20), (30, 50)]);
        assert_eq!(joined(&[], None), []);
    }
}
