#![forbid(unsafe_code)]

pub mod act;
pub mod ask;
pub mod attest;
pub mod clock;
pub mod cow;
pub mod deploy;
pub mod fate;
pub mod fault;
pub mod finality;
pub mod floor;
pub mod kept;
pub mod logs;
pub mod multi;
pub mod nodes;
pub mod proof;
pub mod read;
pub mod recall;
pub mod said;
pub mod seam;
pub mod send;
pub mod table;
pub mod times;
pub mod trace;
pub mod transport;
pub mod txs;
pub mod view;

pub use act::shell as action;
pub use fault::{Fault, R};
pub use nodes::Net;
pub use view::{At, Said, Two};

pub use zikaron_anchor::{ahead, input, judge, oneread, revoke, rlp, rpc, settled, wire};

pub mod endpoints {
    pub use crate::table::Table;
    pub use zikaron_anchor::endpoints::*;
}

pub mod patience {
    pub use zikaron_anchor::patience::{asked_again, class_of, pauses, set_waits, waited, within, Class};

    pub fn ask(ep: &mut dyn crate::rpc::Endpoint, method: &str, params: &chelek::json::Value) -> Result<crate::wire::W, crate::rpc::Trouble> {
        zikaron_anchor::patience::ask(ep, method, &crate::ask::zk_of(params))
    }
}

pub mod rest {
    pub use zikaron_anchor::rest::*;
}

pub mod scan {
    pub use zikaron_anchor::scan::{chain_served, endpoint_serves, tx_proved, AgreedLogs, Asked, IndexMiss, IndexSaid, NoticesFor, Pick, Refusal, Topic};

    pub fn candidates_in(fragment: &chelek::json::Value) -> Vec<zikaron_anchor::scan::Claim> {
        zikaron_anchor::scan::candidates_in(&crate::ask::zk_of(fragment))
    }
}

pub mod gas {
    pub use crate::send::{price_of as price, suggested_fees, Suggested as Fees, TipFrom};
}

pub mod sending {
    pub use crate::send::{pending_nonce, row_on_host, settled_nonce};
}

pub mod task {
    pub use crate::act::entry;
}

pub mod json_in {
    pub type In = chelek_literals::json::In;
}

pub mod mark {
    pub const FEATURE: chelek_literals::trace::Feature = chelek_literals::trace::Feature::A2;

    #[inline]
    pub fn mark(feature: chelek_literals::trace::Feature) {
        chelek_literals::trace::mark(feature);
    }
}

pub(crate) use zikaron_anchor::scan::logs_agreed as scan_agreed;
