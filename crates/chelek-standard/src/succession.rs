use chelek_chain::view::{self, Revert, Said};
use chelek_chain::{At, Net};
use chelek_literals::law;
use chelek_rules::read::Read;

use crate::ask::{one, shaped, Addr, Batch};
use crate::fault::Fault;
use crate::views::succession as book;

const AT: Addr = law::SUCCESSION_BOOK_BYTES;

pub fn as_the_contracts_read(who: Addr, got: Said<Vec<u8>, Revert>) -> Said<Addr> {
    let own = |b: &[u8]| match <[u8; 32]>::try_from(b) {
        Ok(w) => w[12..].try_into().map_err(|_| Fault::Abi("no address".into())),
        Err(_) => Ok(who),
    };
    match shaped(got, own) {
        Said::Yes(a, two) => Said::Yes(a, two),
        Said::One(a) => Said::One(a),
        Said::No(_, two) => Said::Yes(who, two),
        Said::Unread(f) => Said::Unread(f),
    }
}

pub fn current(net: &Net, who: &Addr, at: At) -> Said<Addr> {
    as_the_contracts_read(*who, view::call(net, &AT, book::current(&AT, *who).data(), at))
}

pub fn root(net: &Net, who: &Addr, at: At) -> Said<Addr> {
    as_the_contracts_read(*who, view::call(net, &AT, book::root(&AT, *who).data(), at))
}

pub fn pending(net: &Net, who: &Addr, at: At) -> Said<Addr, Revert> {
    one(net, book::pending(&AT, *who), at)
}

pub fn entered(net: &Net, who: &Addr, at: At) -> Said<bool, Revert> {
    one(net, book::entered(&AT, *who), at)
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Handing {
    pub current: Read<Addr>,
    pub pending: Read<Addr>,
    pub entered: Read<bool>,
}

pub fn handing(net: &Net, from: &Addr, to: &Addr, at: At) -> Handing {
    let mut b = Batch::default();
    let (c, p, e) = (b.put(book::current(&AT, *from)), b.put(book::pending(&AT, *from)), b.put(book::entered(&AT, *to)));
    let a = b.go(net, at);
    Handing { current: a.known(&c), pending: a.known(&p), entered: a.known(&e) }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Why {
    Replaced,
    NewKeyUsed,
    Done,
    HandedElsewhere,
    NotNamed,
    Unread,
    NoReason,
}

impl Why {
    pub const fn word(self) -> &'static str {
        match self {
            Why::Replaced => "replaced",
            Why::NewKeyUsed => "new-key-used",
            Why::Done => "done",
            Why::HandedElsewhere => "handed-elsewhere",
            Why::NotNamed => "not-named",
            Why::Unread => "unread",
            Why::NoReason => "no-reason",
        }
    }
}

impl Handing {
    pub fn why_not_declared(&self, from: &Addr) -> Why {
        match (self.current, self.entered) {
            (Read::Is(c), _) if c != *from => Why::Replaced,
            (Read::Is(_), Read::Is(true)) => Why::NewKeyUsed,
            (Read::Is(_), Read::Is(false)) => Why::NoReason,
            _ => Why::Unread,
        }
    }

    pub fn why_not_acceded(&self, from: &Addr, to: &Addr) -> Why {
        let (Read::Is(c), Read::Is(e), Read::Is(p)) = (self.current, self.entered, self.pending) else { return Why::Unread };
        if e {
            return if c == *to { Why::Done } else { Why::NewKeyUsed };
        }
        if c != *from {
            return Why::HandedElsewhere;
        }
        if p == *to { Why::NoReason } else { Why::NotNamed }
    }

    pub fn declared(&self, to: &Addr) -> Read<bool> {
        match (self.current, self.pending) {
            (Read::Is(c), Read::Is(p)) => Read::Is(p == *to || c == *to),
            _ => Read::Unread,
        }
    }

    pub fn acceded(&self, to: &Addr) -> Read<bool> {
        self.current.known().map(|c| c == to).into()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_book_that_refuses_without_a_word_is_read_for_its_reason() {
        let (old, new, other): (Addr, Addr, Addr) = ([1; 20], [2; 20], [3; 20]);
        let h = |c: Addr, p: Addr, e: bool| Handing { current: Read::Is(c), pending: Read::Is(p), entered: Read::Is(e) };
        let zero = [0; 20];
        assert_eq!(h(new, zero, true).why_not_declared(&old), Why::Replaced);
        assert_eq!(h(old, zero, true).why_not_declared(&old), Why::NewKeyUsed);
        assert_eq!(h(new, zero, true).why_not_acceded(&old, &new), Why::Done, "victim: one told a change of keys failed that has long been made");
        assert_eq!(h(old, new, true).why_not_acceded(&old, &new), Why::NewKeyUsed);
        assert_eq!(h(other, zero, false).why_not_acceded(&old, &new), Why::HandedElsewhere, "the pending key is cleared by the taking over, so the current one is read first");
        assert_eq!(h(old, other, false).why_not_acceded(&old, &new), Why::NotNamed);
        assert_eq!(Handing::default().why_not_acceded(&old, &new), Why::Unread);
        assert_eq!((h(old, new, false).declared(&new), h(new, zero, true).declared(&new), h(old, zero, false).declared(&new)), (Read::Is(true), Read::Is(true), Read::Is(false)));
    }
}
