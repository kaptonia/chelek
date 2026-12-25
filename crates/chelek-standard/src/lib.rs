#![forbid(unsafe_code)]

pub mod abi;
pub mod act;
pub mod ask;
pub mod call;
pub mod cctp;
pub mod chain;
pub mod company;
pub mod cow;
pub mod deals;
pub mod event;
pub mod fault;
pub mod found;
pub mod frozen;
pub mod hexes;
pub mod market;
pub mod met;
pub mod motion;
pub mod multi;
pub mod feed;
pub mod plan;
pub mod precheck;
pub mod present;
pub mod proposal;
pub mod receipts;
pub mod refuse;
pub mod sol;
pub mod succession;
pub mod trade;
pub mod tx;
pub mod undone;
pub mod views;
pub mod worth;

pub mod mark {
    pub const FEATURE: chelek_literals::trace::Feature = chelek_literals::trace::Feature::A4;

    #[inline]
    pub fn mark(feature: chelek_literals::trace::Feature) {
        chelek_literals::trace::mark(feature);
    }
}
