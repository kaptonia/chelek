use std::sync::OnceLock;

use chelek::seam::keccak256;
use chelek_literals::law;
use chelek_literals::u256::U256;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Call {
    pub to: [u8; 20],
    pub value: U256,
    pub data: Vec<u8>,
}

impl Call {
    pub fn selector(&self) -> Option<[u8; 4]> {
        self.data.get(..4)?.try_into().ok()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Minted {
    pub holder: [u8; 20],
    pub payer: [u8; 20],
    pub seats: U256,
    pub amount: U256,
}

impl Minted {
    pub fn priced(&self) -> bool {
        !self.amount.is_zero()
    }

    pub fn gated(&self) -> bool {
        self.priced() || self.payer != self.holder
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Act {
    pub calls: Vec<Call>,
    pub token: [u8; 20],
    pub share: U256,
    pub issue: Vec<Minted>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Propose {
    pub window: u64,
    pub act: Act,
    pub file_hash: [u8; 32],
}

fn word(n: u64) -> [u8; 32] {
    U256::from_u64(n).to_be()
}

fn word_of(address: &[u8; 20]) -> [u8; 32] {
    let mut out = [0u8; 32];
    out[12..].copy_from_slice(address);
    out
}

pub fn selector(signature: &str) -> [u8; 4] {
    let h = keccak256(signature.as_bytes());
    [h[0], h[1], h[2], h[3]]
}

fn thirteen() -> &'static [[u8; 4]; 13] {
    static ALL: OnceLock<[[u8; 4]; 13]> = OnceLock::new();
    ALL.get_or_init(|| law::STRUCTURAL.map(selector))
}

impl Act {
    pub fn structural(&self) -> bool {
        let of_calls = self.calls.iter().filter_map(Call::selector).any(|s| thirteen().contains(&s));
        !self.issue.is_empty() || of_calls
    }

    pub fn contribution(&self) -> bool {
        !self.share.is_zero()
    }

    pub fn priced(&self) -> bool {
        self.issue.iter().any(Minted::priced)
    }

    pub fn gated(&self) -> bool {
        self.issue.iter().any(Minted::gated)
    }

    pub fn digest(&self, chain: u64, window: u64) -> [u8; 32] {
        let (of_call, of_issue) = (keccak256(law::ENCODED_CALL.as_bytes()), keccak256(law::ENCODED_ISSUE.as_bytes()));
        let calls: Vec<[u8; 32]> = self.calls.iter().map(|c| keccak256(&[of_call, word_of(&c.to), c.value.to_be(), keccak256(&c.data)].concat())).collect();
        let issue: Vec<[u8; 32]> = self.issue.iter().map(|e| keccak256(&[of_issue, word_of(&e.holder), word_of(&e.payer), e.seats.to_be(), e.amount.to_be()].concat())).collect();
        keccak256(&[keccak256(law::ENCODED_PROPOSAL.as_bytes()), word(chain), word(window), keccak256(&calls.concat()), word_of(&self.token), self.share.to_be(), keccak256(&issue.concat())].concat())
    }

    pub fn key(&self, chain: u64) -> [u8; 32] {
        self.digest(chain, 0)
    }

    pub fn posted_window(&self, chain: u64, effective: u64, digest: &[u8; 32]) -> Option<u64> {
        [0, effective].into_iter().find(|w| self.digest(chain, *w) == *digest)
    }
}
