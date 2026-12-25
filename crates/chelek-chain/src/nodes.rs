use std::sync::OnceLock;

use chelek_seal::ground::{Chain, Ground};
use zikaron_anchor::node::{self, Endpoint, IndexTable, NodeAddr};

use crate::deploy;
use crate::fault::{Fault, R};
use crate::table::Table;

pub const PRODUCT: &str = "CHELEK";
pub const TIMEOUT_SECS_VAR: &str = "CHELEK_TIMEOUT_SECS";
pub const TIMEOUT_MS_VAR: &str = "CHELEK_TIMEOUT_MS";
pub const MAX_ANSWER_VAR: &str = "CHELEK_MAX_ANSWER_BYTES";

pub const BLOCK_FACTS: [&str; 3] = ["baseFeePerGas", "number", "timestamp"];
pub const TX_FACTS: [&str; 5] = ["blockNumber", "from", "input", "to", "value"];

static WIRED: OnceLock<R<()>> = OnceLock::new();

pub fn wire() -> R<()> {
    WIRED.get_or_init(wire_once).clone()
}

fn wire_once() -> R<()> {
    let refused = |what: &str| Fault::Usage(format!("wiring {what} 已由别处登记过,本家的没有收下"));
    if !zikaron_net::host_is(zikaron_net::Host { user_agent: PRODUCT, timeout_secs: TIMEOUT_SECS_VAR, timeout_ms: TIMEOUT_MS_VAR, max_answer_bytes: MAX_ANSWER_VAR }) {
        return Err(refused("host"));
    }
    zikaron_net::follow_the_system();
    node::say_layers(|layer, at, said| format!("{} {at}: {said}", layer.code()));
    if !crate::ask::watch() {
        return Err(refused("asks"));
    }
    let facts = zikaron_anchor::judge::FactTables { block: &BLOCK_FACTS, fee_history: &[], tx: &TX_FACTS, receipt: &[], receipt_maybe: &[] };
    if !zikaron_anchor::judge::compare_by(facts) {
        return Err(refused("facts"));
    }
    zikaron_anchor::action::take_asks_cap(zikaron_anchor::action::ASKS_DEFAULT);
    Ok(())
}

pub use zikaron_anchor::node::read_index_table_by_default;

pub(crate) fn indexes_of(nets: &[Net]) -> IndexTable {
    IndexTable { nodes: nets.iter().flat_map(|n| n.indexes.iter().map(|u| (n.chain, u.clone()))).collect(), seeded: Vec::new() }
}

pub fn take_log_asks(n: Option<u64>) {
    zikaron_anchor::action::take_asks_cap(n.unwrap_or(zikaron_anchor::action::ASKS_DEFAULT));
}

#[derive(Clone, PartialEq, Eq)]
pub struct Net {
    chain: u64,
    eps: Vec<Endpoint>,
    indexes: Vec<String>,
    from: Option<u64>,
}

impl std::fmt::Debug for Net {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let said: Vec<String> = self.eps.iter().map(|e| e.url.said()).collect();
        f.debug_struct("Net").field("chain", &self.chain).field("nodes", &said).field("indexes", &self.indexes.len()).field("from", &self.from).finish()
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Indexed(Net);

impl std::ops::Deref for Indexed {
    type Target = Net;
    fn deref(&self) -> &Net {
        &self.0
    }
}

impl Net {
    pub fn new(chain: u64, nodes: &[String], indexes: &[String], from: Option<u64>) -> R<Net> {
        let mut eps: Vec<Endpoint> = Vec::new();
        for (i, written) in nodes.iter().enumerate() {
            crate::seam::node_at(i + 1, written)?;
            let e = Endpoint::at(chain, NodeAddr::new(written.clone()));
            if !eps.iter().any(|x| x.url.place() == e.url.place()) {
                eps.push(e);
            }
        }
        if eps.is_empty() {
            return Err(Fault::Usage(format!("no-endpoint 链 {chain} 没有一台节点")));
        }
        let mut kept: Vec<String> = Vec::new();
        for (i, written) in indexes.iter().enumerate() {
            crate::seam::node_at(i + 1, written)?;
            if !kept.contains(written) {
                kept.push(written.clone());
            }
        }
        Ok(Net { chain, eps, indexes: kept, from: from.filter(|n| *n > 0) })
    }

    pub fn of(c: &Chain, rest: &[String]) -> R<Net> {
        let nodes: Vec<String> = c.nodes.iter().cloned().chain(rest.iter().map(|b| NodeAddr::rest(b, c.chain_id).for_transport().to_string())).collect();
        let indexes: Vec<String> = c.log_indexes.iter().filter(|u| log_index_in_use(c, u)).cloned().collect();
        Net::new(c.chain_id, &nodes, &indexes, Some(c.from_block))
    }

    pub fn of_table(t: &Table) -> R<Net> {
        let on: Vec<String> = t.indexes.nodes.iter().filter(|(c, _)| *c == t.on).map(|(_, u)| u.clone()).collect();
        Net::new(t.on, &t.list, &on, None)
    }

    pub fn chain(&self) -> u64 {
        self.chain
    }

    pub fn has_index(&self) -> Option<Indexed> {
        (!self.indexes.is_empty()).then(|| Indexed(self.clone()))
    }

    pub fn standard_from(&self) -> R<u64> {
        self.from.map_or_else(|| deploy::standard_from(self.chain), Ok)
    }

    pub fn hosts(&self) -> usize {
        let mut hosts: Vec<String> = self.eps.iter().map(|e| host_of(e.url.for_transport())).collect();
        hosts.sort();
        hosts.dedup();
        hosts.len()
    }

    pub(crate) fn eps(&self) -> &[Endpoint] {
        &self.eps
    }

    pub(crate) fn urls(&self) -> Vec<NodeAddr> {
        self.eps.iter().map(|e| e.url.clone()).collect()
    }
}

pub(crate) fn host_of(url: &str) -> String {
    let base = zikaron_anchor::rest::of_lane(url).map_or(url, |(base, _)| base);
    zikaron_net::parse(base).map_or_else(|| base.to_ascii_lowercase(), |t| t.host.to_ascii_lowercase())
}

pub fn public(url: &str) -> bool {
    zikaron_net::parse(url).is_some_and(|t| !zikaron_net::is_loopback(&t.host) && !zikaron_net::is_local(&t.host))
}

pub fn log_index_in_use(c: &Chain, url: &str) -> bool {
    let preset = c.log_indexes_seeded.iter().any(|s| s == url) || deploy::preset_indexes(c.chain_id).contains(&url);
    !preset || c.nodes.iter().any(|u| public(u))
}

pub fn log_indexes_of(g: &Ground) -> Vec<(u64, String)> {
    let mut out: Vec<(u64, String)> = Vec::new();
    for c in g.all() {
        for u in &c.log_indexes {
            if log_index_in_use(c, u) && zikaron_net::parse(u).is_some() && !out.iter().any(|(x, y)| *x == c.chain_id && y == u) {
                out.push((c.chain_id, u.clone()));
            }
        }
    }
    out
}

pub fn index_table(g: &Ground) -> IndexTable {
    IndexTable { nodes: log_indexes_of(g), seeded: Vec::new() }
}

fn nodes_of(g: &Ground, chain: u64) -> Vec<Endpoint> {
    let mut out: Vec<Endpoint> = g.of(chain).map(|c| c.specs().iter().filter_map(|spec| Endpoint::parse(spec)).collect()).unwrap_or_default();
    out.extend(g.rest_asked(chain).iter().map(|b| Endpoint { chain, url: NodeAddr::rest(b, chain) }));
    out
}

pub fn written_of(g: &Ground, chain: u64) -> Vec<String> {
    nodes_of(g, chain).into_iter().map(|e| e.url.for_transport().to_string()).collect()
}

pub fn settings_nodes(g: &Ground) -> Vec<Endpoint> {
    take_log_asks(g.log_asks);
    let mut out: Vec<Endpoint> = g.endpoints().iter().filter_map(|spec| Endpoint::parse(spec)).collect();
    for chain in g.chains() {
        out.extend(g.rest_asked(chain).iter().map(|b| Endpoint { chain, url: NodeAddr::rest(b, chain) }));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use chelek_seal::ground::Standing;

    fn chain(nodes: &[&str], indexes: &[&str]) -> Chain {
        Chain { nodes: nodes.iter().map(|s| s.to_string()).collect(), log_indexes: indexes.iter().map(|s| s.to_string()).collect(), ..Chain::new(10, Standing::Write, [1; 20], 7) }
    }

    #[test]
    fn a_preset_log_index_is_asked_only_beside_a_public_node_and_one_added_by_hand_always() {
        let preset = deploy::preset_indexes(10)[0];
        let own = "http://127.0.0.1:9/logs";
        for (nodes, want) in [(&["https://mainnet.optimism.io"][..], vec![preset, own]), (&["http://127.0.0.1:8545", "http://192.168.1.4:8545"], vec![own])] {
            let c = chain(nodes, &[preset, own]);
            let net = Net::of(&c, &[]).expect("a net");
            assert_eq!(net.indexes, want, "victim: one who keeps their own node so as to tell nobody what they read, and whose addresses go to a service all the same");
            let g = Ground { list: vec![c], ..Ground::default() };
            assert_eq!(index_table(&g).nodes.into_iter().map(|(_, u)| u).collect::<Vec<_>>(), want);
            assert!(index_table(&g).seeded.is_empty());
        }
        assert!(Net::of(&chain(&["https://mainnet.optimism.io"], &[]), &[]).expect("a net").has_index().is_none(), "one the person took away is not put back");
    }

    #[test]
    fn a_net_counts_hosts_and_shows_no_key() {
        let written: Vec<String> = ["https://n.example/v3/S3CRET", "https://n.example/v3/OTHER", "https://m.example"].map(String::from).to_vec();
        let net = Net::new(1, &written, &[], None).expect("a net");
        assert_eq!((net.eps().len(), net.hosts()), (3, 2));
        assert!(!format!("{net:?}").contains("S3CRET"));
        assert!(net.standard_from().is_err(), "victim: one whose first read starts at block zero of a chain nobody measured");
        assert_eq!(Net::new(1, &written, &[], Some(5)).expect("a net").standard_from(), Ok(5));
        assert!(Net::new(1, &[], &[], None).is_err() && Net::new(1, &["ftp://x".into()], &[], None).is_err());
    }
}
