use chelek::seam::{keccak256, recover};
use chelek_literals::law;
use chelek_literals::u256::U256;

use crate::read::At;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct DealName(pub [u8; 32]);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Receipt(pub [u8; 65]);

impl Receipt {
    pub fn from_wallet(mut sig: [u8; 65]) -> Option<Receipt> {
        sig[64] = match sig[64] {
            v @ (0 | 1) => v + 27,
            v @ (27 | 28) => v,
            _ => return None,
        };
        Some(Receipt(sig))
    }
}

impl DealName {
    pub fn of(chain: u64, book: &At, lock: u64) -> DealName {
        let word = |n: u64| U256::from_u64(n).to_be();
        DealName(keccak256(&[&word(chain)[..], &[0; 12], book, &word(lock)].concat()))
    }

    pub fn domain() -> [u8; 32] {
        let of = |s: &str| keccak256(s.as_bytes());
        keccak256(&[of(law::TYPE_RECEIPT_DOMAIN), of(law::DOMAIN_NAME), of(law::DOMAIN_VERSION)].concat())
    }

    pub fn digest(&self) -> [u8; 32] {
        let domain = DealName::domain();
        let said = keccak256(&[keccak256(law::TYPE_RECEIPT.as_bytes()), self.0].concat());
        let prefix: &[u8] = &law::EIP712_DIGEST_PREFIX_BYTES;
        keccak256(&[prefix, &domain, &said].concat())
    }

    pub fn signed_by(&self, receipt: &Receipt) -> Option<At> {
        recover(&self.digest(), &receipt.0)
    }

    pub fn missing(&self, signers: &[At], receipts: &[Option<Receipt>]) -> Vec<At> {
        let signed = |i: usize| receipts.get(i).copied().flatten().and_then(|r| self.signed_by(&r));
        signers.iter().enumerate().filter(|(i, s)| signed(*i) != Some(**s)).map(|(_, s)| *s).collect()
    }
}
