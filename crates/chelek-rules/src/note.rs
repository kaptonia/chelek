use std::sync::OnceLock;

use chelek_literals::literals::BOOK_NOTE;
use chelek_literals::u256::U256;
use chelek_proposal::act::selector;
use chelek_proposal::{Call, Minted};

use crate::read::{At, Word};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Note {
    pub deal: [u8; 32],
    pub signers: Vec<At>,
    pub until: U256,
}

const WORD: usize = 32;
const HEAD: usize = 3 * WORD;

fn four() -> [u8; 4] {
    static FOUR: OnceLock<[u8; 4]> = OnceLock::new();
    *FOUR.get_or_init(|| selector(BOOK_NOTE[0]))
}

fn word(b: &[u8], at: usize) -> Option<[u8; WORD]> {
    b.get(at..at.checked_add(WORD)?)?.try_into().ok()
}

fn place(b: &[u8], at: usize) -> Option<usize> {
    let [n, 0, 0, 0] = U256::from_be(&word(b, at)?).0 else { return None };
    usize::try_from(n).ok()
}

fn address(w: [u8; WORD]) -> Option<At> {
    w[..12].iter().all(|b| *b == 0).then(|| w[12..].try_into().ok())?
}

impl Note {
    pub fn is_on(call: &Call, book: &At) -> bool {
        call.to == *book && call.selector() == Some(four())
    }

    pub fn deal_on(call: &Call, book: &At) -> Option<[u8; 32]> {
        Note::is_on(call, book).then(|| word(&call.data, 4))?
    }

    pub fn by_the_book(issue: &[Minted], book: &At) -> bool {
        issue.iter().any(|e| e.gated() && e.payer == *book)
    }

    pub fn mints(calls: &[Call], issue: &[Minted], book: &At) -> Option<[u8; 32]> {
        Note::deal_on(calls.first()?, book).filter(|_| Note::by_the_book(issue, book))
    }

    pub fn as_the_book_reads(call: &Call, book: &At) -> Option<Note> {
        Note::is_on(call, book).then(|| Note::read(&call.data[4..]))?
    }

    fn read(b: &[u8]) -> Option<Note> {
        let (deal, until) = (word(b, 0)?, U256::from_be(&word(b, 2 * WORD)?));
        let list = place(b, WORD)?;
        let n = place(b, list)?;
        let from = list.checked_add(WORD)?;
        if n > b.len().checked_sub(from)? / WORD {
            return None;
        }
        let signers = (0..n).map(|i| address(word(b, from + i * WORD)?)).collect::<Option<_>>()?;
        Some(Note { deal, signers, until })
    }

    pub fn bytes(&self) -> Vec<u8> {
        let n = |n: usize| U256::from_u64(n as u64).to_be();
        let mut out = [&four()[..], &self.deal, &n(HEAD), &self.until.to_be(), &n(self.signers.len())].concat();
        for s in &self.signers {
            out.extend_from_slice(&[0; 12]);
            out.extend_from_slice(s);
        }
        out
    }

    pub fn as_written(call: &Call, book: &At) -> Option<Note> {
        Note::as_the_book_reads(call, book).filter(|n| n.bytes() == call.data)
    }

    pub fn last(&self) -> u128 {
        Word(self.until).count()
    }
}
