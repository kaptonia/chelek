use zikaron::json::Value;
use zikaron_anchor::wire::W;
use zikaron_anchor::{endpoints, judge, node, tx};

use crate::deploy;
use crate::fault::{Fault, R};
use crate::finality::NotFinal;
use crate::logs::Log;
use crate::multi;
use crate::nodes::Net;
use crate::view::{self, Said};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Receipt {
    pub tx: [u8; 32],
    pub block: u64,
    pub block_hash: [u8; 32],
    pub ok: bool,
    pub from: [u8; 20],
    pub to: Option<[u8; 20]>,
    pub contract: Option<[u8; 20]>,
    pub gas_used: u64,
    pub price: u128,
    pub data_fee: Option<u128>,
    pub logs: Vec<Log>,
}

fn wei(w: &W, k: &str) -> Option<u128> {
    w.member(k)?.as_str().and_then(node::wei)
}

fn address(w: &W, k: &str) -> Option<Option<[u8; 20]>> {
    match w.member(k) {
        None => Some(None),
        Some(v) if v.is_null() => Some(None),
        Some(_) => Some(Some(tx::data(w, k)?.try_into().ok()?)),
    }
}

impl Receipt {
    fn of(w: &W) -> Option<Receipt> {
        let status = tx::qty_u64(w, "status")?;
        let hash: [u8; 32] = tx::data(w, "transactionHash")?.try_into().ok()?;
        let block = tx::qty_u64(w, "blockNumber")?;
        let logs = w.member("logs")?.as_arr()?.iter().map(Log::of).collect::<Option<Vec<_>>>()?;
        if status > 1 || logs.iter().any(|l| l.tx != hash || l.block != block) {
            return None;
        }
        Some(Receipt {
            tx: hash,
            block,
            block_hash: tx::data(w, "blockHash")?.try_into().ok()?,
            ok: status == 1,
            from: tx::data(w, "from")?.try_into().ok()?,
            to: address(w, "to")?,
            contract: address(w, "contractAddress")?,
            gas_used: tx::qty_u64(w, "gasUsed")?,
            price: wei(w, "effectiveGasPrice")?,
            data_fee: wei(w, "l1Fee"),
            logs,
        })
    }

    fn compared(&self) -> Receipt {
        let logs = self.logs.clone();
        Receipt { data_fee: None, logs, ..self.clone() }
    }
}

enum Held {
    Whole(Box<Receipt>),
    None,
}

fn read(w: &W, asked: &[u8; 32]) -> Option<Held> {
    if w.is_null() {
        return Some(Held::None);
    }
    Receipt::of(w).filter(|r| r.tx == *asked).map(|r| Held::Whole(Box::new(r)))
}

fn key(h: &Held) -> Vec<u8> {
    match h {
        Held::Whole(r) => format!("{:?}", r.compared()).into_bytes(),
        Held::None => Vec::new(),
    }
}

pub fn receipt(net: &Net, hash: &[u8; 32]) -> Said<Receipt> {
    judged(net, hash).map(|(r, _)| r)
}

pub(crate) fn receipt_wire(net: &Net, hash: &[u8; 32]) -> Said<W> {
    judged(net, hash).map(|(_, w)| w)
}

fn judged(net: &Net, hash: &[u8; 32]) -> Said<(Receipt, W)> {
    let hash = *hash;
    let heard = match view::each(net, "eth_getTransactionReceipt", &view::hash_param(&hash), move |v| {
        let keyed: Vec<(&str, Vec<u8>)> = v.iter().filter_map(|(u, got)| Some((u.as_str(), key(&read((*got)?.as_ref().ok()?, &hash)?)))).filter(|(_, k)| !k.is_empty()).collect();
        judge::two_places_alike(&keyed)
    }) {
        Ok(h) => h,
        Err(f) => return Said::Unread(f),
    };
    let mut held: Vec<(String, Held)> = Vec::new();
    let wire_of = |at: &str| heard.iter().find(|(u, _)| u == at).and_then(|(_, g)| g.as_ref().ok()).cloned();
    let mut shapeless: Option<Fault> = None;
    for (u, got) in &heard {
        match got {
            Ok(w) => match read(w, &hash) {
                Some(h) => held.push((u.clone(), h)),
                None => shapeless = Some(Fault::Endpoint(format!("malformed {} 的回执读不成", zikaron_net::sayable(u)))),
            },
            Err(_) => {}
        }
    }
    let keyed: Vec<(String, Vec<u8>)> = held.iter().map(|(u, h)| (u.clone(), key(h))).collect();
    let keyed: Vec<(String, Vec<u8>)> = if keyed.iter().any(|(_, k)| !k.is_empty()) { keyed.into_iter().filter(|(_, k)| !k.is_empty()).collect() } else { keyed };
    let answer = |want: &[u8]| {
        let alike: Vec<&(String, Held)> = held.iter().filter(|(_, h)| key(h) == want).collect();
        let places = endpoints::distinct_places(alike.iter().map(|(u, _)| u.as_str()));
        match alike.first() {
            Some((at, Held::Whole(r))) => {
                let Some(w) = wire_of(at) else { return Said::Unread(view::none_said(&heard)) };
                let mut whole = (**r).clone();
                let fees: Vec<Option<u128>> = alike.iter().map(|(_, h)| if let Held::Whole(x) = h { x.data_fee } else { None }).collect();
                whole.data_fee = fees.first().copied().flatten().filter(|f| fees.iter().all(|x| *x == Some(*f)));
                Said::held((whole, w), places)
            }
            _ => Said::denied((), places, "没有这一笔的回执"),
        }
    };
    if let Some(i) = judge::alike_among(&keyed) {
        return answer(&keyed[i].1);
    }
    match keyed.first() {
        None => Said::Unread(shapeless.unwrap_or_else(|| view::none_said(&heard))),
        Some((_, first)) if keyed.iter().any(|(_, k)| k != first) => Said::Unread(view::differ(&keyed)),
        Some((_, first)) => answer(first),
    }
}

pub(crate) fn receipt_on_hosts(net: &Net, hash: &[u8; 32]) -> Result<Option<Receipt>, NotFinal> {
    let heard = view::each(net, "eth_getTransactionReceipt", &view::hash_param(hash), |_| false).map_err(NotFinal::Unread)?;
    let held: Vec<(String, Held)> = heard.iter().filter_map(|(u, got)| Some((u.clone(), read(got.as_ref().ok()?, hash)?))).collect();
    let keyed: Vec<(String, Vec<u8>)> = held.iter().map(|(u, h)| (u.clone(), key(h))).collect();
    if keyed.is_empty() {
        return Err(NotFinal::Unread(view::none_said(&heard)));
    }
    let alike = view::hosts_alike(net, &keyed)?;
    Ok(held.into_iter().find(|(_, h)| key(h) == alike).and_then(|(_, h)| if let Held::Whole(r) = h { Some(*r) } else { None }))
}

pub fn receipts(net: &Net, hashes: &[[u8; 32]]) -> Vec<Said<Receipt>> {
    let asks: Vec<(&'static str, Value)> = hashes.iter().map(|h| ("eth_getTransactionReceipt", view::hash_param(h))).collect();
    if asks.len() > 1 {
        node::ask_ahead(net.eps(), net.chain(), &|_, _, _| asks.clone());
    }
    hashes.iter().map(|h| receipt(net, h)).collect()
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Tx {
    pub block: Option<u64>,
    pub from: [u8; 20],
    pub to: Option<[u8; 20]>,
    pub value: u128,
    pub input: Vec<u8>,
}

pub fn transaction(net: &Net, hash: &[u8; 32]) -> Said<Tx> {
    let (v, places) = match view::asked(net, "eth_getTransactionByHash", view::hash_param(hash)) {
        Ok(x) => x,
        Err(f) => return Said::Unread(f),
    };
    if matches!(v, Value::Null) {
        return Said::denied((), places, "没有这一笔");
    }
    let bytes = |k: &str| v.member(k).and_then(Value::as_str).and_then(zikaron::hexfmt::decode);
    let quantity = |k: &str| v.member(k).and_then(Value::as_str).and_then(node::wei);
    let read = || -> Option<Tx> {
        Some(Tx {
            block: quantity("blockNumber").and_then(|n| u64::try_from(n).ok()),
            from: bytes("from")?.try_into().ok()?,
            to: match bytes("to") {
                Some(b) => Some(b.try_into().ok()?),
                None => None,
            },
            value: quantity("value")?,
            input: bytes("input")?,
        })
    };
    read().map_or_else(|| Said::Unread(Fault::Endpoint("malformed eth_getTransactionByHash 答的读不成一笔".into())), |t| Said::held(t, places))
}

const NESTED: usize = 8;
const LEAVES: usize = 4_096;

fn leaves(to: [u8; 20], data: Vec<u8>, deep: usize, out: &mut Vec<([u8; 20], Vec<u8>)>) {
    if out.len() >= LEAVES {
        return;
    }
    let inside = if Some(to) == deploy::multicall3() && deep > 0 { multi::pieces(&data) } else { None };
    match inside {
        Some(p) => p.into_iter().for_each(|x| leaves(x.to, x.data, deep - 1, out)),
        None => out.push((to, data)),
    }
}

pub fn calls_of(t: &Tx) -> Vec<([u8; 20], Vec<u8>)> {
    let mut out = Vec::new();
    if let Some(to) = t.to {
        leaves(to, t.input.clone(), NESTED, &mut out);
    }
    out
}

pub fn proved(net: &Net, hash: &[u8; 32]) -> R<Option<tx::Tx>> {
    let (nodes, _) = node::open_each(net.eps(), net.chain()).map_err(|t| crate::said::fault_of(&t))?;
    let (chain, h) = (net.chain(), *hash);
    type Got = Result<Option<tx::Tx>, zikaron_anchor::scan::Refusal>;
    let got = endpoints::until_enough(
        nodes,
        move |(_, ep)| Some(zikaron_anchor::scan::tx_proved(node::one_ask(ep).as_mut(), chain, &h)),
        || None,
        |s: &[Option<Option<Got>>]| s.iter().flatten().flatten().any(|g| matches!(g, Ok(Some(_)))),
        |g: &Option<Got>| matches!(g, Some(Ok(Some(_)))),
    );
    let got: Vec<Got> = got.into_iter().flatten().flatten().collect();
    if let Some(t) = got.iter().find_map(|g| g.as_ref().ok().and_then(Option::as_ref)) {
        return Ok(Some(t.clone()));
    }
    match got.iter().find_map(|g| g.as_ref().err()) {
        Some(e) => Err(Fault::Endpoint(format!("malformed {}", e.detail()))),
        None if got.is_empty() => Err(Fault::Transport("no-answer 没有一台节点答".into())),
        None => Ok(None),
    }
}
