use crate::fault::{Fault, R};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IdentityKind {
    Words,
    Existing,
}

impl IdentityKind {
    pub const fn word(self) -> &'static str {
        match self {
            IdentityKind::Words => "words",
            IdentityKind::Existing => "existing",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Seat {
    Person,
}

impl Seat {
    pub const fn word(self) -> &'static str {
        chelek_seal::envelope::SEATS[0]
    }

    pub fn need(s: &str) -> R<Self> {
        if s == Seat::Person.word() { Ok(Seat::Person) } else { Err(Fault::Form(format!("seat 只有 {} 一种,档上是 {s:?}", Seat::Person.word()))) }
    }
}
