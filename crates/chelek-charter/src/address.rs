use chelek::seam::keccak256;
use chelek_literals::law;
use chelek_literals::standard::{create2, proxy_code_hash, proxy_initcode_hash, Generation};

use crate::doc::Holder;
use crate::schedule::Schedule;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Logics {
    pub company: [u8; 20],
    pub wallet: [u8; 20],
    pub ledger: [u8; 20],
}

impl From<&Generation> for Logics {
    fn from(g: &Generation) -> Logics {
        Logics { company: g.company.at, wallet: g.wallet.at, ledger: g.ledger.at }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Addresses {
    pub company: [u8; 20],
    pub wallet: [u8; 20],
    pub ledger: [u8; 20],
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CodeHashes {
    pub company: [u8; 32],
    pub wallet: [u8; 32],
    pub ledger: [u8; 32],
}

fn word(n: u64) -> [u8; 32] {
    let mut out = [0u8; 32];
    out[24..].copy_from_slice(&n.to_be_bytes());
    out
}

fn word_of(address: &[u8; 20]) -> [u8; 32] {
    let mut out = [0u8; 32];
    out[12..].copy_from_slice(address);
    out
}

pub fn founding_digest(chain: u64, charter_hash: &[u8; 32], seats: u64, schedule: &Schedule, holders: &[Holder]) -> [u8; 32] {
    let of_holder = keccak256(law::ENCODED_HOLDER.as_bytes());
    let mut roster: Vec<u8> = Vec::with_capacity(32 * holders.len());
    for h in holders {
        roster.extend_from_slice(&keccak256(&[of_holder, word_of(&h.holder), word(h.seats)].concat()));
    }
    keccak256(
        &[
            keccak256(law::ENCODED_FOUNDING.as_bytes()),
            word(chain),
            *charter_hash,
            word(seats),
            word(schedule.window()),
            word(schedule.offset()),
            keccak256(&schedule.words().concat()),
            keccak256(&roster),
        ]
        .concat(),
    )
}

pub fn addresses(founding: &[u8; 32], logics: &Logics) -> Addresses {
    let company = create2(&law::PUBLIC_DEPLOYER_BYTES, founding, &proxy_initcode_hash(&logics.company));
    let of_ledger = 1;
    Addresses { company, wallet: create2(&company, &word(0), &proxy_initcode_hash(&logics.wallet)), ledger: create2(&company, &word(of_ledger), &proxy_initcode_hash(&logics.ledger)) }
}

pub fn code_hashes(logics: &Logics) -> CodeHashes {
    CodeHashes { company: proxy_code_hash(&logics.company), wallet: proxy_code_hash(&logics.wallet), ledger: proxy_code_hash(&logics.ledger) }
}

pub fn book(company: &[u8; 20], generation: &Generation) -> [u8; 20] {
    create2(&generation.book.at, &word_of(company), &proxy_initcode_hash(&generation.book.at))
}
