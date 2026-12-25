use std::time::Duration;

use chelek_literals::json::{self, In, Out};
use chelek_literals::literals::READ_FLOOR_FORM;
use chelek_seal::envelope::Doc;
use chelek_seal::pen::Pen;
use zikaron_anchor::action;
use zikaron_anchor::node;

use crate::fault::{Fault, R};
use crate::kept::Shelf;
use crate::nodes::Net;
use crate::said::{self, NOT_REACHED};
use crate::view;

pub const FILE: &str = chelek_seal::rooms::FLOOR;
pub const HOLDS_SECS: u64 = 120;
pub const BEAT: Duration = Duration::from_secs(2);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Row {
    pub chain: u64,
    pub block: u64,
    pub time: u64,
}

fn read(bytes: &[u8]) -> R<Vec<Row>> {
    let bad = |what: &str| Fault::Unread(format!("{}{FILE}: {what}", crate::kept::UNKEPT));
    let v = json::read(bytes).map_err(|_| bad("not JSON"))?;
    if v.get("v").and_then(In::as_str) != Some(READ_FLOOR_FORM) {
        return Err(bad("another form"));
    }
    let n = |r: &In, k: &str| match r.get(k) {
        Some(In::Int(n)) => u64::try_from(*n).ok(),
        _ => None,
    };
    v.get("rows").and_then(In::as_arr).ok_or_else(|| bad("rows"))?.iter().map(|r| Some(Row { chain: n(r, "chain")?, block: n(r, "block")?, time: n(r, "time")? })).collect::<Option<Vec<_>>>().ok_or_else(|| bad("a row"))
}

fn written(rows: &[Row]) -> Vec<u8> {
    let rows = rows.iter().map(|r| Out::O(vec![("block", Out::N(r.block)), ("chain", Out::N(r.chain)), ("time", Out::N(r.time))])).collect();
    json::write(&Out::O(vec![("rows", Out::A(rows)), ("v", Out::S(READ_FLOOR_FORM.into()))]))
}

fn holds(r: &Row, now: u64) -> bool {
    now.abs_diff(r.time) <= HOLDS_SECS
}

pub fn held(shelf: &Shelf, now: u64) -> R<Vec<Row>> {
    let rows = shelf.read(Doc::ReadFloor, FILE)?.map_or_else(|| Ok(Vec::new()), |b| read(&b))?;
    Ok(rows.into_iter().filter(|r| holds(r, now)).collect())
}

pub fn keep(shelf: &Shelf, pen: &Pen, chain: u64, block: u64, now: u64) -> R<()> {
    shelf.change(pen, Doc::ReadFloor, FILE, |was| {
        let mut rows = was.map_or_else(|| Ok(Vec::new()), |b| read(&b))?;
        let still = rows.iter().find(|r| r.chain == chain && holds(r, now)).map_or(0, |r| r.block);
        rows.retain(|r| r.chain != chain && holds(r, now));
        rows.push(Row { chain, block: block.max(still), time: now });
        rows.sort_by_key(|r| r.chain);
        Ok((written(&rows), ()))
    })
}

pub(crate) fn raise(net: &Net, block: u64) {
    for e in net.eps() {
        action::landed(e.url.for_transport(), block);
    }
}

fn not_reached(net: &Net, what: &str) -> Fault {
    Fault::Unread(format!("{NOT_REACHED} 链 {} 的节点尚未同步到 {what}", net.chain()))
}

pub fn seen(net: &Net, tx: [u8; 32], until: Duration) -> R<u64> {
    let mut left = until;
    loop {
        let heard = view::each(net, "eth_getTransactionReceipt", &view::hash_param(&tx), |_| false)?;
        let block = heard.iter().filter_map(|(_, got)| got.as_ref().ok()).find_map(|w| zikaron_anchor::tx::qty_u64(w, "blockNumber"));
        if let Some(block) = block {
            raise(net, block);
            return Ok(block);
        }
        if heard.iter().all(|(_, got)| got.is_err()) {
            return Err(view::none_said(&heard));
        }
        if left.is_zero() {
            return Err(not_reached(net, &zikaron::hexfmt::encode(&tx)));
        }
        let beat = BEAT.min(left);
        left = left.saturating_sub(beat);
        action::after_a_beat(zikaron_anchor::patience::waited(beat), || ());
    }
}

pub fn told(net: &Net, block: u64) -> R<Option<u64>> {
    let (eps, _) = node::serving(net.eps(), net.chain()).map_err(|t| said::fault_of(&t))?;
    let (head, _) = node::head_block(&eps, net.chain()).map_err(|t| said::fault_of(&t))?;
    if block > head.saturating_add(node::head_lag(net.chain())) {
        return Ok(None);
    }
    raise(net, block);
    Ok(Some(block))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_row_reads_back_and_one_of_another_shape_is_refused() {
        let rows = vec![Row { chain: 1, block: 51, time: 9 }, Row { chain: 10, block: u64::MAX >> 1, time: 9 }];
        assert_eq!(read(&written(&rows)), Ok(rows));
        for bad in [&b"{}"[..], br#"{"rows":[{"block":-1,"chain":1,"time":1}],"v":"chelek.store.read-floor/1"}"#, br#"{"rows":[],"v":"chelek.store.read-floor/2"}"#, b"["] {
            assert!(read(bad).is_err());
        }
        let r = Row { chain: 1, block: 51, time: 1_000 };
        assert_eq!([880, 1_120, 1_121, 879].map(|now| holds(&r, now)), [true, true, false, false], "a clock set back does not hold a row for ever");
    }
}
