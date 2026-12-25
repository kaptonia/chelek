use chelek_chain::fault::Fault as Unread;
use chelek_chain::view::{self, Said};
use chelek_chain::{deploy, At, Net};
use chelek_literals::law;
use chelek_literals::standard::{Part, CURRENT, PUBLIC_DEPLOYER_CODE_HASH, SUCCESSION};

use crate::ask::Addr;
use crate::hexes::hex_of;
use crate::met::{Ear, Heard, Met};

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Contract {
    Deployer,
    Multicall,
    Succession,
    Clock,
    Copies,
    Wallet,
    Ledger,
    Company,
    Book,
}

impl Contract {
    pub const ALL: [Contract; 9] = [Contract::Deployer, Contract::Multicall, Contract::Succession, Contract::Clock, Contract::Copies, Contract::Wallet, Contract::Ledger, Contract::Company, Contract::Book];

    pub const fn word(self) -> &'static str {
        match self {
            Contract::Deployer => "deployer",
            Contract::Multicall => "multicall",
            Contract::Succession => "succession",
            Contract::Clock => "clock",
            Contract::Copies => "copies",
            Contract::Wallet => "wallet",
            Contract::Ledger => "ledger",
            Contract::Company => "company",
            Contract::Book => "book",
        }
    }

    pub fn of(word: &str) -> Option<Contract> {
        Contract::ALL.into_iter().find(|c| c.word() == word)
    }

    pub fn part(self) -> Option<&'static Part> {
        match self {
            Contract::Deployer | Contract::Multicall => None,
            Contract::Succession => Some(&SUCCESSION),
            Contract::Clock => Some(&CURRENT.clock),
            Contract::Copies => Some(&CURRENT.copies),
            Contract::Wallet => Some(&CURRENT.wallet),
            Contract::Ledger => Some(&CURRENT.ledger),
            Contract::Company => Some(&CURRENT.company),
            Contract::Book => Some(&CURRENT.book),
        }
    }

    pub fn at(self) -> Option<Addr> {
        match self {
            Contract::Deployer => Some(law::PUBLIC_DEPLOYER_BYTES),
            Contract::Multicall => deploy::multicall3(),
            other => other.part().map(|p| p.at),
        }
    }

    pub fn pin(self) -> Option<&'static str> {
        match self {
            Contract::Deployer => Some(PUBLIC_DEPLOYER_CODE_HASH),
            other => other.part().map(|p| p.code_hash),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Lack {
    NoCode,
    OtherCode(String),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Checked {
    There,
    Lacks(Lack),
    Unread(Unread),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Verdict {
    pub contract: Contract,
    pub at: Addr,
    pub checked: Checked,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Presence {
    pub chain: u64,
    pub verdicts: Vec<Verdict>,
    pub met: Met,
    pub(crate) ear: Ear,
}

pub fn code_hash(code: &[u8]) -> String {
    hex_of(&chelek::seam::keccak256(code))
}

fn checked(net: &Net, c: Contract, at: At, met: &Met, ear: &Ear) -> Option<Verdict> {
    let to = c.at()?;
    if met.laid(c) {
        return Some(Verdict { contract: c, at: to, checked: Checked::There });
    }
    let said = view::code(net, &to, at);
    let two = matches!(said, Said::Yes(..) | Said::No(..));
    let checked = match said {
        Said::One(code) if c.pin().is_some_and(|pin| code_hash(&code) != pin) => Checked::Unread(Unread::Unread(format!("single 只有一处答:{} 的代码", c.word()))),
        Said::Yes(code, _) | Said::One(code) => match c.pin() {
            Some(pin) if code_hash(&code) != pin => Checked::Lacks(Lack::OtherCode(code_hash(&code))),
            _ => Checked::There,
        },
        Said::No(..) => Checked::Lacks(Lack::NoCode),
        Said::Unread(f) => Checked::Unread(f),
    };
    if two {
        ear.ground(c, checked == Checked::There);
    }
    Some(Verdict { contract: c, at: to, checked })
}

pub fn check(net: &Net, at: At, met: Met) -> Presence {
    check_each(net, at, met, &mut |_| {})
}

pub fn check_each(net: &Net, at: At, met: Met, done: &mut dyn FnMut(&Verdict)) -> Presence {
    crate::mark::mark(crate::mark::FEATURE);
    let ear = Ear::default();
    let verdicts = Contract::ALL.into_iter().filter_map(|c| checked(net, c, at, &met, &ear)).inspect(|v| done(v)).collect();
    Presence { chain: net.chain(), verdicts, met, ear }
}

impl Presence {
    pub fn heard(&self) -> Heard {
        self.ear.heard()
    }

    pub fn of(&self, c: Contract) -> Option<&Checked> {
        self.verdicts.iter().find(|v| v.contract == c).map(|v| &v.checked)
    }

    pub fn there(&self, c: Contract) -> bool {
        self.of(c) == Some(&Checked::There)
    }

    pub fn passed(&self) -> bool {
        self.verdicts.iter().all(|v| v.checked == Checked::There)
    }

    pub fn missing(&self) -> Vec<Contract> {
        self.verdicts.iter().filter(|v| matches!(v.checked, Checked::Lacks(_))).map(|v| v.contract).collect()
    }

    pub fn need(&self, all: &[Contract]) -> Result<(), Short> {
        for c in all {
            match self.of(*c) {
                Some(Checked::Unread(f)) => return Err(Short::Unread(f.clone())),
                None => return Err(Short::Unread(Unread::Usage(format!("{} was not asked for", c.word())))),
                _ => {}
            }
        }
        let gone: Vec<Contract> = self.missing().into_iter().filter(|c| all.contains(c)).collect();
        if gone.is_empty() { Ok(()) } else { Err(Short::Lacks(gone)) }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Short {
    Lacks(Vec<Contract>),
    Unread(Unread),
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_chain_is_short_of_what_an_act_needs_and_of_nothing_else() {
        let v = |c: Contract, checked| Verdict { contract: c, at: c.at().expect("an address"), checked };
        let p = |gone: &[Contract], dark: &[Contract]| Presence {
            chain: 1,
            met: Met::default(),
            ear: Ear::default(),
            verdicts: Contract::ALL.into_iter().map(|c| v(c, if gone.contains(&c) { Checked::Lacks(Lack::NoCode) } else if dark.contains(&c) { Checked::Unread(Unread::Transport("x".into())) } else { Checked::There })).collect(),
        };
        let founding = [Contract::Deployer, Contract::Company, Contract::Clock];
        assert_eq!(p(&[Contract::Copies], &[]).need(&founding), Ok(()));
        assert_eq!(p(&[Contract::Clock, Contract::Copies], &[]).need(&founding), Err(Short::Lacks(vec![Contract::Clock])));
        assert!(matches!(p(&[Contract::Clock], &[Contract::Company]).need(&founding), Err(Short::Unread(_))), "victim: one told a contract is missing whose node did not answer");
        assert!(p(&[], &[]).passed() && Contract::ALL.iter().all(|c| Contract::of(c.word()) == Some(*c)));
    }
}
