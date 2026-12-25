use crate::fault::{Fault, R};

impl Table {
    pub fn nodes(&self) -> Vec<crate::seam::NodeAt> {
        self.list.iter().map(crate::seam::NodeAt::new).collect()
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Table {
    pub list: Vec<String>,
    pub trace: Vec<(String, String)>,
    pub chain: std::sync::OnceLock<u64>,
    pub on: u64,
    pub facts: chelek_literals::constants::Facts,
    pub kin: Kin,
    pub indexes: Indexes,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Indexes {
    pub nodes: Vec<(u64, String)>,
    pub seeded: Vec<(u64, String)>,
}

impl Indexes {
    pub fn written(chain: u64, given: &[&str]) -> Indexes {
        let mut nodes: Vec<(u64, String)> = Vec::new();
        for g in given {
            let (c, url) = match g.split_once('=') {
                Some((c, u)) if c.trim().parse::<u64>().is_ok() => (c.trim().parse::<u64>().unwrap_or(chain), u.trim()),
                _ => (chain, g.trim()),
            };
            if c == chain && !url.is_empty() && !nodes.iter().any(|(_, u)| u == url) {
                nodes.push((c, url.to_string()));
            }
        }
        Indexes { nodes, seeded: Vec::new() }
    }

    pub fn preset(chain: u64) -> Indexes {
        let rows: Vec<(u64, String)> = crate::deploy::preset_indexes(chain).iter().map(|u| (chain, u.to_string())).collect();
        Indexes { nodes: rows.clone(), seeded: rows }
    }

    pub fn and(mut self, more: Indexes) -> Indexes {
        for n in more.nodes {
            if !self.nodes.contains(&n) {
                self.nodes.push(n);
            }
        }
        for n in more.seeded {
            if !self.seeded.contains(&n) {
                self.seeded.push(n);
            }
        }
        self
    }
}

type Find = dyn Fn(u64) -> Option<Table> + Send + Sync;

#[derive(Clone, Default)]
pub struct Kin(Option<std::sync::Arc<Find>>);

impl Kin {
    pub fn of(find: impl Fn(u64) -> Option<Table> + Send + Sync + 'static) -> Kin {
        Kin(Some(std::sync::Arc::new(find)))
    }

    pub fn on(&self, chain: u64) -> Option<Table> {
        self.0.as_ref().and_then(|f| f(chain))
    }
}

impl std::fmt::Debug for Kin {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(if self.0.is_some() { "Kin(home)" } else { "Kin(none)" })
    }
}

impl PartialEq for Kin {
    fn eq(&self, _other: &Kin) -> bool {
        true
    }
}

impl Eq for Kin {}

fn fresh(seen: &[String], key: &str) -> bool {
    !seen.iter().any(|x| x == key)
}

impl Table {
    pub fn new(on: u64, list: Vec<String>) -> R<Table> {
        if list.is_empty() {
            return Err(Fault::Usage(
                "端点表是空的:本 crate 不带出厂端点(契约 11),端点由你给".into(),
            ));
        }
        let mut seen: Vec<String> = Vec::new();
        let mut kept = Vec::new();
        for (i, e) in list.into_iter().enumerate() {
            crate::seam::node_at(i + 1, &e)?;
            let key = crate::endpoints::place_of(&e);
            if fresh(&seen, &key) {
                seen.push(key);
                kept.push(e);
            }
        }
        Ok(Table { list: kept, trace: Vec::new(), chain: std::sync::OnceLock::new(), on, facts: chelek_literals::constants::Facts::known(on), kin: Kin::default(), indexes: Indexes::preset(on) })
    }

    pub fn with_facts(self, facts: chelek_literals::constants::Facts) -> Table {
        Table { facts, ..self }
    }

    pub fn with_kin(self, kin: Kin) -> Table {
        Table { kin, ..self }
    }

    pub fn with_indexes(self, indexes: Indexes) -> Table {
        Table { indexes, ..self }
    }

    pub fn and_indexes(self, more: Indexes) -> Table {
        let indexes = self.indexes.clone().and(more);
        Table { indexes, ..self }
    }

    pub fn on_chain(&self, chain: u64) -> Option<Table> {
        if chain == self.on { Some(self.clone()) } else { self.kin.on(chain) }
    }

    pub fn len(&self) -> usize {
        self.list.len()
    }

    pub fn is_empty(&self) -> bool {
        self.list.is_empty()
    }
}

#[cfg(test)]
mod dedupe_tests {
    use super::*;

    #[test]
    fn same_endpoint_twice_is_one() {
        let t = Table::new(1, vec!["http://127.0.0.1:8545".into(), "http://127.0.0.1:8545".into()]).unwrap();
        assert_eq!(t.list, vec!["http://127.0.0.1:8545".to_string()]);
        let t = Table::new(1, vec!["http://Node.example".into(), "http://node.example:80/".into()]).unwrap();
        assert_eq!(t.list.len(), 1);
        let t = Table::new(1, vec!["http://127.0.0.1:8545".into(), "http://localhost:8545".into()]).unwrap();
        assert_eq!(t.list.len(), 2);
        let t = Table::new(1, vec!["http://[::1]:8545/rpc".into(), "HTTP://[0:0:0:0:0:0:0:1]:8545/rpc".into()]).unwrap();
        assert_eq!(t.list, vec!["http://[::1]:8545/rpc".to_string()], "an IPv6 literal in two spellings is one node");
        let t = Table::new(1, vec!["http://n.example/a".into(), "http://n.example/b".into()]).unwrap();
        assert_eq!(t.list.len(), 2, "another path is another node");
    }

    #[test]
    fn a_rest_row_is_a_node_and_one_service_is_one_row() {
        let lane = |b: &str| crate::rest::lane(b, 1);
        let t = Table::new(1, vec!["http://127.0.0.1:8545".into(), lane("https://api.etherscan.io/v2/api"), lane("https://API.etherscan.io/api")]).unwrap();
        assert_eq!(t.list, vec!["http://127.0.0.1:8545".to_string(), lane("https://api.etherscan.io/v2/api")], "one service, one row");
        let t = Table::new(1, vec![lane("https://api.etherscan.io/v2/api"), lane("https://eth.blockscout.com/api")]).unwrap();
        assert_eq!(t.list.len(), 2, "another service is another row");
        for (bad, word) in [("http://api.etherscan.io/v2/api", "scheme"), ("https://api.etherscan.io/v2/api?apikey=K3Y", "shape")] {
            let f = Table::new(1, vec![lane(bad)]).expect_err("a Base URL that does not read");
            assert_eq!((f.name(), f.detail().split(' ').next().unwrap_or("")), ("E_CHAIN_USAGE", word), "{bad}");
            assert!(!f.detail().contains("K3Y") && !f.detail().contains("/v2/api"), "{}", f.detail());
        }
    }
}
