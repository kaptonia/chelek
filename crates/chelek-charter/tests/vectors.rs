use std::path::Path;

use chelek::hexfmt::{decode, encode};
use chelek_charter::address::{addresses, book, code_hashes, founding_digest, Logics};
use chelek_charter::{Holder, Schedule};
use chelek_literals::json::{read, In};
use chelek_literals::standard::CURRENT;

fn vectors(name: &str) -> Vec<In> {
    let at = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../base/chelek/standard/test/vectors").join(format!("{name}.json"));
    read(&std::fs::read(&at).unwrap_or_else(|e| panic!("{}: {e}", at.display()))).expect("JSON").get(name).and_then(In::as_arr).expect("a list").to_vec()
}

fn number(v: &In, key: &str) -> u128 {
    match v.get(key) {
        Some(In::Int(n)) => u128::try_from(*n).expect("a number"),
        Some(In::Str(n)) => n.parse().expect("a number"),
        other => panic!("{key}: {other:?}"),
    }
}

fn small(v: &In, key: &str) -> u64 {
    u64::try_from(number(v, key)).expect("an int")
}

fn hex<const N: usize>(v: &In, key: &str) -> [u8; N] {
    v.get(key).and_then(In::as_str).and_then(decode).and_then(|b| b.try_into().ok()).unwrap_or_else(|| panic!("{key} is hex"))
}

fn schedules() -> impl Fn(&In) -> Schedule {
    let masks: Vec<Vec<[u8; 32]>> = vectors("masks").iter().map(|m| m.as_arr().expect("words").iter().map(|w| w.as_str().and_then(decode).and_then(|b| b.try_into().ok()).expect("a word")).collect()).collect();
    assert_eq!(masks.len(), 17);
    move |row| Schedule::of(small(row, "window"), small(row, "offset"), &masks[small(row, "maskIndex") as usize]).expect("a schedule")
}

#[test]
fn each_walk_ends_on_the_contracts_second() {
    let (rows, schedule) = (vectors("walks"), schedules());
    for r in &rows {
        let said = schedule(r).walk(small(r, "t"), Some(small(r, "w"))).expect("a window long enough");
        assert_eq!((said.deadline, said.expiry), (number(r, "deadline"), number(r, "expiry")), "victim: a holder told he may still object, by a second the contract has passed: {r:?}");
    }
    assert_eq!(rows.len(), 64);
}

#[test]
fn each_longest_span_is_the_contracts() {
    let (rows, schedule) = (vectors("bounds"), schedules());
    for r in &rows {
        assert_eq!(schedule(r).bound(small(r, "w")), number(r, "bound"), "{r:?}");
    }
    assert_eq!(rows.len(), 26);
}

#[test]
fn each_company_stands_where_the_contract_proves_it_does() {
    let (rows, schedule) = (vectors("checks"), schedules());
    let logics = Logics::from(CURRENT);
    for r in &rows {
        let s = schedule(r);
        let holders: Vec<Holder> = r.get("holders").and_then(In::as_arr).expect("holders").iter().map(|h| Holder { holder: hex(h, "holder"), seats: small(h, "seats") }).collect();
        assert_eq!(holders.len() as u64, small(r, "n_holders"));
        let founding = founding_digest(small(r, "chain"), &hex(r, "charterHash"), small(r, "seats"), &s, &holders);
        assert_eq!(founding, hex::<32>(r, "salt"), "victim: founders whose company cannot be founded at the address they were shown");
        let at = addresses(&founding, &logics);
        assert_eq!((at.company, at.wallet, at.ledger), (hex(r, "company"), hex(r, "wallet"), hex(r, "ledger")));
        assert_eq!((s.bound(s.window()), s.hours().count() as u128), (number(r, "bound"), number(r, "watched")));
        let code = code_hashes(&logics);
        assert_eq!((code.company, code.wallet, code.ledger), (hex(r, "proxyCodeHash"), hex(r, "walletCodeHash"), hex(r, "ledgerCodeHash")));
    }
    assert_eq!(rows.len(), 28);
}

#[test]
fn a_companys_book_has_one_address_before_anyone_opens_it() {
    let company = decode("0xf88c864769c550b699f134807e5e04961f0fc90d").and_then(|b| b.try_into().ok()).expect("an address");
    assert_eq!(encode(&book(&company, CURRENT)), "0x1a191fc2413686cfd607e2df6ad4661411884b0e", "victim: a buyer whose money goes to an address no book will ever stand at");
}
