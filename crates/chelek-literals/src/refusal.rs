use std::sync::OnceLock;

use crate::contract::{self, CALL_FAILED};

include!(concat!(env!("OUT_DIR"), "/contract_entries.rs"));

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum House {
    Company,
    Wallet,
    Ledger,
    Book,
    Clock,
    Copies,
    Succession,
}

impl House {
    pub const ALL: [House; 7] = [House::Company, House::Wallet, House::Ledger, House::Book, House::Clock, House::Copies, House::Succession];

    pub const fn word(self) -> &'static str {
        match self {
            House::Company => "company",
            House::Wallet => "wallet",
            House::Ledger => "ledger",
            House::Book => "book",
            House::Clock => "clock",
            House::Copies => "copies",
            House::Succession => "succession",
        }
    }

    pub const fn contract(self) -> &'static str {
        match self {
            House::Company => "Chelek",
            House::Wallet => "ChelekWallet",
            House::Ledger => "ChelekLedger",
            House::Book => "ChelekBook",
            House::Clock => "ChelekClock",
            House::Copies => "ChelekCopies",
            House::Succession => "GaleedSuccessionBook",
        }
    }

    pub fn of(word: &str) -> Option<House> {
        House::ALL.into_iter().find(|h| h.word() == word || h.contract() == word)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Door {
    pub house: House,
    pub entry: &'static str,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Entry {
    pub door: Door,
    pub writes: bool,
    pub own: &'static [&'static str],
    pub brings: Vec<Door>,
}

const NEVER: [(Door, Door); 1] = [(Door { house: House::Wallet, entry: "sweep" }, Door { house: House::Ledger, entry: "pay" })];

pub fn entries() -> &'static [Entry] {
    static T: OnceLock<Vec<Entry>> = OnceLock::new();
    T.get_or_init(|| {
        let door = |contract: &str, entry: &'static str| House::of(contract).map(|house| Door { house, entry });
        ENTRIES
            .iter()
            .filter_map(|(contract, name, writes, own, brings)| Some(Entry { door: door(contract, name)?, writes: *writes, own, brings: brings.iter().filter_map(|(c, n)| door(c, n)).collect() }))
            .collect()
    })
}

pub fn entry(house: House, name: &str) -> Option<&'static Entry> {
    entries().iter().find(|e| e.door.house == house && e.door.entry == name)
}

pub fn through(house: House, name: &str) -> Vec<Door> {
    let Some(first) = entry(house, name) else { return Vec::new() };
    let (mut seen, mut next) = (vec![first.door], first.brings.clone());
    while let Some(d) = next.pop() {
        if seen.contains(&d) || NEVER.contains(&(first.door, d)) {
            continue;
        }
        seen.push(d);
        next.extend(entry(d.house, d.entry).into_iter().flat_map(|e| e.brings.iter().copied()));
    }
    seen
}

pub fn sources(house: House, name: &str, error: &str) -> Vec<Door> {
    let doors = through(house, name);
    let mut out: Vec<Door> = doors.into_iter().filter(|d| entry(d.house, d.entry).is_some_and(|e| e.own.contains(&error))).collect();
    out.sort();
    out
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Layer {
    Own,
    Shell,
    Founding,
    Proposal,
    Rest,
}

impl Layer {
    pub const fn word(self) -> &'static str {
        match self {
            Layer::Own => "own",
            Layer::Shell => "shell",
            Layer::Founding => "founding",
            Layer::Proposal => "proposal",
            Layer::Rest => "rest",
        }
    }
}

const FOUNDING: [&str; 4] = ["BadHolders", "WrongAddress", "BadOffset", "BadMask"];
const PROPOSAL: [&str; 3] = ["BadProposal", "BadCall", "BadRetention"];
const REST: [&str; 11] = ["Reentered", "NotSelf", "SuccessorSet_", "Bound", "NotPulling", "NotPaying", "NotLogic", "NotBook", "OpenFailed", "OwnChain", "ZeroCopy"];

pub fn layer(name: &str) -> Option<Layer> {
    let name = contract::known(name)?;
    Some(match name {
        CALL_FAILED => Layer::Shell,
        n if FOUNDING.contains(&n) => Layer::Founding,
        n if PROPOSAL.contains(&n) => Layer::Proposal,
        n if REST.contains(&n) => Layer::Rest,
        _ => Layer::Own,
    })
}

const SELF_CALLED: [&str; 4] = ["setSchedule", "setSuccessor", "appoint", "setRetention"];

pub fn layer_at(door: Door, name: &str, in_a_proposal_s_call_to_itself: bool) -> Option<Layer> {
    let main = layer(name)?;
    Some(match (door.house, name) {
        (House::Company, "BadWindow" | "BadOffset" | "BadMask" | "ZeroAddress") if SELF_CALLED.contains(&door.entry) => Layer::Proposal,
        (House::Wallet | House::Ledger, "NotCompany") => Layer::Rest,
        (_, "Reentered") if in_a_proposal_s_call_to_itself => Layer::Proposal,
        _ => main,
    })
}
