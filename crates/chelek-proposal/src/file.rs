use chelek::seam;

use crate::doc::{check, Proposal};
use crate::token::Fault;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Recorded {
    pub file_hash: [u8; 32],
    pub digest: [u8; 32],
}

impl Recorded {
    pub fn names_a_file(&self) -> bool {
        self.file_hash != [0; 32]
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Stands {
    NoFile,
    AnotherFile,
    Invalid(Fault),
    AnotherAct,
    Matches(Box<Proposal>),
}

pub fn against(bytes: Option<&[u8]>, on: &Recorded) -> Stands {
    let Some(bytes) = bytes else { return Stands::NoFile };
    if seam::sha256(bytes) != on.file_hash {
        return Stands::AnotherFile;
    }
    match check(bytes) {
        Err(f) => Stands::Invalid(f),
        Ok(p) if p.digest() != on.digest => Stands::AnotherAct,
        Ok(p) => Stands::Matches(Box::new(p)),
    }
}
