mod common;

use std::time::Duration;

use chelek_chain::fault::Fault;
use chelek_chain::kept::{Logs, Sealed};
use chelek_chain::logs::{self, Discovery, Topics};
use chelek_chain::multi::{self, Ask};
use chelek_chain::{act, floor, said, view, Said};
use common::*;
use fakenode::{topic0, word, Relay, MULTICALL3};

const STATE: &[u8] = b"stat";

#[test]
fn one_two_nodes_two_blocks_apart_are_read_at_the_block_both_have() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 98]);
    s.w().view(COMPANY, STATE, 1, word(0));
    s.w().view(COMPANY, STATE, 99, word(1));
    s.w().code.insert(MULTICALL3, (0, vec![0x60]));
    s.w().log(COMPANY, &[topic0("Finalized(uint256)"), [0; 32]], &[], 97);
    let net = s.net();
    let doing = s.open();
    let at = view::height(&net).expect("a height");
    assert_eq!((at.block(), at.single()), (98, false));
    assert!(matches!(view::call(&net, &COMPANY, STATE, at), Said::Yes(b, two) if b == word(0) && two.places() == 2), "victim: a holder shown a motion as carried out by one node and pending by the other");
    let many = multi::read(&net, &[Ask { to: COMPANY, data: STATE.to_vec(), gas: 1 }, Ask { to: COMPANY, data: b"none".to_vec(), gas: 1 }], at).expect("read");
    assert!(matches!(&many[0], Said::Yes(b, _) if *b == word(0)));
    assert!(matches!(view::balance(&net, &ME, at), Said::Yes(..)));
    let read = logs::of(&doing, &net, &[COMPANY], &Topics::of(&[topic0("Finalized(uint256)")]).expect("topics"), 1, at, &mut |_| true).expect("logs");
    assert_eq!((read.logs.len(), read.through, read.complete()), (1, Some(98), true));
    for (_, p) in s.nodes[1].asked() {
        assert!(!p.contains("\"0x63\"") && !p.contains("\"0x64\""), "the node behind was asked for a block it has not: {p}");
    }
    drop(doing);
    s.nodes[0].head(300);
    let _doing = s.open();
    let why = view::height(&net).expect_err("too far apart");
    assert!(why.detail().contains("behind") || why.detail().contains(said::NOT_REACHED), "{why:?}");
}

#[test]
fn two_what_was_just_written_is_read_back_and_never_from_before_it() {
    let _one = alone();
    let s = Scene::new(OP, &[50, 50]);
    let net = s.net();
    let _doing = s.open();
    assert_eq!(view::height(&net).expect("before").block(), 50);
    let tx = {
        let mut w = s.w();
        w.view(COMPANY, STATE, 1, word(0));
        w.view(COMPANY, STATE, 51, word(1));
        w.log(COMPANY, &[topic0("Affirmed(uint256,address)")], &[], 51)
    };
    s.nodes[0].head(51);
    s.nodes[1].climbs(1, 51);
    assert_eq!(floor::seen(&net, tx, Duration::ZERO), Ok(51));
    let at = view::height(&net).expect("after");
    assert_eq!((at.block(), at.single()), (51, false), "it waits for the second node too");
    assert!(matches!(view::call(&net, &COMPANY, STATE, at), Said::Yes(b, _) if b == word(1)), "victim: one who has just affirmed and is offered to affirm again");
}

#[test]
fn three_another_process_reads_no_earlier_than_what_this_one_wrote() {
    let _one = alone();
    let dir = scratch("floor");
    let s = Scene::new(OP, &[45, 45]);
    s.w().view(COMPANY, STATE, 1, word(0));
    s.w().view(COMPANY, STATE, 51, word(1));
    let net = s.net();
    floor::keep(&shelf(&dir), &pen(&dir), OP, 51, NOW).expect("kept");
    for n in &s.nodes {
        n.climbs(1, 52);
    }
    {
        let doing = open_on(&net, Some(shelf(&dir)), NOW + 60);
        assert_eq!(doing.floor_unread(), None);
        let at = view::height(&net).expect("a height");
        assert!(at.block() >= 51);
        assert!(matches!(view::call(&net, &COMPANY, STATE, at), Said::Yes(b, _) if b == word(1)));
    }
    for n in &s.nodes {
        n.head(45);
        n.climbs(0, 45);
    }
    {
        let _doing = open_on(&net, Some(shelf(&dir)), NOW + 60);
        let why = view::height(&net).expect_err("not there yet");
        assert!(matches!(&why, Fault::Unread(d) if d.starts_with(said::NOT_REACHED) && d.contains("http://")), "victim: one shown the state from before their own transaction: {why:?}");
    }
    let _doing = open_on(&net, Some(shelf(&dir)), NOW + 121);
    assert_eq!(view::height(&net).expect("no longer waited for").block(), 45);
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn three_more_what_another_person_says_is_waited_for_only_so_far() {
    let _one = alone();
    let s = Scene::new(OP, &[50, 50]);
    let net = s.net();
    let _doing = s.open();
    let tx = s.w().log(COMPANY, &[topic0("Proposed(uint256,address,bytes32,bytes32,uint256,uint256,bool)")], &[], 51);
    let why = floor::seen(&net, tx, Duration::from_secs(4)).expect_err("not there");
    assert_eq!(said::words(&why, "OP Mainnet", "OP Mainnet").0, "OP Mainnet 节点尚未同步到该交易 · 请稍后重试", "victim: one told the buyer has not paid while the node is one block behind");
    assert!(s.nodes[0].count("eth_getTransactionReceipt") >= 3, "asked again beat by beat");
    assert_eq!(floor::told(&net, 1_000_000), Ok(None), "a height far past the head is not waited for");
    assert_eq!(view::height(&net).expect("read as ever").block(), 50);
    assert_eq!(floor::told(&net, 51), Ok(Some(51)));
    for n in &s.nodes {
        n.head(51);
    }
    assert_eq!(view::height(&net).expect("the block told of").block(), 51);
}

fn moved(k: [u8; 20]) -> Topics {
    Topics::of(&[topic0("Transferred(address,address,uint256)"), topic0("FundingAccepted(address,address)"), topic0("BidPlaced(uint256,address,address,uint256,uint256,address,uint256)")]).expect("kinds").at(2, &[logs::indexed(&k)]).expect("placed")
}

#[test]
fn four_an_index_behind_the_nodes_is_waited_for_and_not_taken_for_none() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]).with_index(90);
    s.w().log(COMPANY, &[topic0("Transferred(address,address,uint256)"), [0; 32], logs::indexed(&ME)], &word(3), 95);
    let net = s.net();
    let idx = s.index.as_ref().expect("an index");
    idx.climbs(5);
    {
        let _doing = s.open();
        let at = view::height(&net).expect("a height");
        let got = logs::found(&net.has_index().expect("indexed"), &[Discovery { topics: moved(ME), from: 1 }], at).expect("found");
        assert_eq!(got[0].iter().map(|l| l.block).collect::<Vec<_>>(), [95], "victim: one given seats a minute ago, told no company was found");
    }
    idx.climbs(0);
    idx.head(90);
    {
        let _doing = s.open();
        let at = view::height(&net).expect("a height");
        let why = logs::found(&net.has_index().expect("indexed"), &[Discovery { topics: moved(ME), from: 1 }], at).expect_err("not caught up");
        assert!(matches!(why, Fault::LogIndex(_)), "{why:?}");
    }
    let doing = s.open();
    let at = view::height(&net).expect("a height");
    let read = logs::of(&doing, &net, &[COMPANY], &moved(ME), 1, at, &mut |_| true).expect("the nodes give the rest");
    assert_eq!((read.logs.len(), read.complete()), (1, true));
}

#[test]
fn five_a_node_that_refuses_wide_ranges_is_read_in_trips_and_goes_on_where_it_stopped() {
    let _one = alone();
    let dir = scratch("trips");
    let s = Scene::new(OP, &[600_000, 600_000]);
    for n in &s.nodes {
        n.widest(1_000);
    }
    for b in [5, 60_000, 300_000, 599_990] {
        s.w().log(COMPANY, &[topic0("Booked(address,uint256,uint256)")], &word(b), b);
    }
    let net = s.net();
    shelf(&dir);
    let open = || act::open(act::Given { nets: vec![net.clone()], keep: Some(std::sync::Arc::new(Logs(Sealed(dir.clone())))), now: NOW, ..Default::default() }).expect("opened");
    let kinds = Topics::of(&[topic0("Booked(address,uint256,uint256)")]).expect("kinds");
    let stopped_at = {
        let doing = open();
        let at = view::height(&net).expect("a height");
        let mut seen = Vec::new();
        let read = logs::of(&doing, &net, &[COMPANY], &kinds, 1, at, &mut |r| {
            seen.push((r.logs.len(), r.gaps.clone(), r.through));
            seen.len() < 2
        })
        .expect("read");
        assert_eq!(seen[0].0, 1, "the nearest stretch first: {seen:?}");
        assert!(!read.complete() && read.through.is_some_and(|t| t < 600_000), "victim: a holder told there is nothing earlier when the earlier part was not read: {read:?}");
        read.through.expect("some")
    };
    for n in &s.nodes {
        n.forget_asked();
    }
    let doing = open();
    let at = view::height(&net).expect("a height");
    let read = logs::of(&doing, &net, &[COMPANY], &kinds, 1, at, &mut |_| true).expect("read");
    assert_eq!(read.logs.iter().map(|l| l.block).collect::<Vec<_>>(), [5, 60_000, 300_000, 599_990]);
    assert!(read.complete() && read.through == Some(600_000));
    let earliest = s.nodes.iter().flat_map(|n| n.asked()).filter(|(m, _)| m == "eth_getLogs").filter_map(|(_, p)| u64::from_str_radix(p.split("\"fromBlock\":\"0x").nth(1)?.split('"').next()?, 16).ok()).min().expect("asked");
    assert!(earliest + 1_000 >= stopped_at.saturating_sub(128), "goes on from {stopped_at}, asked again from {earliest}");
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn five_one_block_no_node_can_read_does_not_leave_the_rest_read_in_narrow_trips() {
    let _one = alone();
    const DARK: u64 = 128_001;
    let s = Scene::new(OP, &[1_000_000, 1_000_000]);
    for b in [5, DARK, 500_000, 999_990] {
        s.w().log(COMPANY, &[topic0("Booked(address,uint256,uint256)")], &word(b), b);
    }
    let at_block = |asked: &str, k: &str| u64::from_str_radix(asked.split(&format!("\"{k}\":\"0x")).nth(1).and_then(|r| r.split('"').next()).unwrap_or(""), 16).ok();
    let relays: Vec<Relay> = s
        .urls()
        .iter()
        .map(|u| {
            Relay::changing(u, move |asked, said| {
                let (Some(from), Some(to)) = (at_block(asked, "fromBlock"), at_block(asked, "toBlock")) else { return Some(said) };
                let id = asked.split("\"id\":").nth(1)?.split([',', '}']).next()?;
                Some(if (from..=to).contains(&DARK) { format!(r#"{{"error":{{"code":-32000,"message":"missing trie node"}},"id":{id},"jsonrpc":"2.0"}}"#) } else { said })
            })
        })
        .collect();
    let net = s.net_of(&[relays[0].url(), relays[1].named()]);
    let doing = open_on(&net, None, NOW);
    let at = view::height(&net).expect("a height");
    let kinds = Topics::of(&[topic0("Booked(address,uint256,uint256)")]).expect("kinds");
    let read = logs::of(&doing, &net, &[COMPANY], &kinds, 1, at, &mut |_| true).expect("read");
    assert_eq!(read.logs.iter().map(|l| l.block).collect::<Vec<_>>(), [5, 500_000, 999_990]);
    assert!(matches!(read.gaps[..], [(DARK, to)] if to < DARK + 256), "{:?}", read.gaps);
    for r in &relays {
        let asked = r.heard().iter().filter(|b| b.contains("eth_getLogs")).count();
        assert!(asked < 200, "victim: a holder whose nodes lost one old block, and whose every reading asks them {asked} questions, more the longer the chain");
    }
}
