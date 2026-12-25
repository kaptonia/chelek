use zikaron::json::Value;
use zikaron_anchor::{action, judge, node};

use crate::fault::Fault;
use crate::logs::Log;
use crate::nodes::{host_of, Net};
use crate::said::ONE_NODE;
use crate::view;
use crate::{seam, txs};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Event {
    pub address: [u8; 20],
    pub topics: Vec<[u8; 32]>,
    pub data: Vec<u8>,
}

impl Event {
    fn is(&self, l: &Log) -> bool {
        l.address == self.address && l.topics == self.topics && l.data == self.data
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Stands {
    pub to: [u8; 20],
    pub data: Vec<u8>,
    pub reads: Vec<u8>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Fact {
    pub tx: [u8; 32],
    pub events: Vec<Event>,
    pub views: Vec<Stands>,
}

#[derive(Debug)]
pub struct Final {
    chain: u64,
    at: u64,
    through: u64,
    txs: Vec<[u8; 32]>,
    made_in: Option<std::time::Instant>,
}

impl Final {
    pub fn chain(&self) -> u64 {
        self.chain
    }

    pub fn at(&self) -> u64 {
        self.at
    }

    pub fn through(&self) -> u64 {
        self.through
    }

    pub fn of(&self, tx: &[u8; 32]) -> bool {
        self.txs.contains(tx)
    }

    pub fn holds(&self) -> bool {
        self.made_in.is_some() && self.made_in == action::opened()
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum NotFinal {
    Waiting { chain: u64, block: u64, through: u64 },
    OneAnswer { chain: u64 },
    Differ { chain: u64, node: String },
    Unlike { chain: u64, tx: [u8; 32] },
    Unread(Fault),
}

impl NotFinal {
    pub fn name(&self) -> &'static str {
        match self {
            NotFinal::Waiting { .. } => "E_NOT_FINAL",
            NotFinal::OneAnswer { .. } => "E_ONE_NODE",
            NotFinal::Differ { .. } | NotFinal::Unlike { .. } => "E_CHAIN_DISAGREE",
            NotFinal::Unread(f) => crate::said::named(f).name,
        }
    }

    pub fn fault(&self) -> Fault {
        match self {
            NotFinal::Waiting { chain, block, through } => Fault::Unread(format!("not-final 链 {chain} 第 {block} 块尚未最终确认,现在到第 {through} 块")),
            NotFinal::OneAnswer { chain } => Fault::Unread(format!("{ONE_NODE} 链 {chain}")),
            NotFinal::Differ { chain, node } => Fault::Disagree(format!("disagree 链 {chain} 上 {node} 答得不同")),
            NotFinal::Unlike { chain, tx } => Fault::Disagree(format!("disagree 链 {chain} 的 {} 里没有与读数相符的事件", zikaron::hexfmt::encode(tx))),
            NotFinal::Unread(f) => f.clone(),
        }
    }
}

fn unknown(got: &Result<zikaron_anchor::wire::W, zikaron_anchor::rpc::Trouble>) -> bool {
    match got {
        Ok(_) => true,
        Err(t @ zikaron_anchor::rpc::Trouble::Node(_)) => !zikaron_anchor::said::says_rate_limited(t),
        Err(_) => false,
    }
}

const TAG: &str = "finalized";

pub fn height(net: &Net) -> Result<u64, NotFinal> {
    let params = Value::Arr(vec![Value::Str(TAG.into()), Value::Bool(false)]);
    let heard = view::each(net, seam::M_GET_BLOCK, &params, |_| false).map_err(NotFinal::Unread)?;
    let mut hosts: Vec<(String, u64)> = Vec::new();
    for (u, got) in &heard {
        let Some(n) = got.as_ref().ok().and_then(|w| zikaron_anchor::tx::qty_u64(w, "number")) else { continue };
        let host = format!("http://{}", host_of(u));
        match hosts.iter_mut().find(|(h, _)| *h == host) {
            Some((_, was)) => *was = (*was).min(n),
            None => hosts.push((host, n)),
        }
    }
    match (hosts.len(), judge::reached(&hosts)) {
        (0, _) => Err(NotFinal::Unread(if heard.iter().any(|(_, g)| unknown(g)) { Fault::Unread(format!("not-final 链 {} 的节点不认最终确认的高度", net.chain())) } else { view::none_said(&heard) })),
        (1, _) | (_, None) => Err(NotFinal::OneAnswer { chain: net.chain() }),
        (_, Some((_, h))) => Ok(h),
    }
}

pub fn stand(net: &Net, facts: &[Fact]) -> Result<Final, NotFinal> {
    let chain = net.chain();
    if facts.is_empty() || facts.iter().any(|f| f.events.is_empty()) {
        return Err(NotFinal::Unread(Fault::Usage("facts 没有点名立起事实的那一笔与它的事件".into())));
    }
    let through = height(net)?;
    let at = view::height(net).map_err(NotFinal::Unread)?;
    let asks: Vec<(&'static str, Value)> = facts.iter().flat_map(|f| &f.views).map(|v| (seam::M_CALL, Value::Arr(vec![view::call_value(None, &v.to, 0, &v.data), at.tag()]))).collect();
    if asks.len() > 1 {
        node::ask_ahead(net.eps(), chain, &|_, _, _| asks.clone());
    }
    for f in facts {
        for v in &f.views {
            if view::alike(net, &v.to, &v.data, at)? != v.reads {
                return Err(NotFinal::Unlike { chain, tx: f.tx });
            }
        }
        let r = match txs::receipt_on_hosts(net, &f.tx)? {
            Some(r) => r,
            None => return Err(NotFinal::Unread(Fault::Unread(format!("not-reached 链 {chain} 没有 {} 的回执", zikaron::hexfmt::encode(&f.tx))))),
        };
        if !r.ok || !f.events.iter().all(|e| r.logs.iter().any(|l| e.is(l))) {
            return Err(NotFinal::Unlike { chain, tx: f.tx });
        }
        if r.block > through {
            return Err(NotFinal::Waiting { chain, block: r.block, through });
        }
    }
    Ok(Final { chain, at: at.block(), through, txs: facts.iter().map(|f| f.tx).collect(), made_in: action::opened() })
}
