use std::collections::BTreeMap;

use zikaron::json::Value;
use zikaron_anchor::{node, settled};

use crate::fault::Fault;
use crate::kept::Room;
use crate::nodes::Net;
use crate::view::{self, At, Said};

pub fn file(chain: u64) -> String {
    format!("times-{chain}.json")
}

fn kept<M: Room + ?Sized>(room: &M, chain: u64) -> BTreeMap<u64, u64> {
    let read = || -> Option<BTreeMap<u64, u64>> {
        let v = zikaron::json::parse(&room.read(&file(chain))?).ok()?;
        v.member("times")?
            .as_arr()?
            .iter()
            .map(|r| match r.as_arr()?.as_slice() {
                [Value::Int(b), Value::Int(t)] => Some((*b, *t)),
                _ => None,
            })
            .collect()
    };
    read().unwrap_or_default()
}

fn written(times: &BTreeMap<u64, u64>) -> Vec<u8> {
    let rows = times.iter().map(|(b, t)| Value::Arr(vec![Value::Int(*b), Value::Int(*t)])).collect();
    zikaron::json::canon_bytes(&Value::Obj(vec![("times".into(), Value::Arr(rows))]))
}

pub fn of<M: Room + ?Sized>(net: &Net, blocks: &[u64], at: At, room: Option<&M>) -> Vec<(u64, Said<u64>)> {
    let mut want: Vec<u64> = blocks.to_vec();
    want.sort_unstable();
    want.dedup();
    if let Err(f) = at.on(net) {
        return want.into_iter().map(|b| (b, Said::Unread(f.clone()))).collect();
    }
    let held = room.map(|r| kept(r, net.chain())).unwrap_or_default();
    let params = |b: u64| Value::Arr(vec![Value::Str(format!("0x{b:x}")), Value::Bool(false)]);
    let asks: Vec<(&'static str, Value)> = want.iter().filter(|b| !held.contains_key(b) && **b <= at.block()).map(|b| ("eth_getBlockByNumber", params(*b))).collect();
    if asks.len() > 1 {
        node::ask_ahead(net.eps(), net.chain(), &|_, _, _| asks.clone());
    }
    let deep = at.block().saturating_sub(settled::margin_of(net.chain()));
    let mut fresh: BTreeMap<u64, u64> = BTreeMap::new();
    let out: Vec<(u64, Said<u64>)> = want
        .into_iter()
        .map(|b| {
            if let Some((t, two)) = held.get(&b).copied().zip(view::Two::of(2)) {
                return (b, Said::Yes(t, two));
            }
            if b > at.block() {
                return (b, Said::Unread(Fault::Unread(format!("not-reached 第 {b} 块在本趟高度之后"))));
            }
            let got = view::asked(net, "eth_getBlockByNumber", params(b)).and_then(|(v, n)| {
                let t = v.member("timestamp").and_then(Value::as_str).and_then(node::wei).and_then(|t| u64::try_from(t).ok());
                t.map(|t| (t, n)).ok_or_else(|| Fault::Unread(format!("no-time 第 {b} 块没有时刻")))
            });
            match got {
                Ok((t, n)) => {
                    if n >= 2 && b <= deep {
                        fresh.insert(b, t);
                    }
                    (b, Said::held(t, n))
                }
                Err(f) => (b, Said::Unread(f)),
            }
        })
        .collect();
    if let (Some(room), false) = (room, fresh.is_empty()) {
        let name = file(net.chain());
        let _held = room.hold(&name);
        let mut all = kept(room, net.chain());
        all.extend(fresh);
        let _ = room.put(&name, &written(&all));
    }
    out
}
