use zikaron::json::Value;
use zikaron_anchor::node;
use zikaron_anchor::rpc::Trouble;
use zikaron_anchor::said::Refusal;
use zikaron_anchor::wire::{self, W};
use zikaron_anchor::{endpoints, judge};

use crate::fault::{self, Fault, R};
use crate::finality::NotFinal;
use crate::nodes::{host_of, Net};
use crate::said;
use crate::seam::NodeAt;
use crate::send::Deed;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct At {
    chain: u64,
    block: u64,
    places: usize,
}

impl At {
    pub fn chain(self) -> u64 {
        self.chain
    }

    pub fn block(self) -> u64 {
        self.block
    }

    pub fn single(self) -> bool {
        self.places < 2
    }

    pub(crate) fn tag(self) -> Value {
        Value::Str(format!("0x{:x}", self.block))
    }

    pub(crate) fn on(self, net: &Net) -> R<()> {
        if self.chain == net.chain() { Ok(()) } else { Err(Fault::Usage(format!("链 {} 的高度拿来读链 {}", self.chain, net.chain()))) }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Two(usize);

impl Two {
    pub(crate) fn of(places: usize) -> Option<Two> {
        (places >= 2).then_some(Two(places))
    }

    pub fn places(self) -> usize {
        self.0
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Said<T, N = ()> {
    Yes(T, Two),
    One(T),
    No(N, Two),
    Unread(Fault),
}

impl<T, N> Said<T, N> {
    pub(crate) fn held(value: T, places: usize) -> Said<T, N> {
        match Two::of(places) {
            Some(two) => Said::Yes(value, two),
            None => Said::One(value),
        }
    }

    pub(crate) fn denied(why: N, places: usize, what: &str) -> Said<T, N> {
        match Two::of(places) {
            Some(two) => Said::No(why, two),
            None => Said::Unread(alone(what)),
        }
    }

    pub fn yes(&self) -> Option<&T> {
        match self {
            Said::Yes(x, _) | Said::One(x) => Some(x),
            _ => None,
        }
    }

    pub fn single(&self) -> bool {
        matches!(self, Said::One(_))
    }

    pub fn map<U>(self, f: impl FnOnce(T) -> U) -> Said<U, N> {
        match self {
            Said::Yes(x, two) => Said::Yes(f(x), two),
            Said::One(x) => Said::One(f(x)),
            Said::No(n, two) => Said::No(n, two),
            Said::Unread(e) => Said::Unread(e),
        }
    }

    pub fn or_unread(self) -> R<Result<T, N>> {
        match self {
            Said::Yes(x, _) | Said::One(x) => Ok(Ok(x)),
            Said::No(n, _) => Ok(Err(n)),
            Said::Unread(e) => Err(e),
        }
    }
}

pub(crate) fn alone(what: &str) -> Fault {
    Fault::Unread(format!("single 只有一处答:{what}"))
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Revert {
    pub data: Vec<u8>,
    pub said: String,
}

impl Revert {
    pub fn error(&self) -> Option<&'static str> {
        fault::contract_error_in(&self.data)
    }
}

pub(crate) type Heard = Vec<(String, Result<W, Trouble>)>;

type Viewed<'a> = [(String, Option<&'a Result<W, Trouble>>)];

pub(crate) fn hash_param(tx: &[u8; 32]) -> Value {
    Value::Arr(vec![Value::Str(zikaron::hexfmt::encode(tx))])
}

pub(crate) fn each(net: &Net, method: &str, params: &Value, enough: impl FnMut(&Viewed<'_>) -> bool) -> R<Heard> {
    let (nodes, _) = node::open_each(net.eps(), net.chain()).map_err(|t| said::fault_of(&t))?;
    let nodes = nodes.into_iter().map(|(u, ep)| (u, node::one_ask(ep))).collect();
    Ok(endpoints::ask_each(nodes, method, params, enough).into_iter().filter_map(|(n, got)| got.map(|g| (n, g))).collect())
}

pub(crate) fn fault_at(url: &str, t: &Trouble) -> Fault {
    fault::of_trouble(&NodeAt::new(url), t.clone(), None)
}

pub(crate) fn none_said(heard: &Heard) -> Fault {
    let faults: Vec<Fault> = heard.iter().filter_map(|(u, got)| got.as_ref().err().map(|t| fault_at(u, t))).collect();
    faults.iter().find(|f| matches!(f, Fault::Execution(_))).or(faults.first()).cloned().unwrap_or_else(|| Fault::Transport("no-answer 没有一台节点答".into()))
}

pub(crate) fn differ(heard: &[(String, Vec<u8>)]) -> Fault {
    let mut groups: Vec<(&[u8], Vec<String>)> = Vec::new();
    for (u, b) in heard {
        let at = zikaron_net::sayable(u);
        match groups.iter_mut().find(|(x, _)| x == b) {
            Some((_, who)) => who.push(at),
            None => groups.push((b, vec![at])),
        }
    }
    Fault::Disagree(format!("disagree {}", groups.iter().map(|(_, who)| who.join("、")).collect::<Vec<_>>().join(" ≠ ")))
}

pub fn height(net: &Net) -> R<At> {
    let (eps, _) = node::serving(net.eps(), net.chain()).map_err(|t| said::fault_of(&t))?;
    let (block, places) = node::head_block(&eps, net.chain()).map_err(|t| said::fault_of(&t))?;
    Ok(At { chain: net.chain(), block, places })
}

pub fn now(net: &Net, at: At) -> R<u64> {
    at.on(net)?;
    node::block_time(net.eps(), net.chain(), at.block).map_err(|t| said::fault_of(&t))
}

pub(crate) fn pinned(net: &Net, at: At, method: &str, params: Value) -> R<(Value, usize)> {
    at.on(net)?;
    asked(net, method, params)
}

pub(crate) fn asked(net: &Net, method: &str, params: Value) -> R<(Value, usize)> {
    let (eps, _) = node::serving(net.eps(), net.chain()).map_err(|t| said::fault_of(&t))?;
    let r = node::ask(&eps, method, &params).map_err(|t| said::fault_of(&t))?;
    Ok((r.value, if r.single_source { 1 } else { r.sources.max(2) }))
}

fn hex(v: &Value, what: &str) -> R<Vec<u8>> {
    v.as_str().and_then(zikaron::hexfmt::decode).ok_or_else(|| Fault::Endpoint(format!("malformed {what} 答的不是字节")))
}

fn who(a: &[u8; 20]) -> Value {
    Value::Str(zikaron::hexfmt::encode(a))
}

fn said_by<V, T, N>(got: R<(V, usize)>, read: impl FnOnce(V) -> R<T>) -> Said<T, N> {
    match got.and_then(|(v, n)| Ok((read(v)?, n))) {
        Ok((x, n)) => Said::held(x, n),
        Err(f) => Said::Unread(f),
    }
}

pub fn code(net: &Net, addr: &[u8; 20], at: At) -> Said<Vec<u8>> {
    match pinned(net, at, "eth_getCode", Value::Arr(vec![who(addr), at.tag()])).and_then(|(v, n)| Ok((hex(&v, "eth_getCode")?, n))) {
        Ok((b, n)) if b.is_empty() => Said::denied((), n, "这个地址没有代码"),
        Ok((b, n)) => Said::held(b, n),
        Err(f) => Said::Unread(f),
    }
}

pub fn codes(net: &Net, all: &[[u8; 20]], at: At) -> Vec<Said<Vec<u8>>> {
    if all.len() > 1 {
        let asks: Vec<(&'static str, Value)> = all.iter().map(|a| ("eth_getCode", Value::Arr(vec![who(a), at.tag()]))).collect();
        node::ask_ahead(net.eps(), net.chain(), &|_, _, _| asks.clone());
    }
    all.iter().map(|a| code(net, a, at)).collect()
}

pub fn slot(net: &Net, addr: &[u8; 20], slot: [u8; 32], at: At) -> Said<[u8; 32]> {
    let params = Value::Arr(vec![who(addr), Value::Str(zikaron::hexfmt::encode(&slot)), at.tag()]);
    said_by(pinned(net, at, "eth_getStorageAt", params), |v| {
        let b = hex(&v, "eth_getStorageAt")?;
        b.try_into().map_err(|_| Fault::Endpoint("malformed eth_getStorageAt 答的不是一格".into()))
    })
}

pub fn slots(net: &Net, addr: &[u8; 20], all: &[[u8; 32]], at: At) -> Vec<Said<[u8; 32]>> {
    if all.len() > 1 {
        let asks: Vec<(&'static str, Value)> = all.iter().map(|s| ("eth_getStorageAt", Value::Arr(vec![who(addr), Value::Str(zikaron::hexfmt::encode(s)), at.tag()]))).collect();
        node::ask_ahead(net.eps(), net.chain(), &|_, _, _| asks.clone());
    }
    all.iter().map(|s| slot(net, addr, *s, at)).collect()
}

pub fn balance(net: &Net, addr: &[u8; 20], at: At) -> Said<u128> {
    said_by(pinned(net, at, "eth_getBalance", Value::Arr(vec![who(addr), at.tag()])), |v| v.as_str().and_then(node::wei).ok_or_else(|| Fault::Endpoint("malformed eth_getBalance 答的不是一个数".into())))
}

pub(crate) fn call_value(from: Option<&[u8; 20]>, to: &[u8; 20], value: u128, data: &[u8]) -> Value {
    let mut m = vec![("data".to_string(), Value::Str(zikaron::hexfmt::encode(data)))];
    if let Some(f) = from {
        m.push(("from".to_string(), who(f)));
    }
    m.push(("to".to_string(), who(to)));
    if value > 0 {
        m.push(("value".to_string(), Value::Str(format!("0x{value:x}"))));
    }
    Value::Obj(m)
}

pub fn call(net: &Net, to: &[u8; 20], data: &[u8], at: At) -> Said<Vec<u8>, Revert> {
    run(net, call_value(None, to, 0, data), 0, at)
}

pub fn preview(net: &Net, from: &[u8; 20], deed: &Deed, at: At) -> Said<Vec<u8>, Revert> {
    run(net, call_value(Some(from), &deed.to, deed.value, &deed.data), deed.value, at)
}

pub fn preview_before(net: &Net, from: &[u8; 20], deed: &Deed, landed: u64) -> Said<Vec<u8>, Revert> {
    let Some(block) = landed.checked_sub(1) else { return Said::Unread(Fault::Usage("landed 第零块之前没有状态".into())) };
    run(net, call_value(Some(from), &deed.to, deed.value, &deed.data), deed.value, At { chain: net.chain(), block, places: 1 })
}

#[derive(Clone, Debug, PartialEq, Eq)]
enum Word {
    Value(Vec<u8>),
    Refused(Revert),
    Unsaid(Fault),
}

impl Word {
    fn key(&self) -> Option<Vec<u8>> {
        match self {
            Word::Value(b) => Some([&[1u8], b.as_slice()].concat()),
            Word::Refused(r) => Some([&[0u8], r.data.as_slice()].concat()),
            Word::Unsaid(_) => None,
        }
    }
}

const EXECUTED: [&str; 12] = ["invalid opcode", "invalidopcode", "invalidfeopcode", "evm error", "vm exception", "vm execution error", "out of gas", "outofgas", "stack underflow", "stack overflow", "invalid jump", "write protection"];

pub(crate) fn refused(said_json: &str, value: u128) -> Option<Revert> {
    let w = wire::parse(said_json.as_bytes());
    let member = |k: &str| w.as_ref().and_then(|x| x.member(k)).and_then(|x| x.as_str()).map(str::to_string);
    let message = member("message").unwrap_or_else(|| said_json.to_string());
    let data = w
        .as_ref()
        .and_then(|x| x.member("data"))
        .and_then(|d| d.as_str().or_else(|| d.member("data").and_then(|x| x.as_str())))
        .and_then(|h| zikaron::hexfmt::decode(h.trim()))
        .unwrap_or_default();
    let low = message.to_lowercase();
    let is = match fault::refusal_here(said_json, w.as_ref()) {
        Refusal::Reverted => true,
        Refusal::Funds => value == 0,
        Refusal::Coded(_) | Refusal::Other(_) => EXECUTED.iter().any(|m| low.contains(m)),
        _ => false,
    };
    is.then_some(Revert { data, said: message })
}

fn bytes_of(w: &W) -> Option<Vec<u8>> {
    w.as_str().and_then(zikaron::hexfmt::decode)
}

fn gas_of(w: &W) -> Option<Vec<u8>> {
    zikaron_anchor::tx::hex_qty(w).map(|n| n.to_be_bytes().to_vec())
}

type Reads = fn(&W) -> Option<Vec<u8>>;

fn word(url: &str, got: &Result<W, Trouble>, value: u128, reads: Reads) -> Word {
    match got {
        Ok(w) => match reads(w) {
            Some(b) => Word::Value(b),
            None => Word::Unsaid(Fault::Endpoint(format!("malformed {} 答的读不成", zikaron_net::sayable(url)))),
        },
        Err(Trouble::Node(e)) => refused(e, value).map_or_else(|| Word::Unsaid(fault_at(url, &Trouble::Node(e.clone()))), Word::Refused),
        Err(t) => Word::Unsaid(fault_at(url, t)),
    }
}

fn run(net: &Net, call: Value, value: u128, at: At) -> Said<Vec<u8>, Revert> {
    weighed(net, "eth_call", bytes_of, call, value, at)
}

pub(crate) fn estimate(net: &Net, call: Value, value: u128, at: At) -> Said<u64, Revert> {
    weighed(net, "eth_estimateGas", gas_of, call, value, at).map(|b| b.try_into().map(u64::from_be_bytes).unwrap_or(u64::MAX))
}

fn weighed(net: &Net, method: &'static str, reads: Reads, call: Value, value: u128, at: At) -> Said<Vec<u8>, Revert> {
    let params = Value::Arr(vec![call, at.tag()]);
    if let Err(f) = at.on(net) {
        return Said::Unread(f);
    }
    let eps = match node::serving(net.eps(), net.chain()) {
        Ok((eps, _)) => eps,
        Err(t) => return Said::Unread(said::fault_of(&t)),
    };
    if let Ok(r) = node::ask_call(&eps, method, &params) {
        if !r.single_source {
            let read = reads(&wire::from_core(&r.value)).ok_or_else(|| Fault::Endpoint(format!("malformed {method} 答的读不成")));
            return said_by(read.map(|b| (b, r.sources.max(2))), Ok);
        }
    }
    let heard = match each(net, method, &params, |view| {
        let words: Vec<(&str, Vec<u8>)> = view.iter().filter_map(|(u, got)| Some((u.as_str(), word(u, (*got)?, value, reads).key()?))).collect();
        judge::two_places_alike(&words)
    }) {
        Ok(h) => h,
        Err(f) => return Said::Unread(f),
    };
    let words: Vec<(String, Word)> = heard.iter().map(|(u, got)| (u.clone(), word(u, got, value, reads))).collect();
    let keyed: Vec<(String, Vec<u8>)> = words.iter().filter_map(|(u, w)| Some((u.clone(), w.key()?))).collect();
    let decided = |w: &Word, n: usize| match w {
        Word::Value(b) => Said::held(b.clone(), n),
        Word::Refused(r) => Said::denied(r.clone(), n, "这一笔会被拒"),
        Word::Unsaid(f) => Said::Unread(f.clone()),
    };
    if let Some(i) = judge::alike_among(&keyed) {
        let alike = keyed.iter().filter(|(_, b)| *b == keyed[i].1).map(|(u, _)| u.as_str());
        let n = endpoints::distinct_places(alike);
        let w = words.iter().find(|(u, _)| *u == keyed[i].0).map(|(_, w)| w);
        return w.map_or_else(|| Said::Unread(none_said(&heard)), |w| decided(w, n));
    }
    match keyed.first() {
        None => Said::Unread(none_said(&heard)),
        Some((_, first)) if keyed.iter().any(|(_, b)| b != first) => Said::Unread(differ(&keyed)),
        Some((u, _)) => words.iter().find(|(x, _)| x == u).map_or_else(|| Said::Unread(none_said(&heard)), |(_, w)| decided(w, 1)),
    }
}

pub(crate) fn hosts_alike(net: &Net, keyed: &[(String, Vec<u8>)]) -> Result<Vec<u8>, NotFinal> {
    let chain = net.chain();
    let count = |b: &[u8]| {
        let mut hosts: Vec<String> = keyed.iter().filter(|(_, x)| x == b).map(|(u, _)| host_of(u)).collect();
        hosts.sort();
        hosts.dedup();
        hosts.len()
    };
    let Some((_, first)) = keyed.first() else { return Err(NotFinal::Unread(Fault::Transport("no-answer 没有一台节点答".into()))) };
    let most = keyed.iter().map(|(_, b)| b).max_by_key(|b| count(b)).unwrap_or(first);
    if let Some((u, _)) = keyed.iter().find(|(_, b)| b != most) {
        return Err(NotFinal::Differ { chain, node: zikaron_net::sayable(u) });
    }
    if count(most) < 2 {
        return Err(NotFinal::OneAnswer { chain });
    }
    Ok(most.clone())
}

pub(crate) fn alike(net: &Net, to: &[u8; 20], data: &[u8], at: At) -> Result<Vec<u8>, NotFinal> {
    at.on(net).map_err(NotFinal::Unread)?;
    let params = Value::Arr(vec![call_value(None, to, 0, data), at.tag()]);
    let heard = each(net, "eth_call", &params, |_| false).map_err(NotFinal::Unread)?;
    let keyed: Vec<(String, Vec<u8>)> = heard.iter().filter_map(|(u, got)| Some((u.clone(), word(u, got, 0, bytes_of).key()?))).collect();
    if keyed.is_empty() {
        return Err(NotFinal::Unread(none_said(&heard)));
    }
    let b = hosts_alike(net, &keyed)?;
    match b.split_first() {
        Some((1, value)) => Ok(value.to_vec()),
        _ => Err(NotFinal::Unread(Fault::Execution("reverted 这一读被合约拒了".into()))),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_a_node_said_is_read_as_a_refusal_or_as_no_answer() {
        let usdt = r#"{"code":-32000,"message":"invalid opcode: INVALID"}"#;
        assert_eq!(refused(usdt, 0), Some(Revert { data: Vec::new(), said: "invalid opcode: INVALID".into() }), "victim: one paying in USDT from a short balance, told the chain could not be read");
        assert!(refused(r#"{"code":-32003,"message":"EVM error: InvalidFEOpcode"}"#, 0).is_some());
        let named = refused(r#"{"code":3,"message":"execution reverted","data":"0x9ea9a718"}"#, 0).expect("refused");
        assert_eq!(named.data, [0x9e, 0xa9, 0xa7, 0x18]);
        assert!(refused(r#"{"code":-32603,"message":"execution reverted"}"#, 0).is_some());
        assert!(refused(r#"{"code":-32000,"message":"insufficient balance"}"#, 0).is_some(), "a token that says so");
        for no in [
            r#"{"code":-32000,"message":"insufficient funds for gas * price + value"}"#,
            r#"{"code":-32005,"message":"rate limit exceeded"}"#,
            r#"{"code":-32601,"message":"Method not found"}"#,
            r#"{"code":-32000,"message":"header not found"}"#,
            r#"{"code":-32000,"message":"missing trie node"}"#,
            r#"{"code":-32602,"message":"invalid argument"}"#,
            r#"{"code":-32029,"message":"Too Many Requests"}"#,
        ] {
            assert_eq!(refused(no, 1), None, "victim: one told the contract refused when the node did not answer: {no}");
        }
    }

    #[test]
    fn a_denial_is_made_of_two_places_only() {
        assert_eq!(Two::of(1), None);
        assert!(matches!(Said::<u8>::denied((), 1, "x"), Said::Unread(Fault::Unread(_))));
        assert!(matches!(Said::<u8>::denied((), 2, "x"), Said::No((), t) if t.places() == 2));
        assert!(Said::<u8>::held(1, 1).single() && !Said::<u8>::held(1, 2).single());
    }
}
