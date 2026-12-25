use chelek_literals::constants::{self as k, Network, Slot};
pub use chelek_literals::standard::{Generation, Part, CURRENT, FIRST, GENERATIONS, SUCCESSION};

use crate::fault::{Fault, R};

pub fn block_ms(chain: u64) -> u64 {
    zikaron_anchor::deploy::block_ms(chain)
}

pub fn succession_from(chain: u64) -> Option<u64> {
    zikaron_anchor::book::from_block(chain)
}

pub fn preset(chain: u64) -> Option<Network> {
    k::network_of(chain)
}

pub fn preset_indexes(chain: u64) -> &'static [&'static str] {
    preset(chain).map_or(&[], |n| n.log_indexes)
}

pub fn standard_from(chain: u64) -> R<u64> {
    preset(chain).and_then(|n| n.first_block).and_then(|s| s.get().copied()).ok_or_else(|| Fault::Usage(format!("first-block 链 {chain} 的标准合约起块还没有填")))
}

pub fn gas_cap(chain: u64) -> u64 {
    preset(chain).map_or(k::TX_GAS_CAP, |n| n.gas_cap)
}

pub fn multicall3() -> Option<[u8; 20]> {
    let Slot::Fixed(at) = k::MULTICALL3 else { return None };
    chelek::hexfmt::decode(at)?.try_into().ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_snapshot_and_the_register_say_one_block_time_and_one_first_block_of_the_successor_register() {
        for n in k::PRESETS {
            assert_eq!(block_ms(n.chain_id), n.block_ms, "{}: victim: one told a node is far behind when it is not", n.name);
            assert_eq!(succession_from(n.chain_id), Some(n.succession_first_block), "{}", n.name);
            assert_eq!(gas_cap(n.chain_id), n.gas_cap);
        }
        assert_eq!(multicall3().map(|a| a[0]), Some(0xca));
        assert_eq!((gas_cap(31_337), standard_from(31_337).is_err()), (k::TX_GAS_CAP, true), "a chain added by hand");
    }
}
