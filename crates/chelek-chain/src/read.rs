use chelek_literals::json::{In, Out};
use zikaron::json::Value;
use zikaron_anchor::node;

use crate::endpoints::Table;
use crate::fault::{Fault, R};
use crate::logs::{self, Topics};
pub use crate::logs::LogAsk;
use crate::nodes::Net;
use crate::seam::{self, NodeAt};
use crate::transport::Transport;
use crate::view::{self, Said};
use crate::{ask, mark, proof, recall, txs};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Agreement {
    Agreed,
    Single,
}

impl Agreement {
    pub const fn word(self) -> &'static str {
        match self {
            Agreement::Agreed => "agreed",
            Agreement::Single => "single",
        }
    }
}

#[derive(Clone, Debug)]
pub struct Reading {
    pub value: In,
    pub agreement: Agreement,
    pub endpoints: usize,
    pub left: Vec<(NodeAt, String)>,
}

impl Reading {
    pub fn rows(&self) -> Vec<(&'static str, Out)> {
        let mut m = vec![("agreement", Out::S(self.agreement.word().to_string())), ("endpoints", Out::N(self.endpoints as u64))];
        if !self.left.is_empty() {
            m.push(("left", Out::A(self.left.iter().map(|(e, why)| Out::O(vec![("endpoint", Out::S(e.said())), ("why", Out::S(why.clone()))])).collect())));
        }
        m
    }
}

pub const UNANSWERED: &str = "unanswered ";

fn reading(value: In, places: usize) -> Reading {
    Reading { value, agreement: if places >= 2 { Agreement::Agreed } else { Agreement::Single }, endpoints: places, left: Vec::new() }
}

pub fn as_str(r: &Reading) -> R<String> {
    r.value.as_str().map(str::to_string).ok_or_else(|| Fault::Endpoint(format!("该答一个字符串:{:?}", r.value)))
}

pub fn asked_until<I: Send + 'static, X: Send + 'static>(items: Vec<I>, work: impl Fn(I) -> X + Send + Sync + 'static, mut enough: impl FnMut(&[Option<&X>]) -> bool, answered: impl Fn(&X) -> bool) -> Vec<Option<X>> {
    crate::endpoints::until_enough(items, move |i| Some(work(i)), || None, |slots: &[Option<Option<X>>]| {
        let view: Vec<Option<&X>> = slots.iter().map(|x| x.as_ref().and_then(Option::as_ref)).collect();
        enough(&view)
    }, move |got: &Option<X>| got.as_ref().is_some_and(&answered))
    .into_iter()
    .map(Option::flatten)
    .collect()
}

pub fn all<X>(_: &[Option<&X>]) -> bool {
    false
}

fn tagged(v: &Value) -> bool {
    matches!(v, Value::Str(s) if s == seam::TAG_LATEST)
}

fn pinned(net: &Net, method: &str, params: Value) -> R<Value> {
    let Value::Arr(mut ps) = params else { return Ok(params) };
    let slot = match method {
        seam::M_GET_BLOCK => 0,
        seam::M_CALL | seam::M_GET_BALANCE | seam::M_GET_CODE | seam::M_ESTIMATE_GAS => 1,
        _ => return Ok(Value::Arr(ps)),
    };
    if ps.get(slot).is_some_and(tagged) {
        ps[slot] = view::height(net)?.tag();
    }
    Ok(Value::Arr(ps))
}

fn at_net(table: &Table, method: &str, params: Value) -> R<Reading> {
    if let Some(f) = recall::refuse(method) {
        return Err(f);
    }
    let net = Net::of_table(table)?;
    if method == seam::M_BLOCK_NUMBER {
        let at = view::height(&net)?;
        return Ok(reading(In::Str(seam::quantity(at.block())), if at.single() { 1 } else { 2 }));
    }
    if method == seam::M_GET_RECEIPT {
        let hash = match &params {
            Value::Arr(ps) => ps.first().and_then(Value::as_str).and_then(zikaron::hexfmt::decode).and_then(|b| <[u8; 32]>::try_from(b).ok()),
            _ => None,
        };
        let hash = hash.ok_or_else(|| Fault::Usage("回执要按 32 字节的交易号问".into()))?;
        return match txs::receipt_wire(&net, &hash) {
            Said::Yes(w, two) => ask::in_wire(&w).map(|v| reading(v, two.places())).ok_or_else(|| Fault::Endpoint("malformed 回执读不进值域".into())),
            Said::One(w) => ask::in_wire(&w).map(|v| reading(v, 1)).ok_or_else(|| Fault::Endpoint("malformed 回执读不进值域".into())),
            Said::No((), two) => Ok(reading(In::Null, two.places())),
            Said::Unread(f) => Err(f),
        };
    }
    let params = pinned(&net, method, params)?;
    let (v, places) = view::asked(&net, method, params)?;
    Ok(reading(ask::in_of(&v), places))
}

pub fn read_agreed<T: Transport>(_t: &T, table: &Table, method: &'static str, params: Vec<Out>) -> R<Reading> {
    mark::mark(mark::FEATURE);
    if let Some(kept) = recall::answer(table.on, method, &recall::params_text(&params)) {
        return kept;
    }
    at_net(table, method, Value::Arr(params.iter().map(ask::zk_out).collect()))
}

pub(crate) fn read_agreed_raw<T: Transport>(_t: &T, table: &Table, method: &'static str, params_json: &str) -> R<Reading> {
    if let Some(kept) = recall::answer(table.on, method, params_json) {
        return kept;
    }
    at_net(table, method, ask::params_text(params_json)?)
}

pub(crate) fn transaction_kept<T: Transport>(t: &T, table: &Table, params_json: &str) -> R<Reading> {
    read_agreed_raw(t, table, seam::M_GET_TX, params_json)
}

pub fn height<T: Transport>(t: &T, table: &Table) -> R<(u64, Reading)> {
    let r = read_agreed(t, table, seam::M_BLOCK_NUMBER, Vec::new())?;
    Ok((seam::read_quantity(&as_str(&r)?)?, r))
}

pub fn balance<T: Transport>(t: &T, table: &Table, addr: &str, at: &str) -> R<(String, Reading)> {
    seam::need_address(addr)?;
    let r = read_agreed(t, table, seam::M_GET_BALANCE, vec![Out::S(addr.to_string()), Out::S(at.to_string())])?;
    Ok((seam::read_big_decimal(&as_str(&r)?)?, r))
}

pub fn call<T: Transport>(t: &T, table: &Table, to: &str, data: &str, at: &str) -> R<(String, Reading)> {
    seam::need_address(to)?;
    seam::need_hex_bytes("calldata", data)?;
    let r = read_agreed(t, table, seam::M_CALL, vec![Out::O(vec![("data", Out::S(data.to_string())), ("to", Out::S(to.to_string()))]), Out::S(at.to_string())])?;
    Ok((as_str(&r)?, r))
}

pub fn code<T: Transport>(t: &T, table: &Table, addr: &str, at: &str) -> R<(Vec<u8>, Reading)> {
    seam::need_address(addr)?;
    let r = read_agreed(t, table, seam::M_GET_CODE, vec![Out::S(addr.to_string()), Out::S(at.to_string())])?;
    let hex = as_str(&r)?;
    let b = zikaron::hexfmt::decode(&hex).ok_or_else(|| Fault::Endpoint(format!("运行码不是偶数位十六进制:{hex:?}")))?;
    Ok((b, r))
}

pub fn block_by_number<T: Transport>(t: &T, table: &Table, n: u64) -> R<(In, Reading)> {
    let r = read_agreed(t, table, seam::M_GET_BLOCK, vec![Out::S(seam::quantity(n)), Out::B(false)])?;
    Ok((r.value.clone(), r))
}

pub fn transaction<T: Transport>(t: &T, table: &Table, hash: &str) -> R<(In, Reading)> {
    let r = read_agreed(t, table, seam::M_GET_TX, vec![Out::S(hash.to_string())])?;
    Ok((r.value.clone(), r))
}

pub fn chain_guard<T: Transport>(t: &T, table: &Table, expect: u64) -> R<(u64, Reading)> {
    let r = read_agreed(t, table, seam::M_CHAIN_ID, Vec::new())?;
    let id = seam::read_quantity(&as_str(&r)?)?;
    if id != expect {
        return Err(Fault::WrongChain(format!("端点表说的是链 {id},本趟认的是链 {expect}")));
    }
    Ok((id, r))
}

pub fn forget_checked() {
    node::forget_serving();
    crate::trace::forget();
}

pub fn storage_proof<T: Transport>(_t: &T, table: &Table, addr: &str, slot: &str, block: u64) -> R<(In, Reading)> {
    let word = |s: &str| zikaron::hexfmt::decode(s);
    let who: [u8; 20] = word(addr).and_then(|b| b.try_into().ok()).ok_or_else(|| Fault::Usage("地址不成形".into()))?;
    let cell: [u8; 32] = word(slot).and_then(|b| b.try_into().ok()).ok_or_else(|| Fault::Usage("存储格不成形".into()))?;
    let net = Net::of_table(table)?;
    let (p, n) = match proof::storage(&net, &who, &cell, block) {
        Said::Yes(p, two) => (p, two.places()),
        Said::One(p) => (p, 1),
        Said::No((), _) => return Err(view::alone("没有这一份证明")),
        Said::Unread(f) => return Err(f),
    };
    let s = |b: &[u8]| In::Str(zikaron::hexfmt::encode(b));
    let quantity = match p.value.iter().map(|b| format!("{b:02x}")).collect::<String>().trim_start_matches('0') {
        "" => "0x0".to_string(),
        d => format!("0x{d}"),
    };
    let v = In::Obj(vec![
        ("storageHash".into(), s(&p.root)),
        ("storageProof".into(), In::Arr(vec![In::Obj(vec![("key".into(), In::Str(slot.to_ascii_lowercase())), ("proof".into(), In::Arr(p.nodes.iter().map(|b| s(b)).collect())), ("value".into(), In::Str(quantity))])])),
    ]);
    Ok((v.clone(), reading(v, n)))
}

pub fn holds_ahead(table: &Table) -> bool {
    crate::action::current_is_open() && recall::current().is_none() && !table.is_empty()
}

fn ahead(table: &Table, asks: Vec<(&'static str, Value)>) {
    if asks.len() < 2 || !holds_ahead(table) {
        return;
    }
    let Ok(net) = Net::of_table(table) else { return };
    let asks: Vec<(&'static str, Value)> = asks.into_iter().filter_map(|(m, p)| Some((m, pinned(&net, m, p).ok()?))).collect();
    node::ask_ahead(net.eps(), net.chain(), &|_, _, _| asks.clone());
}

pub fn ahead_balances<T: Transport>(_t: &T, table: &Table, addrs: &[String], at: &str) {
    ahead(table, addrs.iter().map(|a| (seam::M_GET_BALANCE, Value::Arr(vec![Value::Str(a.clone()), Value::Str(at.into())]))).collect());
}

pub fn ahead_calls<T: Transport>(_t: &T, table: &Table, from: Option<&str>, calls: &[(String, String)], at: &str) {
    let one = |(to, data): &(String, String)| {
        let mut m = vec![("data".to_string(), Value::Str(data.clone()))];
        if let Some(f) = from {
            m.push(("from".to_string(), Value::Str(f.to_string())));
        }
        m.push(("to".to_string(), Value::Str(to.clone())));
        (seam::M_CALL, Value::Arr(vec![Value::Obj(m), Value::Str(at.into())]))
    };
    ahead(table, calls.iter().map(one).collect());
}

pub fn ahead_receipts<T: Transport>(_t: &T, table: &Table, hashes: &[String]) {
    ahead(table, hashes.iter().map(|h| (seam::M_GET_RECEIPT, Value::Arr(vec![Value::Str(h.clone())]))).collect());
}

pub fn together<T: Transport, X>(_t: &T, _table: &Table, work: impl FnOnce() -> X) -> X {
    let _read = node::OneRead::open();
    work()
}

pub(crate) fn side_by_side<I: Send + 'static, X: Send + 'static>(items: Vec<I>, work: impl Fn(I) -> X + Send + Sync + 'static) -> Vec<Option<X>> {
    let scope = recall::scope();
    let work = std::sync::Arc::new(move |i: I| recall::within_all(&scope, || work(i)));
    let mut out: Vec<Option<X>> = Vec::with_capacity(items.len());
    let mut rest = items.into_iter().peekable();
    while rest.peek().is_some() {
        let part: Vec<I> = rest.by_ref().take(seam::ITEMS_AT_ONCE).collect();
        let w = work.clone();
        out.extend(asked_until(part, move |i| w(i), all, |_| false));
    }
    out
}

pub fn logs_asked_whole<T: Transport>(t: &T, table: &Table, ask: &LogAsk) -> R<(Vec<In>, Reading)> {
    if let Some(kept) = recall::logs(table.on, &ask.rest(), ask.from, ask.to) {
        return kept;
    }
    logs_rest_as_asked(t, table, &ask.rest(), ask.from, ask.to)
}

pub(crate) fn logs_rest_as_asked<T: Transport>(_t: &T, table: &Table, rest: &str, from: u64, to: seam::Upto) -> R<(Vec<In>, Reading)> {
    let net = Net::of_table(table)?;
    let v = ask::params_text(&format!("{{{}}}", rest.strip_prefix(',').unwrap_or(rest)))?;
    let bytes = |x: &Value| x.as_str().and_then(zikaron::hexfmt::decode);
    let list = |x: Option<&Value>| -> Vec<Value> {
        match x {
            Some(Value::Arr(a)) => a.clone(),
            Some(Value::Null) | None => Vec::new(),
            Some(one) => vec![one.clone()],
        }
    };
    let bad = || Fault::Usage(format!("一问日志的筛选读不成:{rest}"));
    let who = list(v.member("address")).iter().map(|x| bytes(x)?.try_into().ok()).collect::<Option<Vec<[u8; 20]>>>().ok_or_else(bad)?;
    let rows = list(v.member("topics")).iter().map(|t| list(Some(t)).iter().map(|x| bytes(x)?.try_into().ok()).collect::<Option<Vec<[u8; 32]>>>()).collect::<Option<Vec<_>>>().ok_or_else(bad)?;
    let mut topics = Topics::of(rows.first().map_or(&[], Vec::as_slice))?;
    for (i, any) in rows.iter().enumerate().skip(1).filter(|(_, any)| !any.is_empty()) {
        topics = topics.at(i, any)?;
    }
    let at = view::height(&net)?;
    let upto = match to {
        seam::Upto::Block(n) => n.min(at.block()),
        seam::Upto::Latest => at.block(),
    };
    let got = logs::whole(&net, &who, &topics, from, at, upto)?;
    let rows: Vec<In> = got.iter().map(logs::Log::written).collect();
    Ok((rows.clone(), reading(In::Arr(rows), if at.single() { 1 } else { 2 })))
}
