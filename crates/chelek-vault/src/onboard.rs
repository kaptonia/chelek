use chelek_store::settings;

use crate::chains::{self, Ground, Kind, Measured};
use crate::enrol::Landed;
use crate::office::ChainSays;
use crate::store::{self, Store};
use crate::vault::{self, Source};
use crate::vfault::{Fault, R};
use chelek_literals::constants as k;
use chelek_seal::ground::Chain;

pub const WRITER: &str = "first-run";

pub const FROM_FACTORY: &str = "factory";
pub const FROM_KEPT: &str = "kept";

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Born {
    pub endpoints: usize,
    pub from: &'static str,
}

pub fn born(s: &Store, address: &str, laid: &Landing, now: u64) -> R<Born> {
    s.init_identity(now)?;
    store::home_born_of(s.data(), address)?;
    let held = store::written_settings(s.data(), address)?;
    let from = if held.as_ref().is_some_and(|h| !h.chains.is_empty()) {
        FROM_KEPT
    } else {
        store::change_home(s.data(), address, |h| laid.lay(h))?;
        FROM_FACTORY
    };
    let chain = store::network(s.data(), address)?;
    Ok(Born { endpoints: store::endpoints(s.data(), address, chain)?.len(), from })
}

pub fn born_unplaced(s: &Store, address: &str, now: u64) -> R<()> {
    s.init_identity(now)?;
    store::home_born_of(s.data(), address)?;
    Ok(store::change_home(s.data(), address, chains::none)?)
}

pub fn found(data: &str, address: &str, laid: &Landing) -> R<()> {
    Ok(store::change_home(data, address, |h| laid.lay(h))?)
}

pub fn stands_on(h: &crate::settings::Settings, ground: Ground, testing: bool) -> bool {
    match ground {
        Ground::Factory => chains::is_factory_set(h, testing),
        Ground::On(_) if testing => chains::is_factory_set(h, true),
        Ground::On(chain) => h.testing == testing && chains::all_chains(h) == [chain],
    }
}

#[derive(Clone, Debug)]
pub struct Landing {
    pub ground: Ground,
    pub testing: bool,
    pub custom: Option<(Chain, Measured)>,
}

impl Landing {
    pub const FACTORY: Landing = Landing { ground: Ground::Factory, testing: false, custom: None };

    fn lay(&self, h: &mut crate::settings::Settings) {
        match &self.custom {
            Some((c, m)) if !self.testing => {
                let id = c.chain_id;
                chains::only(h, c.clone());
                chains::settle_one(h, id, *m);
                h.testing = false;
            }
            _ => chains::lay(h, self.ground, self.testing),
        }
    }
}

pub fn testing_of(data: &str, address: &str) -> bool {
    store::home_settings(data, address).ok().flatten().is_some_and(|h| h.test_mode())
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Unlanded {
    OutsideTestSet(u64),
    Wallet(u64),
    Unknown(u64),
}

pub fn landing_of(data: &str, was: Option<&str>, asked: Option<u64>, test: Option<bool>) -> Result<Landing, Unlanded> {
    let held = was.and_then(|w| store::home_settings(data, w).ok().flatten());
    let testing = test.unwrap_or_else(|| held.as_ref().is_some_and(|h| h.test_mode()));
    let laid = Landing { ground: Ground::Factory, testing, custom: None };
    let Some(c) = asked else { return Ok(laid) };
    if testing {
        return if k::factory_set(true).iter().any(|n| n.chain_id == c) { Ok(laid) } else { Err(Unlanded::OutsideTestSet(c)) };
    }
    if let Some(n) = k::network_of(c) {
        return if n.kind.trades() { Ok(Landing { ground: Ground::On(c), ..laid }) } else { Err(Unlanded::Wallet(c)) };
    }
    let Some(h) = held.as_ref() else { return Err(Unlanded::Unknown(c)) };
    match chains::record(h, c) {
        Some(_) if chains::kind_of(h, c) == Kind::Wallet => Err(Unlanded::Wallet(c)),
        Some(r) => Ok(Landing { custom: Some((r.chain, r.measured)), ..laid }),
        None => Err(Unlanded::Unknown(c)),
    }
}

pub struct First {
    pub address: String,
    pub id: String,
    pub phrase: Option<String>,
    pub landed: Landed,
    pub born: Born,
    pub aside: Option<Fault>,
}

pub fn first(data: &str, label: &str, source: Source<'_>, passcode: &str, laid: &Landing, says: &[ChainSays], now: u64) -> R<First> {
    let mut b = vault::create(passcode, label, source)?;
    let phrase = b.phrase.clone();
    let done = b.write(data, says)?;
    let mut s = crate::session::Session::locked(data);
    s.unlock(passcode)?;
    let address = done.row.current(crate::roles::Role::Person).map(|a| a.hex()).unwrap_or_default();
    store::change_global(data, |g: &mut settings::Global| {
        g.ready = true;
        g.last_writer = WRITER.to_string();
    })?;
    let st = store::open_write(data, &address, WRITER, now)?;
    let born = born(&st, &address, laid, now)?;
    Ok(First { address, id: done.row.id, phrase, landed: done.landed, born, aside: done.aside })
}
