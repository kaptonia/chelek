#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Fun {
    pub name: &'static str,
    pub sig: &'static str,
}

impl Fun {
    pub fn selector(&self) -> [u8; 4] {
        let h = chelek::seam::keccak256(self.sig.as_bytes());
        [h[0], h[1], h[2], h[3]]
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Ev {
    pub name: &'static str,
    pub sig: &'static str,
    pub indexed: &'static [bool],
}

impl Ev {
    pub fn topic0(&self) -> [u8; 32] {
        chelek::seam::keccak256(self.sig.as_bytes())
    }
    pub fn topics(&self) -> usize {
        self.indexed.iter().filter(|x| **x).count()
    }
}

include!(concat!(env!("OUT_DIR"), "/abi_gen.rs"));

pub const FOUNDED: Ev = company::EV_FOUNDED;
pub const WITHDRAWN: Ev = company::EV_WITHDRAWN;

pub fn event_by_topic(t0: &[u8; 32]) -> Option<Ev> {
    EVENTS.iter().copied().find(|e| &e.topic0() == t0)
}

pub fn error_by_selector(sel: &[u8; 4]) -> Option<&'static str> {
    chelek_literals::contract::sig_of(sel)
}

pub const ERC20_BALANCE_OF: Fun = Fun { name: "balanceOf", sig: src_abi::IERC20_BALANCE_OF };
pub const ERC20_DECIMALS: Fun = Fun { name: "decimals", sig: src_abi::I_PRICE_FEED_DECIMALS };
pub const ERC20_TRANSFER: Fun = Fun { name: "transfer", sig: src_abi::IERC20_TRANSFER };
pub const ERC20_APPROVE: Fun = Fun { name: "approve", sig: src_abi::IERC20_APPROVE };
pub const FEED_DECIMALS: Fun = Fun { name: "decimals", sig: src_abi::I_PRICE_FEED_DECIMALS };
pub const FEED_LATEST_ROUND: Fun = Fun { name: "latestRoundData", sig: src_abi::I_PRICE_FEED_LATEST_ROUND_DATA };

pub const ERC20_ALLOWANCE: Fun = Fun { name: "allowance", sig: "allowance(address,address)" };
pub const ERC20_PAUSED: Fun = Fun { name: "paused", sig: "paused()" };
pub const ERC20_TRANSFER_EV: Ev = Ev { name: "Transfer", sig: "Transfer(address,address,uint256)", indexed: &[true, true, false] };
pub const ERC20_PERMIT: Fun = Fun { name: "permit", sig: "permit(address,address,uint256,uint256,uint8,bytes32,bytes32)" };
pub const ERC20_NONCES: Fun = Fun { name: "nonces", sig: "nonces(address)" };
pub const ERC20_DOMAIN_SEPARATOR: Fun = Fun { name: "DOMAIN_SEPARATOR", sig: "DOMAIN_SEPARATOR()" };
pub const AGGREGATE3: Fun = Fun { name: "aggregate3", sig: "aggregate3((address,bool,bytes)[])" };
pub const MULTICALL3_ETH_BALANCE: Fun = Fun { name: "getEthBalance", sig: "getEthBalance(address)" };
pub const MULTICALL3_TIMESTAMP: Fun = Fun { name: "getCurrentBlockTimestamp", sig: "getCurrentBlockTimestamp()" };
pub const UNI_QUOTE: Fun = Fun { name: "quoteExactInputSingle", sig: "quoteExactInputSingle((address,address,uint256,uint24,uint160))" };
pub const UNI_QUOTE_RETURNS: &str = "(uint256,uint160,uint32,uint256)";
pub const UNI_SWAP: Fun = Fun { name: "exactInputSingle", sig: "exactInputSingle((address,address,uint24,address,uint256,uint256,uint160))" };
pub const UNI_MULTICALL: Fun = Fun { name: "multicall", sig: "multicall(uint256,bytes[])" };
pub const UNI_UNWRAP: Fun = Fun { name: "unwrapWETH9", sig: "unwrapWETH9(uint256,address)" };
pub const UNI_SELF_PERMIT: Fun = Fun { name: "selfPermitIfNecessary", sig: "selfPermitIfNecessary(address,uint256,uint256,uint8,bytes32,bytes32)" };
pub const WETH_DEPOSIT: Fun = Fun { name: "deposit", sig: "deposit()" };
pub const WETH_WITHDRAW: Fun = Fun { name: "withdraw", sig: "withdraw(uint256)" };

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_is_generated_holds_no_refusal_s_name() {
        let made = include_str!(concat!(env!("OUT_DIR"), "/abi_gen.rs"));
        for e in chelek_literals::contract::all() {
            assert!(!made.contains(&format!("\"{}\"", e.sig)), "{}: victim: whoever finds two tables of refusals that no longer agree", e.sig);
        }
    }

    #[test]
    fn the_writes_are_told_from_the_reads_by_the_sources_themselves() {
        let of = |house: &str| FUNS.iter().filter(|(h, _, w)| *h == house && *w).count();
        assert_eq!(["company", "wallet", "ledger", "copies", "succession", "book", "clock"].map(of), [25, 6, 2, 2, 2, 15, 0], "victim: a holder whose act this product has no way to send");
        for (house, f, writes) in FUNS {
            let there = chelek_literals::refusal::entry(chelek_literals::refusal::House::of(house).expect("a contract"), f.name);
            assert!(there.is_none_or(|e| e.writes == *writes), "{house} {}", f.name);
        }
    }

    #[test]
    fn the_router_and_weth_selectors_are_the_ones_the_deployed_contracts_answer() {
        let hex = |f: Fun| f.selector().iter().map(|b| format!("{b:02x}")).collect::<String>();
        assert_eq!([UNI_QUOTE, UNI_SWAP, UNI_MULTICALL, UNI_UNWRAP, UNI_SELF_PERMIT, WETH_DEPOSIT, WETH_WITHDRAW].map(hex), ["c6a5026a", "04e45aaf", "5ae401dc", "49404b7c", "c2e3140a", "d0e30db0", "2e1a7d4d"]);
        assert_eq!([AGGREGATE3.selector()], [chelek_chain::multi::AGGREGATE3]);
    }

    #[test]
    fn an_event_is_found_by_its_topic_zero() {
        assert_eq!(event_by_topic(&company::EV_EXECUTED.topic0()), Some(company::EV_EXECUTED));
        assert_eq!((EVENTS.len(), FOUNDED.topics(), WITHDRAWN.topics()), (43, 1, 2));
    }
}
