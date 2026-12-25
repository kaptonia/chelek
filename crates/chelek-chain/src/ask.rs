use chelek_literals::json::{In, Out};
use zikaron::json::Value as Zk;

use crate::fault::{self, Fault, R};
use crate::rpc::{self, Endpoint, Trouble};
use crate::seam::NodeAt;
use crate::transport::Transport;
use crate::wire::{self, W};

pub const BODY_SEP: &str = " · ";

static ASKED: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);

pub fn asked() -> u64 {
    ASKED.load(std::sync::atomic::Ordering::SeqCst)
}

pub fn asks_out() {
    let _ = crate::nodes::wire();
}

pub(crate) fn watch() -> bool {
    rpc::watch_asks(|a| {
        ASKED.fetch_add(a.methods.len().max(1) as u64, std::sync::atomic::Ordering::SeqCst);
        if chelek::asks::on() {
            chelek::asks::put(node_row(a));
        }
    })
}

fn node_row(a: &rpc::Asked<'_>) -> Vec<(String, chelek::json::Value)> {
    use chelek::json::Value;
    use rpc::Ended;
    let (word, extra): (&str, Vec<(&str, Value)>) = match &a.ended {
        Ended::Answered { logs, bytes } => ("answered", vec![("logs", logs.map_or(Value::Null, |n| Value::Int(n as u64))), ("bytes", Value::Int(*bytes as u64))]),
        Ended::Rejected(words) => ("rejected", vec![("words", Value::Str((*words).to_string()))]),
        Ended::Deadline => ("deadline", Vec::new()),
        Ended::Closed => ("closed", Vec::new()),
        Ended::Status(code) => ("status", vec![("status", Value::Int(u64::from(*code)))]),
        Ended::Broke(kind) => ("broke", vec![("kind", Value::Str((*kind).to_string()))]),
        Ended::Unserved => ("unserved", Vec::new()),
        Ended::Contradiction => ("contradiction", Vec::new()),
    };
    let mut row = chelek::asks::row(a.at, a.place, a.lane.word(), a.method, a.took, word);
    row.push(("from".into(), core_of(a.from)));
    row.push(("to".into(), core_of(a.to)));
    if !a.methods.is_empty() {
        let mut ms: Vec<&str> = a.methods.to_vec();
        ms.sort_unstable();
        ms.dedup();
        row.push(("batch".into(), Value::Int(a.methods.len() as u64)));
        row.push(("methods".into(), Value::Arr(ms.into_iter().map(|m| Value::Str(m.to_string())).collect())));
    }
    row.extend(extra.into_iter().map(|(k, v)| (k.to_string(), v)));
    row
}

pub fn zk_of(v: &chelek::json::Value) -> Zk {
    use chelek::json::Value;
    match v {
        Value::Null => Zk::Null,
        Value::Bool(b) => Zk::Bool(*b),
        Value::Int(n) => Zk::Int(*n),
        Value::Str(s) => Zk::Str(s.clone()),
        Value::Arr(a) => Zk::Arr(a.iter().map(zk_of).collect()),
        Value::Obj(m) => Zk::Obj(m.iter().map(|(k, x)| (k.clone(), zk_of(x))).collect()),
    }
}

pub fn core_of(v: &Zk) -> chelek::json::Value {
    use chelek::json::Value;
    match v {
        Zk::Null => Value::Null,
        Zk::Bool(b) => Value::Bool(*b),
        Zk::Int(n) => Value::Int(*n),
        Zk::Str(s) => Value::Str(s.clone()),
        Zk::Arr(a) => Value::Arr(a.iter().map(core_of).collect()),
        Zk::Obj(m) => Value::Obj(m.iter().map(|(k, x)| (k.clone(), core_of(x))).collect()),
    }
}

pub(crate) fn zk_out(o: &Out) -> Zk {
    match o {
        Out::S(s) => Zk::Str(s.clone()),
        Out::N(n) => Zk::Int(*n),
        Out::B(b) => Zk::Bool(*b),
        Out::A(a) => Zk::Arr(a.iter().map(zk_out).collect()),
        Out::O(m) => Zk::Obj(m.iter().map(|(k, v)| ((*k).to_string(), zk_out(v))).collect()),
        Out::Null => Zk::Null,
    }
}

pub(crate) fn in_of(v: &Zk) -> In {
    match v {
        Zk::Null => In::Null,
        Zk::Bool(b) => In::Bool(*b),
        Zk::Int(n) => In::Int(i64::try_from(*n).unwrap_or(i64::MAX)),
        Zk::Str(s) => In::Str(s.clone()),
        Zk::Arr(a) => In::Arr(a.iter().map(in_of).collect()),
        Zk::Obj(m) => In::Obj(m.iter().map(|(k, x)| (k.clone(), in_of(x))).collect()),
    }
}

pub(crate) fn in_wire(w: &W) -> Option<In> {
    wire::to_core(w).map(|v| in_of(&v))
}

pub(crate) fn params_text(params_json: &str) -> R<Zk> {
    wire::parse(params_json.as_bytes()).and_then(|w| wire::to_core(&w)).ok_or_else(|| Fault::Usage(format!("一问的参数读不成值:{params_json}")))
}

fn one<T: Transport>(_t: &T, node: &NodeAt, method: &str, params_json: &str, patient: bool) -> R<In> {
    if let Some(f) = crate::recall::refuse(method) {
        return Err(f);
    }
    let params = params_text(params_json)?;
    let mut ep = zikaron_anchor::node::endpoint_at(node.written()).ok_or_else(|| Fault::Usage(format!("{node} 不是一个端点地址")))?;
    let got: Result<W, Trouble> = if patient { zikaron_anchor::patience::ask(ep.as_mut(), method, &params) } else { Endpoint::call(ep.as_mut(), method, &params) };
    let w = got.map_err(|t| fault::of_trouble(node, t, None))?;
    in_wire(&w).ok_or_else(|| Fault::Endpoint(format!("malformed {node} 的答读不进值域:{}", wire::write(&w).chars().take(200).collect::<String>())))
}

pub fn call_one_raw<T: Transport>(t: &T, node: &NodeAt, method: &'static str, params_json: &str) -> R<In> {
    one(t, node, method, params_json, true)
}

pub fn call_one_raw_once<T: Transport>(t: &T, node: &NodeAt, method: &'static str, params_json: &str) -> R<In> {
    one(t, node, method, params_json, false)
}

pub fn agree(a: &In, b: &In) -> bool {
    match (a, b) {
        (In::Obj(x), In::Obj(y)) => x.iter().all(|(k, v)| y.iter().find(|(k2, _)| k2 == k).map_or(true, |(_, w)| agree(v, w))),
        (In::Arr(x), In::Arr(y)) => x.len() == y.len() && x.iter().zip(y).all(|(v, w)| agree(v, w)),
        _ => fingerprint(a) == fingerprint(b),
    }
}

pub fn groups(answers: &[(NodeAt, In)]) -> Vec<(&In, Vec<&NodeAt>)> {
    let mut g: Vec<(&In, Vec<&NodeAt>)> = Vec::new();
    for (e, v) in answers {
        match g.iter_mut().find(|(rep, _)| agree(rep, v)) {
            Some((_, m)) => m.push(e),
            None => g.push((v, vec![e])),
        }
    }
    let size = |v: &In| v.as_arr().map_or(0, <[In]>::len);
    g.sort_by(|a, b| b.1.len().cmp(&a.1.len()).then(size(b.0).cmp(&size(a.0))));
    g
}

pub fn standing(own: &[In], reference: &[In]) -> (usize, usize) {
    let lacks = reference.iter().filter(|x| !own.iter().any(|y| agree(x, y))).count();
    let extra = own.iter().filter(|y| !reference.iter().any(|x| agree(x, y))).count();
    (lacks, extra)
}

pub fn split(what: &str, answers: &[(NodeAt, In)]) -> Option<String> {
    let groups = groups(answers);
    if groups.len() < 2 {
        return None;
    }
    let who = |m: &[&NodeAt]| m.iter().map(|n| n.said()).collect::<Vec<_>>().join("、");
    if let Some(lists) = groups.iter().map(|(v, m)| v.as_arr().map(|a| (a, m.as_slice()))).collect::<Option<Vec<_>>>() {
        let counts: Vec<String> = lists.iter().map(|(l, m)| format!("{} {} 条", who(m), l.len())).collect();
        let (big, bm) = lists[0];
        let rel: Vec<String> = lists[1..]
            .iter()
            .map(|(l, m)| {
                let (lacks, extra) = standing(l, big);
                if l.is_empty() {
                    format!("{} 是空的", who(m))
                } else if extra == 0 {
                    format!("{} 是 {} 的子集,缺 {lacks} 条", who(m), who(bm))
                } else if lacks == 0 {
                    format!("{} 比 {} 多出 {extra} 条", who(m), who(bm))
                } else {
                    format!("{} 有 {extra} 条 {} 没有,缺 {lacks} 条 {} 有的", who(m), who(bm), who(bm))
                }
            })
            .collect();
        return Some(format!("{what} 各家说法不一:{};{}", counts.join("、"), rel.join(";")));
    }
    let short = |v: &In| {
        let f = fingerprint(v);
        if f.chars().count() > 80 { format!("{}…", f.chars().take(80).collect::<String>()) } else { f }
    };
    if groups.iter().any(|(v, _)| matches!(v, In::Null)) {
        let none: Vec<String> = groups.iter().filter(|(v, _)| matches!(v, In::Null)).flat_map(|(_, m)| m.iter().map(|n| n.said())).collect();
        let some: Vec<String> = groups.iter().filter(|(v, _)| !matches!(v, In::Null)).map(|(v, m)| format!("{} 有({})", who(m), short(v))).collect();
        return Some(format!("{what} 各家说法不一:{} 没有;{}", none.join("、"), some.join(";")));
    }
    let each: Vec<String> = groups.iter().map(|(v, m)| format!("{} 答 {}", who(m), short(v))).collect();
    Some(format!("{what} 各家说法不一:{}", each.join(";")))
}

pub fn fingerprint(v: &In) -> String {
    let mut s = String::new();
    put(v, &mut s);
    s
}

fn put(v: &In, out: &mut String) {
    match v {
        In::Null => out.push_str("null"),
        In::Bool(b) => out.push_str(if *b { "true" } else { "false" }),
        In::Int(n) => out.push_str(&n.to_string()),
        In::Str(s) => {
            out.push('"');
            out.push_str(&s.replace('\\', "\\\\").replace('"', "\\\""));
            out.push('"');
        }
        In::Arr(a) => {
            out.push('[');
            for (i, x) in a.iter().enumerate() {
                if i > 0 {
                    out.push(',');
                }
                put(x, out);
            }
            out.push(']');
        }
        In::Obj(m) => {
            let mut idx: Vec<usize> = (0..m.len()).collect();
            idx.sort_by(|a, b| m[*a].0.as_bytes().cmp(m[*b].0.as_bytes()));
            out.push('{');
            for (i, k) in idx.into_iter().enumerate() {
                if i > 0 {
                    out.push(',');
                }
                put(&In::Str(m[k].0.clone()), out);
                out.push(':');
                put(&m[k].1, out);
            }
            out.push('}');
        }
    }
}
