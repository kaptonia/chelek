use zikaron::json::Value;
use zikaron_anchor::node;

use crate::fault::{Fault, R};
use crate::nodes::Net;
use crate::said;
use crate::view::Said;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Storage {
    pub root: [u8; 32],
    pub value: Vec<u8>,
    pub nodes: Vec<Vec<u8>>,
}

fn read(v: &Value) -> Option<Storage> {
    let hex = |x: &Value| x.as_str().and_then(zikaron::hexfmt::decode);
    let row = match v.member("storageProof")?.as_arr()?.as_slice() {
        [one] => one,
        _ => return None,
    };
    let value = node::wei(row.member("value")?.as_str()?).map(|n| n.to_be_bytes().to_vec()).or_else(|| hex(row.member("value")?))?;
    Some(Storage {
        root: hex(v.member("storageHash")?)?.try_into().ok()?,
        value: value.into_iter().skip_while(|b| *b == 0).collect(),
        nodes: row.member("proof")?.as_arr()?.iter().map(hex).collect::<Option<_>>()?,
    })
}

pub fn storage(net: &Net, who: &[u8; 20], slot: &[u8; 32], block: u64) -> Said<Storage> {
    let params = Value::Arr(vec![Value::Str(zikaron::hexfmt::encode(who)), Value::Arr(vec![Value::Str(zikaron::hexfmt::encode(slot))]), Value::Str(format!("0x{block:x}"))]);
    let got = || -> R<(Storage, usize)> {
        let (eps, _) = node::serving(net.eps(), net.chain()).map_err(|t| said::fault_of(&t))?;
        let r = node::ask_named_within(&eps, "eth_getProof", &params, &["storageHash", "storageProof"], None).map_err(|t| said::fault_of(&t))?;
        let p = read(&r.value).ok_or_else(|| Fault::Endpoint("malformed eth_getProof 答的读不成一份证明".into()))?;
        Ok((p, if r.single_source { 1 } else { r.sources.max(2) }))
    };
    match got() {
        Ok((p, n)) => Said::held(p, n),
        Err(f) => Said::Unread(f),
    }
}
