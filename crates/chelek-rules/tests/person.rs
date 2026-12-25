use std::collections::{BTreeMap, BTreeSet};

use chelek_rules::copies::{Company, Copies, Gap};
use chelek_rules::person::{last, rolls, same_person, Difference, Due, Keys, Last, Roll, Rolls, Who};
use chelek_rules::read::{At, Place, Read};

const CHAINS: [u64; 3] = [1, 10, 8453];

fn at(n: u8) -> At {
    [n; 20]
}

fn on(chain: u64, n: u8) -> Place {
    Place { chain, at: at(n) }
}

fn keys(moved: &[(u64, u8, u8)]) -> Keys {
    let mut current = BTreeMap::new();
    for chain in CHAINS {
        for n in 1..=9 {
            current.insert(on(chain, n), at(n));
        }
    }
    for (chain, from, to) in moved {
        current.insert(on(*chain, *from), at(*to));
    }
    Keys { chains: BTreeSet::from(CHAINS), current }
}

const X: u8 = 1;
const Y: u8 = 2;
const Z: u8 = 3;
const E: u8 = 4;

fn end(k: &Keys, chain: u64, n: u8) -> (u8, bool) {
    let l = last(k, on(chain, n)).expect("read");
    (l.at[0], l.split)
}

#[test]
fn one_person_vectors_1_to_6() {
    assert_eq!(end(&keys(&[]), 1, X), (X, false));

    let r2 = keys(&[(1, X, Y)]);
    assert_eq!([end(&r2, 10, X), end(&r2, 1, X), end(&r2, 8453, Y)], [(Y, false); 3]);
    assert_eq!(same_person(&r2, on(10, X), on(1, Y)), Read::Is(true));

    let r3 = keys(&[(1, X, Y), (10, X, E)]);
    assert_eq!([end(&r3, 1, X), end(&r3, 10, X), end(&r3, 8453, X)], [(Y, false), (E, false), (X, true)]);
    assert_eq!(same_person(&r3, on(1, X), on(10, X)), Read::Is(false), "victim: a holder whose seats are shown under the thief's name on another chain");

    let r4 = keys(&[(1, X, Z), (1, Y, Z), (10, X, Y)]);
    assert_eq!(CHAINS.map(|c| end(&r4, c, X)), [(Z, false); 3]);

    let r5 = keys(&[(1, X, Y), (10, Y, X)]);
    for n in [X, Y] {
        assert_eq!(CHAINS.map(|c| end(&r5, c, n)), [(X, false); 3], "a ring answers its smallest address");
    }

    let r6 = keys(&[(1, X, Y), (10, E, X)]);
    assert_eq!(end(&r6, 10, E), (Y, false), "so the last key never decides whose receiving address it is");
}

#[test]
fn a_chain_not_read_leaves_the_person_unread() {
    let mut k = keys(&[(1, X, Y)]);
    k.current.remove(&on(8453, Y));
    assert_eq!(last(&k, on(1, X)), Err(Gap::NotRead(8453)), "victim: one person counted as two because a chain did not answer");
    assert_eq!(same_person(&k, on(1, X), on(10, Z)), Read::Unread);
    assert_eq!(last(&k, on(1, Z)), Ok(Last { at: at(Z), split: false }));
}

fn world(companies: &[(u64, u8)]) -> Copies {
    let mut c = Copies { chains: BTreeSet::from(CHAINS), read: BTreeMap::new() };
    for chain in CHAINS {
        for n in 1..=9 {
            let standard = companies.contains(&(chain, n));
            let records = companies.iter().filter(|(other, _)| standard && *other != chain).map(|(other, m)| (*other, at(*m))).collect();
            c.read.insert(on(chain, n), Company { standard: Read::Is(standard), successor: Read::Is(None), current: Read::Is(at(n)), records: Read::Is(records), predecessor: Read::Is(None) });
        }
    }
    c
}

fn roll(chain: u64, holders: &[(u8, u64)]) -> Roll {
    Roll { chain, holders: Read::Is(holders.iter().map(|(n, s)| (at(*n), *s)).collect()) }
}

#[test]
fn a_changed_key_is_no_changed_register() {
    let k = keys(&[(1, X, Y)]);
    let two = [roll(1, &[(Y, 6), (X, 4), (Z, 5)]), roll(10, &[(Z, 5), (X, 10)])];
    let m = rolls(&two, &k, &world(&[]), &[]);
    assert_eq!((m.rolls, m.split), (Rolls::Same, Vec::new()), "victim: a company kept from upgrading because a holder changed keys on one chain");
}

#[test]
fn a_seat_that_moved_on_one_chain_alone_is_named_with_its_chains() {
    let k = keys(&[]);
    let two = [roll(1, &[(X, 7), (Y, 3)]), roll(10, &[(X, 10)])];
    let want = vec![Difference { who: Who::Person(at(X)), seats: vec![(1, 7), (10, 10)] }, Difference { who: Who::Person(at(Y)), seats: vec![(1, 3), (10, 0)] }];
    assert_eq!(rolls(&two, &k, &world(&[]), &[]).rolls, Rolls::Differ(want));
    let due = [Due { chain: 10, from: Some(at(X)), to: at(Y), seats: 3 }];
    assert_eq!(rolls(&two, &k, &world(&[]), &due).rolls, Rolls::Same, "seats signed for and on their way count as arrived");
    let minted = [roll(1, &[(X, 10), (Y, 5)]), roll(10, &[(X, 10)])];
    assert_eq!(rolls(&minted, &k, &world(&[]), &[Due { chain: 10, from: None, to: at(Y), seats: 5 }]).rolls, Rolls::Same);
    let short = [Due { chain: 10, from: Some(at(Z)), to: at(Y), seats: 3 }];
    assert_eq!(rolls(&two, &k, &world(&[]), &short).rolls, Rolls::Unread(Gap::NotRead(10)), "readings that do not fit together are read again");
}

#[test]
fn a_company_that_holds_seats_is_one_holder_where_its_copies_record_each_other() {
    let two = [roll(1, &[(5, 8), (Z, 2)]), roll(10, &[(6, 8), (Z, 2)])];
    assert_eq!(rolls(&two, &keys(&[]), &world(&[(1, 5), (10, 6)]), &[]).rolls, Rolls::Same);
    let strangers = world(&[]);
    assert!(matches!(rolls(&two, &keys(&[]), &strangers, &[]).rolls, Rolls::Differ(d) if d.len() == 2));
}

#[test]
fn what_is_not_read_is_said_and_who_cannot_be_told_is_listed() {
    let k = keys(&[(1, X, Y), (10, X, E)]);
    let two = [roll(1, &[(X, 5)]), roll(8453, &[(X, 5)])];
    let m = rolls(&two, &k, &world(&[]), &[]);
    assert_eq!(m.split, [on(8453, X)]);
    assert!(matches!(m.rolls, Rolls::Differ(_)), "who cannot be told apart stays two");
    let dark = [roll(1, &[(X, 5)]), Roll { chain: 10, holders: Read::Unread }];
    assert_eq!(rolls(&dark, &k, &world(&[]), &[]).rolls, Rolls::Unread(Gap::NotRead(10)));
    let mut unknown = world(&[]);
    unknown.read.remove(&on(1, X));
    assert_eq!(rolls(&two, &k, &unknown, &[]).rolls, Rolls::Unread(Gap::NotRead(1)));
}
