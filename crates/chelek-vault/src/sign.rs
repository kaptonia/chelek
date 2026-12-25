#[path = "key.rs"]
pub mod key;

use std::path::Path;

use chelek_chain::send::{self, Seal, Signer, Unsigned};
use chelek_rules::receipt::{DealName, Receipt};

use crate::fault::Known;
use crate::session::{need_open, Session};
use crate::vfault::{Fault, R};

pub use chelek_literals::literals::CONSENT_ROLES;

pub const AWAY: &str = "current";

pub struct Hand {
    key: key::Secret,
    address: [u8; 20],
}

enum What<'a> {
    Tx(&'a Unsigned),
    Receipt(&'a DealName),
    Consent { root: &'a [u8; 20], role: &'a str },
}

enum Signed {
    Tx(Vec<u8>, [u8; 32]),
    Plain([u8; 65]),
}

impl Hand {
    pub fn of(s: &Session, address: &str) -> R<Hand> {
        need_open(s)?;
        crate::records::bind(s.data())?;
        let (row, seat) = crate::records::seat_of(address)?;
        if row.away(seat) {
            return Err(away());
        }
        let want = key::Address::parse(address).ok_or_else(|| Fault::NoIdentity(address.to_string()))?;
        let key = key::load_at(&crate::places::key_slot(&want))?.filter(|k| k.address() == Some(want)).ok_or_else(|| Fault::from(crate::fault::Fault::known(Known::KeyNotStored, address.to_string())))?;
        Ok(Hand { key, address: want.0 })
    }

    pub fn address(&self) -> [u8; 20] {
        self.address
    }

    fn put(&self, what: What<'_>) -> Option<Signed> {
        crate::trace::mark(crate::feature::Feature::H2);
        match what {
            What::Tx(u) => self.key.with_tx_key(|k| send::sign_with(k, u)).map(|(raw, tx)| Signed::Tx(raw, tx)),
            What::Receipt(deal) => {
                let (r, s, v) = self.key.with_sign_key(|k| chelek::cryptox::sign_digest(k, &deal.digest()))?;
                let mut out = [0u8; 65];
                out[..32].copy_from_slice(&r);
                out[32..64].copy_from_slice(&s);
                out[64] = v;
                Some(Signed::Plain(out))
            }
            What::Consent { root, role } => {
                let hex = |a: &[u8; 20]| key::Address(*a).hex();
                self.key.with_sign_key(|k| chelek_glue::face::consent::sign(k, &hex(root), &hex(&self.address), role)).map(Signed::Plain)
            }
        }
    }

    pub fn receipt(&self, deal: &DealName) -> R<Receipt> {
        match self.put(What::Receipt(deal)) {
            Some(Signed::Plain(sig)) => Receipt::from_wallet(sig).filter(|r| deal.signed_by(r) == Some(self.address)).ok_or_else(|| unsigned("receipt")),
            _ => Err(unsigned("receipt")),
        }
    }

    pub fn consent(&self, root: &[u8; 20], role: &str) -> R<chelek_glue::face::Consent> {
        if !CONSENT_ROLES.contains(&role) {
            return Err(unsigned(&format!("role {role}")));
        }
        match self.put(What::Consent { root, role }) {
            Some(Signed::Plain(sig)) => Ok(chelek_glue::face::Consent { root: *root, address: self.address, role: role.to_string(), sig }),
            _ => Err(unsigned(&format!("domain {}", chelek_glue::face::DOMAIN))),
        }
    }
}

impl Signer for Hand {
    fn from(&self) -> Option<[u8; 20]> {
        Some(self.address)
    }

    fn sign(&self, unsigned: &Unsigned) -> Option<(Vec<u8>, [u8; 32])> {
        match self.put(What::Tx(unsigned))? {
            Signed::Tx(raw, tx) => Some((raw, tx)),
            Signed::Plain(_) => None,
        }
    }

    fn seal_at(&self, dir: &Path) -> Option<Seal> {
        Some(self.key.with_sign_key(|k| Seal::of(k, dir)))
    }
}

pub fn away() -> Fault {
    Fault::from(crate::fault::Fault::known(Known::VPrecheck, format!("{AWAY} · {}", crate::lang::t(crate::lang::Key::TailKeyAway))))
}

fn unsigned(what: &str) -> Fault {
    Fault::from(crate::fault::Fault::known(Known::SignFailed, what.to_string()))
}
