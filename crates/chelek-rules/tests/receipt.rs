use chelek::hexfmt::{decode, encode, scalar32};
use chelek_charter::{Minutes, Schedule};
use chelek_literals::json::{read, In};
use chelek_rules::read::At;
use chelek_rules::receipt::{DealName, Receipt};
use chelek_rules::ruler::{other_freeze, other_note, paying_note, sell_through_as_company, sign_by, subscribe_through, time_to_freeze, time_to_post, Table, APART, HOUR, MARGIN};

#[test]
fn a_deal_has_one_name_and_one_digest_at_every_book() {
    let deal = DealName::of(10, &[0x11; 20], 1);
    assert_eq!(encode(&deal.0), "0x4ab7b4e186bae9385663e43598f225e56f0d3de127c4a068c535f06385ea5a5b");
    assert_eq!(encode(&deal.digest()), "0x5267ddad5b22b2aee9fd339ddca33bc94a32a4758b12ee1e6364564d670b837e");
    let mut one = [0; 32];
    one[31] = 1;
    assert_eq!(encode(&DealName(one).digest()), "0x62b44331e22a32d654548150f230d436f9b7afa920273eb3c9781f85e24841b8", "victim: a buyer whose signature no book accepts");
}

fn sample(name: &str) -> (At, DealName, Receipt) {
    let at = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tools/samples/files").join(name);
    let v = read(&std::fs::read(&at).expect("a sample")).expect("JSON");
    let hex = |k: &str| v.get(k).and_then(In::as_str).expect("hex");
    (decode(hex("signer")).and_then(|b| b.try_into().ok()).expect("20"), DealName(scalar32(hex("deal")).expect("32")), Receipt(decode(hex("sig")).and_then(|b| b.try_into().ok()).expect("65")))
}

#[test]
fn the_receipts_the_standard_took_are_the_signers_own() {
    let (one, deal, a) = sample("receipt-signer1.json");
    let (two, same, b) = sample("receipt-signer2.json");
    assert_eq!(deal, same);
    assert_eq!([deal.signed_by(&a), deal.signed_by(&b)], [Some(one), Some(two)]);
    let list = [one, two];
    assert!(deal.missing(&list, &[Some(a), Some(b)]).is_empty());
    assert_eq!(deal.missing(&list, &[Some(b), Some(a)]), list, "each in the order of the list");
    assert_eq!(deal.missing(&list, &[Some(a)]), [two], "victim: a buyer whose receipt is sent out one signature short");
    assert_eq!(DealName([1; 32]).missing(&list, &[Some(a), Some(b)]), list);
    let mut old = a.0;
    old[64] -= 27;
    assert_eq!((deal.signed_by(&Receipt(old)), Receipt::from_wallet(old)), (None, Some(a)));
    old[64] = 29;
    assert_eq!(Receipt::from_wallet(old), None);
}

#[test]
fn one_ruler_of_six_hours_measures_every_last_second() {
    let u = 1_000_000;
    assert_eq!((other_freeze(u), paying_note(u), other_note(u)), (u - 6 * HOUR, u - 6 * HOUR, u - 12 * HOUR));
    assert_eq!((APART, MARGIN), (21_600, 3_600));
    assert_eq!(sign_by([u, u - 21_600]), Some(u - 21_600 - 3_600));
    assert_eq!((time_to_freeze(u - 7 * HOUR - 1, u), time_to_freeze(u - 7 * HOUR, u)), (true, false));
    assert!(time_to_post(u, u - 6 * HOUR, &[u - 13 * HOUR]));
    assert!(!time_to_post(u, u - 6 * HOUR + 1, &[u - 13 * HOUR]));
    assert!(!time_to_post(u, u - 6 * HOUR, &[u - 13 * HOUR + 1]), "victim: a buyer whose money is locked for a vote that ends too late");
    let week = Schedule::over(3 * 3_600, 0, &Minutes::of(0..10_080)).expect("a schedule");
    let (paying, other) = (Table { schedule: &week, paying: true }, Table { schedule: &week, paying: false });
    assert_eq!(subscribe_through(0, std::slice::from_ref(&paying)), Some(24 * HOUR + 6 * HOUR + 6 * HOUR));
    assert_eq!(subscribe_through(0, &[paying, other]), Some(24 * HOUR + 3 * HOUR + 13 * HOUR));
    let slow = Schedule::over(3 * 3_600, 0, &Minutes::of(0..60)).expect("a schedule");
    let late = Table { schedule: &slow, paying: false };
    assert_eq!(subscribe_through(0, std::slice::from_ref(&late)), Some(slow.deadline(slow.deadline(24 * HOUR, 3 * 3_600), 3 * 3_600) + 6 * HOUR));
    assert_eq!(sell_through_as_company(u, &[]), u + HOUR + 1);
    assert_eq!(sell_through_as_company(u, &[Table { schedule: &week, paying: false }]), u + 24 * HOUR + 6 * HOUR + 7 * HOUR);
}
