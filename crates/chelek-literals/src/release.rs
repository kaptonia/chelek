use crate::constants::{Network, Slot, PRESETS};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Gap {
    pub cell: String,
    pub born_in: &'static str,
    pub why: &'static str,
}

pub const NODES_NEEDED: usize = 3;

pub const ONE_SEQUENCER: [u64; 4] = [10, 8453, 11_155_420, 84_532];

type Open = (&'static str, &'static str);

const NO_ROW: Open = ("this table", "the chain has no cell for it");

fn number(cell: Option<&Slot<u64>>) -> Option<Open> {
    match cell {
        Some(Slot::Fixed(n)) if *n > 0 => None,
        Some(Slot::Undetermined { born_in, why }) => Some((born_in, why)),
        _ => Some(NO_ROW),
    }
}

fn first_block(n: &Network) -> Option<Open> {
    if n.kind.trades() { number(n.first_block.as_ref()) } else { None }
}

fn operator(node: &str) -> Option<&str> {
    let host = node.strip_prefix("https://")?.split(['/', ':', '?', '#']).next()?;
    let mut dots = host.rmatch_indices('.');
    dots.next()?;
    Some(dots.next().map_or(host, |(at, _)| &host[at + 1..]))
}

fn nodes(n: &Network) -> Option<Open> {
    let mut operators: Vec<&str> = n.factory.iter().filter_map(|e| operator(e)).collect();
    operators.sort_unstable();
    operators.dedup();
    (operators.len() < NODES_NEEDED).then_some(("a preset node chosen and read against the chain", "fewer than three nodes of three operators"))
}

fn tokens(n: &Network) -> Option<Open> {
    let priced = !n.kind.trades() || n.usdc().is_some();
    (n.tokens.is_empty() || !priced).then_some(("the token table", "no USDC of the chain itself"))
}

fn forced_inclusion(n: &Network) -> Option<Open> {
    if ONE_SEQUENCER.contains(&n.chain_id) { number(n.forced_inclusion_secs.as_ref()) } else { None }
}

type Cell = (&'static str, fn(&Network) -> Option<Open>);

pub const CELLS: [Cell; 4] = [("FIRST_BLOCK", first_block), ("NODES", nodes), ("TOKENS", tokens), ("FORCED_INCLUSION_SECS", forced_inclusion)];

pub fn gaps(table: &[Network]) -> Vec<Gap> {
    CELLS.iter().flat_map(|(cell, open)| table.iter().filter_map(move |n| open(n).map(|(born_in, why)| Gap { cell: format!("{cell}.{}", n.name), born_in, why }))).collect()
}

pub fn may_ship() -> Result<(), Vec<Gap>> {
    let open = gaps(&PRESETS);
    if open.is_empty() { Ok(()) } else { Err(open) }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::constants::NETWORK_ARBITRUM;

    fn filled() -> Vec<Network> {
        PRESETS
            .into_iter()
            .map(|n| Network {
                first_block: n.first_block.map(|_| Slot::Fixed(160_000_000)),
                forced_inclusion_secs: n.forced_inclusion_secs.map(|_| Slot::Fixed(43_200)),
                ..n
            })
            .collect()
    }

    fn cells(table: &[Network]) -> Vec<String> {
        gaps(table).into_iter().map(|g| g.cell).collect()
    }

    #[test]
    fn a_table_with_every_cell_filled_may_ship() {
        assert_eq!(gaps(&filled()), Vec::new());
    }

    #[test]
    fn each_cell_left_open_stops_the_package_and_is_named() {
        let mut want: Vec<String> = Vec::new();
        for chain in PRESETS.iter().filter(|n| n.kind.trades()) {
            for cell in [None, Some(Slot::Fixed(0)), Some(Slot::Undetermined { born_in: "later", why: "none" })] {
                let table: Vec<Network> = filled().into_iter().map(|n| if n.chain_id == chain.chain_id { Network { first_block: cell, ..n } } else { n }).collect();
                assert_eq!(cells(&table), [format!("FIRST_BLOCK.{}", chain.name)], "victim: a holder whose companies on {} are read from no block at all", chain.name);
            }
            want.push(chain.name.to_string());
        }
        assert_eq!(want.len(), 6);
        for chain in ONE_SEQUENCER {
            for cell in [None, Some(Slot::Undetermined { born_in: "later", why: "none" })] {
                let table: Vec<Network> = filled().into_iter().map(|n| if n.chain_id == chain { Network { forced_inclusion_secs: cell, ..n } } else { n }).collect();
                assert_eq!(cells(&table).len(), 1, "victim: founders on {chain} not told that an objection may land too late");
            }
        }
        for chain in PRESETS {
            let less: &'static [&'static str] = &["https://a.one.example", "https://b.one.example", "https://two.org"];
            for (factory, open) in [(&chain.factory[..2], true), (less, true), (&["http://a.x", "https://b.y", "https://c.z"][..], true)] {
                let table: Vec<Network> = filled().into_iter().map(|n| if n.chain_id == chain.chain_id { Network { factory, ..n } } else { n }).collect();
                assert_eq!(!gaps(&table).is_empty(), open, "victim: one whose chain {} is read from one operator: {factory:?}", chain.name);
            }
            let table: Vec<Network> = filled().into_iter().map(|n| if n.chain_id == chain.chain_id { Network { tokens: &[], ..n } } else { n }).collect();
            assert_eq!(cells(&table), [format!("TOKENS.{}", chain.name)]);
        }
        assert!(NETWORK_ARBITRUM.first_block.is_none(), "a wallet chain has no company and no first block");
    }

    #[test]
    fn this_table_is_not_yet_one_to_ship_and_says_which_cells() {
        let open = may_ship().expect_err("no contract stands on any chain yet");
        let named: Vec<&str> = open.iter().map(|g| g.cell.as_str()).collect();
        let want: Vec<String> = ["mainnet", "sepolia", "op-sepolia", "op-mainnet", "base", "base-sepolia"].iter().map(|c| format!("FIRST_BLOCK.{c}")).collect();
        assert_eq!(named, want);
    }
}
