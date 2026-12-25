#![forbid(unsafe_code)]

pub mod check;
pub mod constants;
pub mod contract;
pub mod day;
pub mod door;
pub mod durable;
pub mod echo;
pub mod ethbridge;
pub mod events;
pub mod factory;
pub mod foreign;
pub mod gas;
pub mod json;
pub mod law;
pub mod literals;
pub mod misuse;
pub mod names;
pub mod registry;
pub mod refusal;
pub mod release;
pub mod schema;
pub mod seam;
pub mod shared;
pub mod standard;
pub mod trace;
pub mod u256;
pub mod units;
pub mod when;

pub const FAMILY: &str = literals::URL_SCHEME;
pub const REGISTRY_NAME: &str = "chelek-family-literals";
pub const ANSWER_VERSION: &str = "chelek-literals-check/1";

pub type Why = (String, String);

pub fn why(name: &str, detail: impl Into<String>) -> Why {
    (name.to_string(), detail.into())
}

pub fn own_family() -> foreign::Family {
    foreign::Family {
        name: FAMILY.to_string(),
        source: format!("{REGISTRY_NAME}(本 crate 的登记簿)"),
        literals: registry::literals().into_iter().map(|s| s.to_string()).collect(),
    }
}

pub fn preflight() -> Result<(), &'static str> {
    registry::self_check()?;
    constants::self_check()?;
    seam::self_check()?;
    check::self_check()?;
    Ok(())
}
