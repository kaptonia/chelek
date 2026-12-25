use crate::law;
use crate::literals as lit;
use crate::u256::U256;

#[derive(Clone, Copy, Debug)]
pub struct Part {
    pub salt: &'static str,
    pub initcode_hash: &'static str,
    pub address: &'static str,
    pub at: [u8; 20],
    pub code_hash: &'static str,
    pub proxy_code_hash: Option<&'static str>,
    pub initcode: &'static [u8],
}

#[derive(Clone, Copy, Debug)]
pub struct Slots {
    pub proposals: u64,
    pub proposal_words: u64,
    pub book_tied: u64,
}

#[derive(Clone, Copy, Debug)]
pub struct Generation {
    pub company: Part,
    pub wallet: Part,
    pub ledger: Part,
    pub book: Part,
    pub clock: Part,
    pub copies: Part,
    pub slots: Slots,
}

pub const PUBLIC_DEPLOYER_CODE_HASH: &str = "0x2fa86add0aed31f33a762c9d88e807c475bd51d0f52bd0955754b2608f7e4989";

const COMPANY_RUNS: &str = "0x4e5336bc1752f685fc3ecf4611dd0dcecdb2671bf4967aa795a504967e6ba6d6";
const WALLET_RUNS: &str = "0x76d22222c31960006a6e7d2145bd13ff7cdcbbbf35502e871828d2aec44118b3";
const LEDGER_RUNS: &str = "0x8fae1e583bed718c63df9fcfe05046a963a31fa5072c2d9a3be3723967c5766e";
const BOOK_RUNS: &str = "0xf6215e1032c1f8dd12bd633741b06aad5cbf51796dcf574b69be8cf9a6250fd6";

pub const FIRST: Generation = Generation {
    company: Part { salt: lit::SALT_COMPANY, initcode_hash: law::LOGIC_INITCODE_HASH, address: law::LOGIC, at: law::LOGIC_BYTES, code_hash: COMPANY_RUNS, proxy_code_hash: Some(law::PROXY_CODE_HASH), initcode: include_bytes!("../codes/company.bin") },
    wallet: Part { salt: lit::SALT_WALLET, initcode_hash: law::WALLET_INITCODE_HASH, address: law::WALLET_LOGIC, at: law::WALLET_LOGIC_BYTES, code_hash: WALLET_RUNS, proxy_code_hash: Some(law::WALLET_CODE_HASH), initcode: include_bytes!("../codes/wallet.bin") },
    ledger: Part { salt: lit::SALT_LEDGER, initcode_hash: law::LEDGER_INITCODE_HASH, address: law::LEDGER_LOGIC, at: law::LEDGER_LOGIC_BYTES, code_hash: LEDGER_RUNS, proxy_code_hash: Some(law::LEDGER_CODE_HASH), initcode: include_bytes!("../codes/ledger.bin") },
    book: Part { salt: lit::SALT_BOOK, initcode_hash: law::BOOK_INITCODE_HASH, address: law::BOOK_LOGIC, at: law::BOOK_LOGIC_BYTES, code_hash: BOOK_RUNS, proxy_code_hash: Some(law::BOOK_CODE_HASH), initcode: include_bytes!("../codes/book.bin") },
    clock: Part { salt: lit::SALT_CLOCK, initcode_hash: law::CLOCK_INITCODE_HASH, address: law::CLOCK, at: law::CLOCK_BYTES, code_hash: law::CLOCK_CODE_HASH, proxy_code_hash: None, initcode: include_bytes!("../codes/clock.bin") },
    copies: Part { salt: lit::SALT_COPIES, initcode_hash: law::COPIES_INITCODE_HASH, address: law::COPIES, at: law::COPIES_BYTES, code_hash: law::COPIES_CODE_HASH, proxy_code_hash: None, initcode: include_bytes!("../codes/copies.bin") },
    slots: Slots { proposals: 64, proposal_words: 13, book_tied: 10 },
};

pub const GENERATIONS: [&Generation; 1] = [&FIRST];

pub const CURRENT: &Generation = GENERATIONS[GENERATIONS.len() - 1];

pub const SUCCESSION: Part = Part { salt: law::SALT_SUCCESSION, initcode_hash: law::SUCCESSION_INITCODE_HASH, address: law::SUCCESSION_BOOK, at: law::SUCCESSION_BOOK_BYTES, code_hash: law::SUCCESSION_CODE_HASH, proxy_code_hash: None, initcode: include_bytes!("../codes/succession-book.bin") };

impl Generation {
    pub fn parts(&self) -> [&Part; 6] {
        [&self.company, &self.wallet, &self.ledger, &self.book, &self.clock, &self.copies]
    }

    pub fn company_of(&self, founding: &[u8; 32]) -> [u8; 20] {
        create2(&law::PUBLIC_DEPLOYER_BYTES, founding, &proxy_initcode_hash(&self.company.at))
    }
}

pub fn generation_of(company: &[u8; 20], founding: &[u8; 32]) -> Option<&'static Generation> {
    if founding.iter().all(|b| *b == 0) {
        return None;
    }
    GENERATIONS.into_iter().find(|g| g.company_of(founding) == *company)
}

pub fn create2(from: &[u8; 20], salt: &[u8; 32], initcode_hash: &[u8; 32]) -> [u8; 20] {
    let mut b = Vec::with_capacity(85);
    b.push(0xff);
    b.extend_from_slice(from);
    b.extend_from_slice(salt);
    b.extend_from_slice(initcode_hash);
    let h = chelek::cryptox::keccak256(&b);
    let mut out = [0u8; 20];
    out.copy_from_slice(&h[12..]);
    out
}

const PROXY_HEAD: usize = 10;

pub fn proxy_initcode(logic: &[u8; 20]) -> Vec<u8> {
    [&law::PROXY_INITCODE_PREFIX_BYTES[..], logic, &law::PROXY_INITCODE_SUFFIX_BYTES].concat()
}

pub fn proxy_initcode_hash(logic: &[u8; 20]) -> [u8; 32] {
    chelek::cryptox::keccak256(&proxy_initcode(logic))
}

pub fn proxy_code_hash(logic: &[u8; 20]) -> [u8; 32] {
    chelek::cryptox::keccak256(&proxy_initcode(logic)[PROXY_HEAD..])
}

pub fn salt(word: &str) -> [u8; 32] {
    chelek::cryptox::keccak256(word.as_bytes())
}

fn pad(n: u64) -> [u8; 32] {
    U256::from_u64(n).to_be()
}

impl Slots {
    pub fn proposal(&self, id: u64) -> Option<[u8; 32]> {
        let first = U256::from_be(&chelek::cryptox::keccak256(&pad(self.proposals)));
        let past = U256::from_u64(id).mul_wide(&U256::from_u64(self.proposal_words)).narrow()?;
        let (at, over) = first.overflowing_add(&past);
        (!over).then(|| at.to_be())
    }

    pub fn tied(&self, freeze: u64) -> [u8; 32] {
        let mut b = pad(freeze).to_vec();
        b.extend_from_slice(&pad(self.book_tied));
        chelek::cryptox::keccak256(&b)
    }
}
