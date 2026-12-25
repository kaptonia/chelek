use chelek_literals::constants::{self as k, Network};

use crate::deploy::{Deployment, Kind};
use crate::lang::Key;

pub const DEPLOYMENTS: [Deployment; 6] = [
    of_preset(k::NETWORK_OP, Kind::Wizard, Key::ChainOpMainnet, STANDARD_REGISTRY, 157_735_914),
    of_preset(k::NETWORK_MAINNET, Kind::Preset, Key::DeployMainnet, STANDARD_REGISTRY, 26_087_229),
    of_preset(k::NETWORK_BASE, Kind::Preset, Key::ChainBase, STANDARD_REGISTRY, 52_140_621),
    of_preset(k::NETWORK_OP_SEPOLIA, Kind::TestOnly, Key::SetChainOpSepolia, STANDARD_REGISTRY, 52_436_763),
    of_preset(k::NETWORK_SEPOLIA, Kind::TestOnly, Key::SetChainSepolia, "0xC29410B882c4C3b77e33659d2f06ac563e7B08a3", 11_715_660),
    of_preset(k::NETWORK_BASE_SEPOLIA, Kind::TestOnly, Key::SetChainBaseSepolia, STANDARD_REGISTRY, 74_004_532),
];

pub const STANDARD_REGISTRY: &str = "0x36Ea8A857a5FE813429d4D9947000C644A88809A";

pub type DeployOwn = ();

const fn of_preset(n: Network, kind: Kind, label: Key, registry: &'static str, from_block: u64) -> Deployment {
    Deployment { name: n.name, label, kind, chain_id: n.chain_id, registry, from_block, nodes: n.factory, log_indexes: n.log_indexes, own: () }
}

pub const DEPLOY_DEFAULT: &str = k::NETWORK_OP.name;

pub const DEPLOY_CODE_HASH: &str = "0xfa97a1d9b22fab2b52f4e27c9a965b32734c40001b565ab365d05c887118f57d";

pub fn standard_logic() -> [u8; 20] {
    chelek_literals::standard::CURRENT.company.at
}

fn preset_kept(c: &chelek_seal::ground::Chain) -> &'static [&'static str] {
    if c.registry != standard_logic() {
        return &[];
    }
    k::network_of(c.chain_id).map_or(&[], |n| n.log_indexes)
}

pub fn seed_log_indexes(c: &mut chelek_seal::ground::Chain) -> bool {
    if !c.nodes.iter().any(|u| chelek_chain::nodes::public(u)) {
        return false;
    }
    let mut changed = false;
    for u in preset_kept(c) {
        if c.log_indexes_seeded.iter().any(|x| x == u) {
            continue;
        }
        if !c.log_indexes.iter().any(|x| x == u) {
            c.log_indexes.push(u.to_string());
        }
        c.log_indexes_seeded.push(u.to_string());
        changed = true;
    }
    changed
}

pub fn same_index(chain: u64, a: &str, b: &str) -> bool {
    let at = |u: &str| crate::chainx::typed(&format!("{chain}={u}")).ok().map(|x| x.url.for_transport().trim_end_matches('/').to_string());
    a == b || at(a).is_some_and(|x| at(b) == Some(x))
}

pub fn index_offered(c: &mut chelek_seal::ground::Chain, taken: &[&str]) {
    for u in preset_kept(c) {
        let mut held = false;
        for i in 0..c.log_indexes.len() {
            if same_index(c.chain_id, &c.log_indexes[i], u) {
                c.log_indexes[i] = u.to_string();
                held = true;
            }
        }
        if (held || taken.contains(u)) && !c.log_indexes_seeded.iter().any(|x| x == u) {
            c.log_indexes_seeded.push(u.to_string());
        }
    }
}
