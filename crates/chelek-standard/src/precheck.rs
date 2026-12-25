use chelek_chain as a2;
use chelek_chain::endpoints::Table;
use chelek_chain::transport::Transport;
use chelek_literals::u256::U256;

use crate::chain;
use crate::fault::{Fault, R};

pub const GATE_SIG: &str = "sig";
pub const GATE_CALLER: &str = "caller";
pub const GATE_FUNDS: &str = "funds";
pub const GATE_ALLOWANCE: &str = "allowance";
pub const GATE_WINDOW: &str = "window";
pub const GATE_PRICE: &str = "price";
pub const GATE_CURRENT: &str = "current";

pub fn funds<T: Transport>(t: &T, table: &Table, token: &str, who: &str, need: &[u8; 32]) -> R<[u8; 32]> {
    let got = chain::erc20_balance(t, table, token, who)?.value;
    if got < *need {
        let word = |v: &[u8; 32]| U256::from_be(v).to_dec();
        return Err(Fault::Precheck { gate: GATE_FUNDS, why: format!("{who} 上有 {},这一笔要 {}", word(&got), word(need)) });
    }
    Ok(got)
}

pub fn chain_now<T: Transport>(t: &T, table: &Table) -> R<u64> {
    Ok(a2::clock::now(t, table)?.0.timestamp)
}
