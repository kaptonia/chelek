#![forbid(unsafe_code)]

pub use zikaron_anchor::trouble::{node_said, Code, Trouble, Why};
pub use zikaron_send::{behind, fingerprint, Bare};

pub mod agree {
    pub use zikaron_send::agree::{scan_picked, Scan};
}

pub mod batch {
    pub use zikaron_send::batch::funds_check;
}

pub mod checked {
    pub use chelek_chain::kept::{is_logs, FailSaid, Logs, Plain, Room, Sealed, DIR};
    pub use zikaron_send::checked::audit_file;
}

pub mod node {
    use chelek::json::Value;

    pub use chelek_chain::act::shell::read_index_table;
    pub use chelek_chain::nodes::{index_table, log_index_in_use, log_indexes_of, read_index_table_by_default, settings_nodes, written_of, BLOCK_FACTS as FEE_FACTS, TX_FACTS};
    pub use zikaron_anchor::node::{
        address_said, balance, endpoint_at, fee_reading, forget_serving, head_block, head_time, refusal_of, said, said_trouble, say_layers, serving, tx_as_held, tx_known, wei, AsHeld, Endpoint, Got, Https, IndexTable, Kind, Layer, NodeAddr, OneRead, Reading, Refusal, Said, Wire, MAX_HEAD_LAG, SEND_BACKOFF,
        TIP_FACTS,
    };
    pub use zikaron_send::node::{route_of, take_machine_route};

    pub fn ask(eps: &[Endpoint], method: &str, params: &Value) -> Result<Reading, super::Trouble> {
        zikaron_anchor::node::ask(eps, method, &chelek_chain::ask::zk_of(params))
    }

    pub fn ask_call(eps: &[Endpoint], method: &str, params: &Value) -> Result<Reading, (super::Trouble, bool)> {
        zikaron_anchor::node::ask_call(eps, method, &chelek_chain::ask::zk_of(params))
    }

    pub fn ask_named(eps: &[Endpoint], method: &str, params: &Value, facts: &[&str]) -> Result<Reading, super::Trouble> {
        zikaron_anchor::node::ask_named(eps, method, &chelek_chain::ask::zk_of(params), facts)
    }
}
