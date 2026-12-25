use std::collections::BTreeMap;
use std::sync::{Arc, Mutex, MutexGuard};

use chelek_literals::standard::generation_of;

use crate::act::Homes;
use crate::ask::Addr;
use crate::present::Contract;

pub type Salt = [u8; 32];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Since {
    Seen(u64),
    Lasting,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Row<T> {
    pub what: T,
    pub since: Since,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Laid {
    pub at: Addr,
    pub code: String,
}

impl Laid {
    pub fn of(c: Contract) -> Option<Laid> {
        Some(Laid { at: c.at()?, code: c.pin().unwrap_or_default().to_string() })
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Met {
    pub companies: BTreeMap<Addr, Row<Salt>>,
    pub ground: BTreeMap<Contract, Row<Laid>>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Heard {
    companies: BTreeMap<Addr, Option<Salt>>,
    ground: BTreeMap<Contract, Option<Laid>>,
}

impl Heard {
    pub fn is_empty(&self) -> bool {
        self.companies.is_empty() && self.ground.is_empty()
    }
}

fn told<K: Ord + Copy, T: Clone + PartialEq>(rows: &mut BTreeMap<K, Row<T>>, heard: &BTreeMap<K, Option<T>>, block: u64, finalized: Option<u64>) {
    for (k, said) in heard {
        let Some(what) = said else {
            rows.remove(k);
            continue;
        };
        let since = match rows.get(k).filter(|r| r.what == *what).map(|r| r.since) {
            Some(Since::Lasting) => Since::Lasting,
            Some(Since::Seen(b)) if finalized.is_some_and(|f| f >= b) => Since::Lasting,
            Some(seen) => seen,
            None => Since::Seen(block),
        };
        rows.insert(*k, Row { what: what.clone(), since });
    }
}

impl Met {
    pub fn company(&self, who: &Addr) -> Option<(Homes, Salt)> {
        let row = self.companies.get(who).filter(|r| r.since == Since::Lasting)?;
        Some((Homes::of(who, generation_of(who, &row.what)?), row.what))
    }

    pub fn owner(&self, who: &Addr) -> Option<Homes> {
        let of = |h: &Homes| [h.at, h.organs.wallet, h.organs.ledger, h.organs.book].contains(who);
        self.companies.keys().filter_map(|c| self.company(c)).map(|(h, _)| h).find(of)
    }

    pub fn laid(&self, c: Contract) -> bool {
        self.ground.get(&c).is_some_and(|r| r.since == Since::Lasting && Some(&r.what) == Laid::of(c).as_ref())
    }

    pub fn after(&self, heard: &Heard, block: u64, finalized: Option<u64>) -> Met {
        let mut out = self.clone();
        told(&mut out.companies, &heard.companies, block, finalized);
        told(&mut out.ground, &heard.ground, block, finalized);
        out
    }
}

#[derive(Clone, Debug, Default)]
pub struct Ear(Arc<Mutex<Heard>>);

impl PartialEq for Ear {
    fn eq(&self, other: &Ear) -> bool {
        self.heard() == other.heard()
    }
}

impl Eq for Ear {}

impl Ear {
    fn open(&self) -> MutexGuard<'_, Heard> {
        self.0.lock().unwrap_or_else(|e| e.into_inner())
    }

    pub fn heard(&self) -> Heard {
        self.open().clone()
    }

    pub(crate) fn company(&self, who: &Addr, salt: Option<Salt>) {
        self.open().companies.insert(*who, salt);
    }

    pub(crate) fn ground(&self, c: Contract, there: bool) {
        self.open().ground.insert(c, Laid::of(c).filter(|_| there));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use chelek_literals::standard::CURRENT;

    #[test]
    fn a_company_lasts_once_its_block_is_final_and_only_by_the_salt_its_address_comes_from() {
        let salt = [7; 32];
        let at = CURRENT.company_of(&salt);
        let ear = Ear::default();
        ear.company(&at, Some(salt));
        ear.ground(Contract::Book, true);
        let once = ear.heard();
        let first = Met::default().after(&once, 100, Some(500));
        assert_eq!((first.company(&at), first.laid(Contract::Book)), (None, false), "victim: a holder shown for ever a company a fork took back");
        assert_eq!(first.after(&once, 120, Some(99)), first);
        assert_eq!(first.after(&once, 120, None), first);
        let kept = first.after(&once, 120, Some(100));
        assert_eq!((kept.company(&at).map(|(h, s)| (h.at, s)), kept.laid(Contract::Book), kept.laid(Contract::Clock)), (Some((at, salt)), true, false));
        let h = Homes::of(&at, CURRENT);
        assert_eq!([h.at, h.organs.wallet, h.organs.ledger, h.organs.book, [9; 20]].map(|x| kept.owner(&x).map(|o| o.at)), [Some(at), Some(at), Some(at), Some(at), None]);

        let mut forged = kept.clone();
        forged.companies.insert(at, Row { what: [8; 32], since: Since::Lasting });
        forged.ground.insert(Contract::Book, Row { what: Laid { at: [1; 20], ..Laid::of(Contract::Book).expect("pinned") }, since: Since::Lasting });
        assert_eq!((forged.company(&at), forged.owner(&h.organs.wallet), forged.laid(Contract::Book)), (None, None, false), "victim: one whose record was altered, sent to an address that is no company of the standard");
        assert_eq!(forged.after(&once, 130, Some(500)).company(&at), None, "asked again and seen anew");

        let gone = Ear::default();
        gone.company(&at, None);
        gone.ground(Contract::Book, false);
        assert_eq!(first.after(&gone.heard(), 130, Some(500)), Met::default(), "two places say it is none");
    }
}
