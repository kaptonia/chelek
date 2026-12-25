use std::collections::BTreeSet;
use std::sync::Mutex;

use zikaron::json::Value;
use zikaron_anchor::node;

use crate::deploy;
use crate::fault::{Fault, R};
use crate::nodes::Net;
use crate::view::{self, alone, At, Revert, Said};

pub const CHUNK: usize = 100;
pub const AGGREGATE3: [u8; 4] = [0x82, 0xad, 0x56, 0xcb];

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Ask {
    pub to: [u8; 20],
    pub data: Vec<u8>,
    pub gas: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Piece {
    pub to: [u8; 20],
    pub may_fail: bool,
    pub data: Vec<u8>,
}

fn word(n: usize) -> [u8; 32] {
    let mut w = [0u8; 32];
    w[24..].copy_from_slice(&(n as u64).to_be_bytes());
    w
}

pub fn aggregate3(pieces: &[Piece]) -> Vec<u8> {
    let mut heads: Vec<u8> = Vec::new();
    let mut tails: Vec<u8> = Vec::new();
    for p in pieces {
        heads.extend_from_slice(&word(pieces.len() * 32 + tails.len()));
        let mut to = [0u8; 32];
        to[12..].copy_from_slice(&p.to);
        tails.extend_from_slice(&to);
        tails.extend_from_slice(&word(usize::from(p.may_fail)));
        tails.extend_from_slice(&word(96));
        tails.extend_from_slice(&word(p.data.len()));
        tails.extend_from_slice(&p.data);
        tails.resize(tails.len().next_multiple_of(32), 0);
    }
    [&AGGREGATE3[..], &word(32), &word(pieces.len()), &heads, &tails].concat()
}

fn size(b: &[u8], at: usize) -> Option<usize> {
    let w = b.get(at..at.checked_add(32)?)?;
    if w[..24].iter().any(|x| *x != 0) {
        return None;
    }
    usize::try_from(u64::from_be_bytes(w[24..].try_into().ok()?)).ok()
}

fn bytes_at(b: &[u8], at: usize) -> Option<Vec<u8>> {
    let start = at.checked_add(32)?;
    Some(b.get(start..start.checked_add(size(b, at)?)?)?.to_vec())
}

fn rows(b: &[u8], start: usize) -> Option<(usize, usize)> {
    let at = start.checked_add(size(b, start)?)?;
    let n = size(b, at)?;
    let heads = at.checked_add(32)?;
    (n <= b.len().checked_sub(heads)? / 32).then_some((heads, n))
}

pub fn results(b: &[u8]) -> Option<Vec<(bool, Vec<u8>)>> {
    let (heads, n) = rows(b, 0)?;
    (0..n)
        .map(|i| {
            let at = heads.checked_add(size(b, heads + i * 32)?)?;
            let ok = match size(b, at)? {
                0 => false,
                1 => true,
                _ => return None,
            };
            Some((ok, bytes_at(b, at.checked_add(size(b, at.checked_add(32)?)?)?)?))
        })
        .collect()
}

pub fn pieces(data: &[u8]) -> Option<Vec<Piece>> {
    let b = data.strip_prefix(&AGGREGATE3[..])?;
    let (heads, n) = rows(b, 0)?;
    (0..n)
        .map(|i| {
            let at = heads.checked_add(size(b, heads + i * 32)?)?;
            let to = b.get(at..at.checked_add(32)?)?;
            if to[..12].iter().any(|x| *x != 0) {
                return None;
            }
            let may_fail = size(b, at.checked_add(32)?)? == 1;
            Some(Piece { to: to[12..].try_into().ok()?, may_fail, data: bytes_at(b, at.checked_add(size(b, at.checked_add(64)?)?)?)? })
        })
        .collect()
}

pub fn chunks(asks: &[Ask], cap: u64) -> Vec<Vec<usize>> {
    chunks_of(asks, cap, CHUNK)
}

fn chunks_of(asks: &[Ask], cap: u64, most: usize) -> Vec<Vec<usize>> {
    let mut out: Vec<Vec<usize>> = Vec::new();
    let mut gas = 0u64;
    for (i, a) in asks.iter().enumerate() {
        let fits = out.last().is_some_and(|c| c.len() < most) && gas.saturating_add(a.gas) <= cap;
        if !fits {
            out.push(Vec::new());
            gas = 0;
        }
        gas = gas.saturating_add(a.gas);
        if let Some(c) = out.last_mut() {
            c.push(i);
        }
    }
    out
}

static THERE: Mutex<BTreeSet<(u64, String)>> = Mutex::new(BTreeSet::new());

fn gathers(net: &Net, at: At) -> R<Option<[u8; 20]>> {
    let Some(mc) = deploy::multicall3() else { return Ok(None) };
    let key = (net.chain(), net.urls().iter().map(|u| u.place()).collect::<Vec<_>>().join(" "));
    if THERE.lock().unwrap_or_else(|e| e.into_inner()).contains(&key) {
        return Ok(Some(mc));
    }
    match view::code(net, &mc, at) {
        Said::Yes(..) => {
            THERE.lock().unwrap_or_else(|e| e.into_inner()).insert(key);
            Ok(Some(mc))
        }
        Said::One(_) => Ok(Some(mc)),
        Said::No(..) => Ok(None),
        Said::Unread(f) => Err(f),
    }
}

fn asked(to: &[u8; 20], data: &[u8], at: At) -> (&'static str, Value) {
    ("eth_call", Value::Arr(vec![view::call_value(None, to, 0, data), at.tag()]))
}

fn splits(f: &Fault) -> bool {
    match f {
        Fault::Transport(d) => d.contains("TIMEOUT") || d.contains("node-timeout"),
        Fault::Usage(_) | Fault::WrongChain(_) => false,
        _ => true,
    }
}

pub type Got = Said<Vec<u8>, Revert>;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct After {
    pub led: bool,
    pub rows: Vec<Got>,
}

pub fn read(net: &Net, asks: &[Ask], at: At) -> R<Vec<Got>> {
    at.on(net)?;
    if asks.is_empty() {
        return Ok(Vec::new());
    }
    let mc = gathers(net, at)?;
    led(net, mc, &[], asks, at).map(|a| a.rows)
}

pub fn read_after(net: &Net, first: &[Ask], asks: &[Ask], at: At) -> R<After> {
    at.on(net)?;
    let mc = gathers(net, at)?;
    let first = if mc.is_none() { &[] } else { first };
    led(net, mc, first, asks, at).map(|a| After { led: a.led && !first.is_empty(), ..a })
}

fn led(net: &Net, mc: Option<[u8; 20]>, first: &[Ask], asks: &[Ask], at: At) -> R<After> {
    if asks.is_empty() {
        return Ok(After { led: true, rows: Vec::new() });
    }
    let cap = deploy::gas_cap(net.chain()).saturating_sub(first.iter().map(|a| a.gas).sum());
    let batches: Vec<Vec<usize>> = if mc.is_some() { chunks_of(asks, cap, CHUNK.saturating_sub(first.len()).max(1)) } else { (0..asks.len()).map(|i| vec![i]).collect() };
    let piece = |a: &Ask| Piece { to: a.to, may_fail: true, data: a.data.clone() };
    let whole = |idx: &[usize]| -> ([u8; 20], Vec<u8>) {
        match (mc, idx) {
            (_, [i]) if first.is_empty() => (asks[*i].to, asks[*i].data.clone()),
            (Some(mc), _) => (mc, aggregate3(&first.iter().map(piece).chain(idx.iter().map(|i| piece(&asks[*i]))).collect::<Vec<_>>())),
            (None, _) => ([0; 20], Vec::new()),
        }
    };
    let mut led = true;
    let mut ahead: Vec<(&'static str, Value)> = batches.iter().map(|b| whole(b)).map(|(to, data)| asked(&to, &data, at)).collect();
    if ahead.len() == 1 {
        ahead.push(("eth_getBlockByNumber", Value::Arr(vec![at.tag(), Value::Bool(false)])));
    }
    node::ask_ahead(net.eps(), net.chain(), &|_, _, _| ahead.clone());
    let mut out: Vec<Option<Got>> = asks.iter().map(|_| None).collect();
    let mut left: Vec<Vec<usize>> = batches.into_iter().rev().collect();
    while let Some(idx) = left.pop() {
        let (to, data) = whole(&idx);
        let got = view::call(net, &to, &data, at);
        if let ([i], true) = (idx.as_slice(), first.is_empty()) {
            out[*i] = Some(got);
            continue;
        }
        let mut behind = |b: &[u8]| -> Option<Vec<(bool, Vec<u8>)>> {
            let mut all = results(b).filter(|r| r.len() == first.len() + idx.len())?;
            let rest = all.split_off(first.len());
            led &= all.iter().all(|(ok, _)| *ok);
            Some(rest)
        };
        let each = match &got {
            Said::Yes(b, two) => behind(b).map(|r| r.into_iter().map(|(ok, data)| if ok { Said::Yes(data, *two) } else { Said::No(Revert { data, said: String::new() }, *two) }).collect::<Vec<Got>>()),
            Said::One(b) => behind(b).map(|r| r.into_iter().map(|(ok, data)| if ok { Said::One(data) } else { Said::Unread(alone("这一读会被拒")) }).collect()),
            Said::No(..) | Said::Unread(_) => None,
        };
        match each {
            Some(rows) => {
                for (i, r) in idx.iter().zip(rows) {
                    out[*i] = Some(r);
                }
            }
            None if matches!(&got, Said::Unread(f) if !splits(f)) => {
                let Said::Unread(f) = got else { continue };
                for i in idx {
                    out[i] = Some(Said::Unread(f.clone()));
                }
            }
            None if idx.len() == 1 => out[idx[0]] = Some(Said::Unread(alone("这一读没有答成"))),
            None => {
                let (a, b) = idx.split_at(idx.len() / 2);
                left.push(b.to_vec());
                left.push(a.to_vec());
            }
        }
    }
    Ok(After { led, rows: out.into_iter().map(|x| x.unwrap_or_else(|| Said::Unread(Fault::Unread("single 这一读没有轮到".into())))).collect() })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_calls_of_a_batch_go_out_and_come_back() {
        let p = vec![Piece { to: [1; 20], may_fail: true, data: vec![1, 2, 3] }, Piece { to: [2; 20], may_fail: false, data: Vec::new() }, Piece { to: [3; 20], may_fail: true, data: vec![9; 64] }];
        let b = aggregate3(&p);
        assert_eq!(b.len() % 32, 4);
        assert_eq!(pieces(&b), Some(p));
        assert_eq!(pieces(&aggregate3(&[])), Some(Vec::new()));
        for cut in [4, 36, 68, b.len() - 1] {
            assert_eq!(pieces(&b[..cut]), None, "cut at {cut}");
        }
        let mut wild = b.clone();
        wild[4 + 32 + 24..4 + 64].copy_from_slice(&u64::MAX.to_be_bytes());
        assert_eq!(pieces(&wild), None, "victim: one whose app stops on a node's answer that claims more rows than it has");
        assert_eq!(chelek::cryptox::keccak256(b"aggregate3((address,bool,bytes)[])")[..4], AGGREGATE3);
    }

    #[test]
    fn a_batch_is_a_hundred_calls_and_within_the_gas_of_one_transaction() {
        let a = |gas| Ask { to: [0; 20], data: Vec::new(), gas };
        let cap = 16_777_216;
        let n = |v: Vec<Vec<usize>>| v.iter().map(Vec::len).collect::<Vec<_>>();
        assert_eq!(n(chunks(&vec![a(1); 201], cap)), [100, 100, 1]);
        assert_eq!(n(chunks(&[a(cap), a(1), a(cap - 1), a(cap + 5), a(1)], cap)), [1, 2, 1, 1], "one over the line by itself is asked alone");
        assert_eq!(n(chunks(&[], cap)), Vec::<usize>::new());
    }
}
