use chelek_literals::constants::{form_of, NETWORK_ARBITRUM, NETWORK_MAINNET, NETWORK_OP, TX_GAS_CAP};
use chelek_literals::gas::{estimate, founders, most, receipt, Act, Coin, Hours, Receipt, BOOKING_CAPPED, BOOKING_FIRST, BOOKING_LATER};
use chelek_literals::json::{read, In};

fn book() -> In {
    let at = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tools/stand/gasbook.json");
    read(&std::fs::read(&at).unwrap_or_else(|e| panic!("{}: {e}", at.display()))).expect("the kept measurements read")
}

fn n(v: &In, path: &[&str]) -> u64 {
    match path.iter().try_fold(v, |v, k| v.get(k)) {
        Some(In::Int(n)) => u64::try_from(*n).expect("a count"),
        other => panic!("{path:?}: {other:?}"),
    }
}

#[test]
fn every_crowd_a_page_names_is_the_one_measured_on_the_contracts() {
    let book = book();
    let gates = book.get("gates").and_then(In::as_arr).expect("gates");
    let acts: [(&str, Act); 5] = [
        ("创立,全周,与部署、开簿合成一笔", Act::Found(Hours::AllWeek)),
        ("注资的执行,平常币", Act::ExecuteFunding(Coin::Plain)),
        ("注资的执行,代理结构的币", Act::ExecuteFunding(Coin::Proxied)),
        ("增发的执行,不收款", Act::ExecuteIssue),
        ("增发的执行,收款,代理结构的币", Act::ExecutePricedIssue(Coin::Proxied)),
    ];
    assert_eq!(gates.len(), acts.len());
    for (g, (name, act)) in gates.iter().zip(acts) {
        assert_eq!(g.get("gate").and_then(In::as_str), Some(name));
        assert_eq!((n(g, &["cap"]), most(act, TX_GAS_CAP)), (TX_GAS_CAP, n(g, &["at"])), "{name}: victim: a company told its contribution fits, whose execution no chain takes");
        for side in ["within", "over"] {
            let (people, least) = (n(g, &[side, "n"]), n(g, &[side, "least"]));
            assert!(estimate(act, people).abs_diff(least) * 1_000 <= least * 3, "{name}: {people} people cost {least}, the line says {}", estimate(act, people));
        }
    }
    assert_eq!(founders(TX_GAS_CAP), n(&gates[0], &["at"]), "the fewest of the three schedules");
}

#[test]
fn each_shape_of_a_merged_transaction_was_measured() {
    let book = book();
    let rows = book.get("rows").and_then(In::as_arr).expect("rows");
    for merged in ["入账加执行", "入账加过户", "入账加增发", "解冻加退回"] {
        assert!(rows.iter().any(|r| r.get("group").and_then(In::as_str) == Some("合笔") && r.get("action").and_then(In::as_str) == Some(merged)), "{merged}");
    }
}

#[test]
fn a_coin_no_table_lists_is_weighed_as_the_heavier() {
    let of = |n: &chelek_literals::constants::Network, s: &str| n.tokens.iter().find(|t| t.symbol == s).map(|t| form_of(n.chain_id, &t.address.to_lowercase()));
    assert_eq!(of(&NETWORK_OP, "USDC"), Some(Coin::Proxied));
    assert_eq!((of(&NETWORK_OP, "WETH"), of(&NETWORK_ARBITRUM, "WETH")), (Some(Coin::Plain), Some(Coin::Proxied)), "one symbol, two contracts");
    assert_eq!(of(&NETWORK_MAINNET, "DAI"), Some(Coin::Plain));
    assert_eq!([(10, "0x0000000000000000000000000000000000000001"), (31_337, "0x0b2C639c533813f4Aa9D7837CAf62653d097Ff85")].map(|(c, a)| form_of(c, a)), [Coin::Proxied; 2], "victim: a company of 540 whose own coin is costlier than the plainest");
}

#[test]
fn what_a_sheet_says_before_a_receipt_is_signed_covers_what_was_measured() {
    let book = book();
    let rows = book.get("rows").and_then(In::as_arr).expect("rows");
    let least = |group: &str, action: &str, how: &str| {
        let is = |r: &&In| [("group", group), ("action", action), ("how", how)].iter().all(|(k, v)| r.get(k).and_then(In::as_str) == Some(v));
        rows.iter().find(is).map(|r| n(r, &["least"])).unwrap_or_else(|| panic!("{action} {how}"))
    };
    let booked = ["该币第一次", "其后", "留成设着上限"].map(|h| least("钱", "入账", &format!("{h},代理结构的币")));
    assert_eq!(booked, [BOOKING_FIRST, BOOKING_LATER, BOOKING_CAPPED]);
    for (action, entry) in [("入账加过户", Receipt::ReleasePaying), ("入账加增发", Receipt::MintPaying)] {
        for signers in [1, 8] {
            let measured = least("合笔", action, &format!("{signers} 位签收人,代理结构的币"));
            let said = (receipt(entry, signers) + BOOKING_FIRST) * 3 / 2;
            assert!(said > measured, "{action} by {signers}: victim: a buyer told less than his transaction may cost: {said} for {measured}");
        }
    }
}
