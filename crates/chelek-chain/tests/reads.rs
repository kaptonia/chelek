mod common;

use chelek_chain::fault::Fault;
use chelek_chain::finality::{self, Event, Fact, NotFinal, Stands};
use chelek_chain::logs::{self, Discovery, LogAsk, Topics};
use chelek_chain::multi::{self, Ask, Piece};
use chelek_chain::send::{self, Again, Deed};
use chelek_chain::seam::Upto;
use chelek_chain::table::{Indexes, Table};
use chelek_chain::transport::Auto;
use chelek_chain::{act, deploy, proof, read, recall, said, times, txs, view, Said};
use common::*;
use fakenode::{topic0, word, FLog, Final, MULTICALL3, ORACLE};

const FOUNDED: &str = "Founded(bytes32,uint256,uint256,uint256,address,address)";

fn founded() -> [Discovery; 1] {
    [Discovery { topics: Topics::of(&[topic0(FOUNDED)]).expect("kinds"), from: 1 }]
}

fn deed(to: [u8; 20], value: u128, data: &[u8]) -> Deed {
    Deed { to, value, data: data.to_vec(), strict: None, keys: Vec::new(), again: Again::Same, urgent: false, by: "person".into() }
}

#[test]
fn without_an_index_nobody_is_asked_who_founded_what() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]);
    assert!(s.net().has_index().is_none(), "the question is not even made");
    assert!(s.nodes.iter().all(|n| n.asked().is_empty()));
}

#[test]
fn an_index_that_leaves_one_out_or_makes_one_up() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]).with_index(100);
    let tx = s.w().log(COMPANY, &[topic0(FOUNDED)], &[], 40);
    let net = s.net();
    let idx = s.index.as_ref().expect("an index");
    let found = |net: &chelek_chain::Net| {
        let at = view::height(net).expect("a height");
        logs::found(&net.has_index().expect("indexed"), &founded(), at)
    };
    {
        let _doing = s.open();
        assert_eq!(found(&net).expect("found")[0].len(), 1);
    }
    let real = s.w().logs[0].clone();
    idx.adds(FLog { data: word(7), index: 9, ..real.clone() });
    {
        let _doing = s.open();
        let why = found(&net).expect_err("not what the receipt says");
        assert!(matches!(&why, Fault::LogIndex(_)) && said::words(&why, "x", "x").0.starts_with("日志索引节点读取失败"), "{why:?}");
    }
    let doing = s.open();
    let at = view::height(&net).expect("a height");
    let kinds = Topics::of(&[topic0(FOUNDED)]).expect("kinds");
    let read = logs::of(&doing, &net, &[COMPANY], &kinds, 1, at, &mut |_| true).expect("the nodes are asked instead");
    assert_eq!(read.logs.iter().map(|l| l.tx).collect::<Vec<_>>(), [tx], "victim: a holder whose book shows a payment that never was");
}

#[test]
fn a_node_that_keeps_no_old_receipts_is_named_and_the_index_is_not_blamed() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]).with_index(100);
    s.w().log(COMPANY, &[topic0(FOUNDED)], &[], 40);
    for n in &s.nodes {
        n.keeps_receipts_from(90);
    }
    let net = s.net();
    let _doing = s.open();
    let at = view::height(&net).expect("a height");
    let why = logs::found(&net.has_index().expect("indexed"), &founded(), at).expect_err("cannot be checked");
    let (zh, en) = said::words(&why, "OP", "OP");
    assert!(zh.contains("缺少较早的交易记录 · 请更换节点") && en.contains("has no record of older transactions"), "victim: one who changes the index, and the node that is short stays: {zh}");
}

#[test]
fn one_node_that_threw_its_old_receipts_away_does_not_hide_what_the_other_vouches_for() {
    let _one = alone();
    for short in [0, 1] {
        let s = Scene::new(OP, &[100, 100]).with_index(100);
        s.w().log(COMPANY, &[topic0(FOUNDED)], &[], 40);
        s.nodes[short].keeps_receipts_from(90);
        s.nodes[1 - short].slow(std::time::Duration::from_millis(20));
        let net = s.net();
        let _doing = s.open();
        let at = view::height(&net).expect("a height");
        let got = logs::found(&net.has_index().expect("indexed"), &founded(), at).expect("the other holds it");
        assert_eq!(got[0].len(), 1, "victim: a holder on a test chain whose factory table has one node that keeps a month of receipts, told no company was found");
    }
}

#[test]
fn an_index_that_leaves_one_out_and_is_refuted_at_one_node_is_not_taken_at_the_other() {
    let _one = alone();
    for doubter in [0, 1] {
        let s = Scene::new(OP, &[100, 100]).with_index(100);
        let old = s.w().log(COMPANY, &[topic0(FOUNDED)], &[], 40);
        let out = s.w().log(COMPANY, &[topic0(FOUNDED)], &[], 95);
        s.index.as_ref().expect("an index").leaves_out(out);
        s.nodes[doubter].keeps_receipts_from(90);
        s.nodes[doubter].slow(std::time::Duration::from_millis(20));
        let net = s.net();
        let doing = s.open();
        let at = view::height(&net).expect("a height");
        let hex = |b: &[u8]| chelek::hexfmt::encode(b);
        let table = Table::new(OP, s.urls()).expect("a table").with_indexes(Indexes::written(OP, &[&s.index.as_ref().expect("an index").url()]));
        let once = LogAsk { addrs: vec![hex(&COMPANY)], topics: vec![vec![hex(&topic0(FOUNDED))]], from: 1, to: Upto::Block(at.block()) };
        let why = read::logs_asked_whole(&Auto, &table, &once).expect_err("one says one payment, the other two");
        assert!(matches!(&why, Fault::Disagree(d) if s.nodes.iter().all(|n| d.contains(n.url().rsplit(':').next().expect("a port")))), "{why:?}");
        let kinds = Topics::of(&[topic0(FOUNDED)]).expect("kinds");
        let got = logs::of(&doing, &net, &[COMPANY], &kinds, 1, at, &mut |_| true).expect("the nodes are asked themselves");
        assert_eq!(got.logs.iter().map(|l| l.tx).collect::<Vec<_>>(), [old, out], "victim: a holder whose book is short of one payment because the index had not heard of it");
    }
}

#[test]
fn two_nodes_whose_receipts_differ_do_not_vouch_for_the_index() {
    let _one = alone();
    for liar in [0, 1] {
        let s = Scene::new(OP, &[100, 100]).with_index(100);
        let tx = s.w().log(COMPANY, &[topic0(FOUNDED)], &[], 40);
        s.nodes[liar].lies("eth_getTransactionReceipt", &chelek::hexfmt::encode(&tx), &format!("{{\"logs\":[],\"status\":\"0x1\",\"blockNumber\":\"0x28\",\"transactionHash\":\"{}\"}}", chelek::hexfmt::encode(&tx)));
        s.nodes[liar].slow(std::time::Duration::from_millis(20));
        let net = s.net();
        let _doing = s.open();
        let at = view::height(&net).expect("a height");
        let why = logs::found(&net.has_index().expect("indexed"), &founded(), at).expect_err("one says there is none");
        assert!(matches!(&why, Fault::Disagree(d) if d.contains(&s.urls()[liar].trim_start_matches("http://").to_string())), "{why:?}");
    }
}

#[test]
fn a_question_the_index_does_not_hold_is_refused_whole_and_asked_apart_answers() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]).with_index(100);
    s.index.as_ref().expect("an index").refuses_what_it_does_not_hold();
    s.w().log(COMPANY, &[topic0(FOUNDED)], &[], 40);
    let net = s.net();
    let _doing = s.open();
    let at = view::height(&net).expect("a height");
    let indexed = net.has_index().expect("indexed");
    let mixed = [Discovery { topics: Topics::of(&[topic0(FOUNDED), topic0("Opened(address,address)")]).expect("kinds"), from: 1 }];
    assert!(matches!(logs::found(&indexed, &mixed, at), Err(Fault::LogIndex(_))));
    assert_eq!(logs::found(&indexed, &founded(), at).expect("found")[0].len(), 1);
}

#[test]
fn an_address_without_code_is_left_out_and_with_none_left_nothing_is_asked() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]);
    s.w().log(COMPANY, &[topic0(FOUNDED)], &[], 40);
    let net = s.net();
    let doing = s.open();
    let at = view::height(&net).expect("a height");
    let kinds = Topics::of(&[topic0(FOUNDED)]).expect("kinds");
    let read = logs::of(&doing, &net, &[COMPANY, [0xdd; 20]], &kinds, 1, at, &mut |_| true).expect("read");
    assert_eq!(read.logs.len(), 1);
    assert!(s.nodes.iter().flat_map(|n| n.asked()).filter(|(m, _)| m == "eth_getLogs").all(|(_, p)| !p.contains(&"dd".repeat(20))));
    let before = s.nodes.iter().map(|n| n.count("eth_getLogs")).sum::<usize>();
    let none = logs::of(&doing, &net, &[[0xdd; 20]], &kinds, 1, at, &mut |_| true).expect("read");
    assert!(none.logs.is_empty() && none.complete());
    assert_eq!(s.nodes.iter().map(|n| n.count("eth_getLogs")).sum::<usize>(), before, "victim: one whose company has no book yet, for whom every event of the chain is asked");
}

#[test]
fn one_node_that_lies_is_told_of_and_outvoted_by_two() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100, 100]);
    s.w().view(COMPANY, b"who", 1, word(1));
    s.nodes[1].lies("eth_call", "0x77686f", &format!("\"0x{}\"", "22".repeat(32)));
    let urls = s.urls();
    {
        let net = s.net_of(&urls[..2]);
        let _doing = open_on(&net, None, NOW);
        let at = view::height(&net).expect("a height");
        let got = view::call(&net, &COMPANY, b"who", at);
        assert!(matches!(&got, Said::Unread(Fault::Disagree(d)) if urls[..2].iter().all(|u| d.contains(u.as_str()))), "{got:?}");
    }
    let net = s.net();
    let _doing = s.open();
    let at = view::height(&net).expect("a height");
    assert!(matches!(view::call(&net, &COMPANY, b"who", at), Said::Yes(b, _) if b == word(1)));
}

#[test]
fn a_refusal_is_said_by_two_and_a_lone_no_is_no_answer() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]);
    let no = r#"{"code":3,"message":"execution reverted","data":"0xfaf69c57"}"#;
    s.w().refuse(COMPANY, b"act", 1, no);
    let net = s.net();
    let _doing = s.open();
    let at = view::height(&net).expect("a height");
    assert!(matches!(view::preview(&net, &ME, &deed(COMPANY, 0, b"act"), at), Said::No(r, _) if r.data == [0xfa, 0xf6, 0x9c, 0x57]));
    assert!(matches!(view::code(&net, &[9; 20], at), Said::No((), _)));
    s.nodes[1].off(true);
    let alone_net = s.net_of(&s.urls()[..1]);
    let at = view::height(&alone_net).expect("a height");
    assert!(at.single());
    assert!(matches!(view::preview(&alone_net, &ME, &deed(COMPANY, 0, b"act"), at), Said::Unread(Fault::Unread(_))), "victim: one told the transaction will fail on one node's word");
    assert!(matches!(view::code(&alone_net, &[9; 20], at), Said::Unread(_)), "victim: one told a company does not exist because their one node is on another branch");
    assert!(view::code(&alone_net, &COMPANY, at).single(), "what one node does have is taken, and marked");
}

#[test]
fn a_call_that_failed_in_its_block_is_run_again_as_the_chain_stood_before_it() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]);
    s.w().refuse(COMPANY, b"act", 1, r#"{"code":3,"message":"execution reverted","data":"0xfaf69c57"}"#);
    s.w().view(COMPANY, b"act", 90, word(1));
    let net = s.net();
    let _doing = s.open();
    let before = |landed| view::preview_before(&net, &ME, &deed(COMPANY, 0, b"act"), landed);
    assert!(matches!(before(90), Said::No(r, _) if r.data == [0xfa, 0xf6, 0x9c, 0x57]), "victim: one told why their transaction failed by a state that has since changed");
    assert!(matches!(before(91), Said::Yes(b, _) if b == word(1)));
    assert!(matches!(before(0), Said::Unread(_)));
    for said in ["missing trie node 3f (path ) state 0x1 is not available", "historical state unavailable", "state at block #89 is pruned", "distance to target block exceeds maximum proof window", "header not found"] {
        for n in &s.nodes {
            n.honest();
            n.lies("eth_call", "0x59", &format!(r#"error:{{"code":-32000,"message":"{said}"}}"#));
        }
        let got = before(90);
        assert!(matches!(got, Said::Unread(_)), "{said}: victim: one whose node keeps no old states, told the reason of another moment: {got:?}");
    }
    s.nodes.iter().for_each(|n| n.honest());
    s.nodes[1].lies("eth_call", "0x59", r#"error:{"code":-32000,"message":"historical state unavailable"}"#);
    assert!(matches!(before(90), Said::Unread(_)), "one node's no is no answer here either");
}

#[test]
fn a_token_refuses_in_its_own_words_and_that_is_not_a_failed_reading() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]);
    s.nodes[0].lies("eth_call", "0x757364", r#"error:{"code":-32000,"message":"invalid opcode: INVALID"}"#);
    s.nodes[1].lies("eth_call", "0x757364", r#"error:{"code":-32003,"message":"EVM error: InvalidFEOpcode"}"#);
    s.w().refuse(COMPANY, b"bal", 1, r#"{"code":-32000,"message":"insufficient balance"}"#);
    let net = s.net();
    let _doing = s.open();
    let at = view::height(&net).expect("a height");
    assert!(matches!(view::preview(&net, &ME, &deed(COMPANY, 0, b"usd"), at), Said::No(r, _) if r.data.is_empty()));
    assert!(matches!(view::preview(&net, &ME, &deed(COMPANY, 0, b"bal"), at), Said::No(..)), "victim: one whose token balance is short, told to buy ETH");
}

#[test]
fn a_batch_is_split_until_the_piece_that_spoils_it_stands_alone() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]);
    s.w().code.insert(MULTICALL3, (0, vec![0x60]));
    for i in 0..150u64 {
        s.w().view(COMPANY, &word(i), 1, word(i * 2));
    }
    s.w().refuse(COMPANY, &word(7), 1, r#"{"code":3,"message":"execution reverted","data":"0x01020304"}"#);
    let asks: Vec<Ask> = (0..150).map(|i| Ask { to: COMPANY, data: word(i), gas: 20_000 }).collect();
    let net = s.net();
    {
        let _doing = s.open();
        let at = view::height(&net).expect("a height");
        let got = multi::read(&net, &asks, at).expect("read");
        assert!(got.iter().enumerate().all(|(i, g)| match g {
            Said::Yes(b, _) => i != 7 && *b == word(i as u64 * 2),
            Said::No(r, _) => i == 7 && r.data == [1, 2, 3, 4],
            _ => false,
        }));
        assert!(s.nodes.iter().all(|n| n.count("eth_call") <= 2), "two batches, not a hundred and fifty questions");
    }
    for n in &s.nodes {
        n.lies("eth_call", &"82ad56cb".to_string(), r#"error:{"code":-32000,"message":"execution aborted (timeout = 5s)"}"#);
    }
    {
        let _doing = s.open();
        let at = view::height(&net).expect("a height");
        let got = multi::read(&net, &asks[..4], at).expect("read");
        assert!(got.iter().enumerate().all(|(i, g)| matches!(g, Said::Yes(b, _) if *b == word(i as u64 * 2))));
    }
    let bare = Scene::new(8453, &[100, 100]);
    bare.w().view(COMPANY, &word(1), 1, word(5));
    let net = bare.net();
    let _doing = bare.open();
    let at = view::height(&net).expect("a height");
    let got = multi::read(&net, &asks[1..3], at).expect("a chain without Multicall3");
    assert!(matches!(&got[0], Said::Yes(b, _) if *b == word(5)));
}

#[test]
fn a_receipt_carries_its_logs_and_two_places_say_the_same() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]);
    s.w().data_fee = 77;
    let tx = s.w().log(COMPANY, &[topic0(FOUNDED)], &word(3), 40);
    let net = s.net();
    let _doing = s.open();
    match txs::receipt(&net, &tx) {
        Said::Yes(r, two) => assert_eq!((r.ok, r.block, r.logs.len(), r.logs[0].data.clone(), r.data_fee, two.places()), (true, 40, 1, word(3), Some(77), 2)),
        other => panic!("{other:?}"),
    }
    assert!(matches!(txs::receipt(&net, &[1; 32]), Said::No((), _)));
    let both = txs::receipts(&net, &[tx, [1; 32]]);
    assert!(matches!((&both[0], &both[1]), (Said::Yes(..), Said::No(..))));
    assert!(matches!(txs::transaction(&net, &tx), Said::Yes(t, _) if t.to == Some(COMPANY) && t.block == Some(40)));
    let fake = s.w().logs[0].clone();
    s.nodes[1].lies("eth_getLogs", "", "[]");
    s.w().logs.push(FLog { index: 5, data: word(9), ..fake });
    assert!(matches!(txs::receipt(&net, &tx), Said::Yes(r, _) if r.logs.len() == 1), "pinned once read in one action");
}

#[test]
fn the_calls_inside_one_transaction_are_taken_apart() {
    let t = |to, input| txs::Tx { block: Some(1), from: ME, to, value: 0, input };
    let p = vec![Piece { to: COMPANY, may_fail: true, data: vec![1] }, Piece { to: [2; 20], may_fail: false, data: vec![2, 3] }];
    assert_eq!(txs::calls_of(&t(Some(MULTICALL3), multi::aggregate3(&p))), [(COMPANY, vec![1]), ([2; 20], vec![2, 3])]);
    assert_eq!(txs::calls_of(&t(Some(COMPANY), vec![9])), [(COMPANY, vec![9])]);
    assert_eq!(txs::calls_of(&t(None, vec![9])), []);
    let inner = Piece { to: MULTICALL3, may_fail: true, data: multi::aggregate3(&p) };
    let twice = Piece { to: MULTICALL3, may_fail: false, data: multi::aggregate3(&[inner, Piece { to: [3; 20], may_fail: true, data: vec![4] }]) };
    assert_eq!(txs::calls_of(&t(Some(MULTICALL3), multi::aggregate3(&[twice]))), [(COMPANY, vec![1]), ([2; 20], vec![2, 3]), ([3; 20], vec![4])], "victim: a seller whose buyer showed his receipt from two gatherings deep");
    let odd = Piece { to: MULTICALL3, may_fail: true, data: vec![1, 2] };
    assert_eq!(txs::calls_of(&t(Some(MULTICALL3), multi::aggregate3(&[odd]))), [(MULTICALL3, vec![1, 2])]);
}

#[test]
fn one_block_alone_is_asked_for_what_a_link_says_stood_there() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]);
    s.w().log(COMPANY, &[topic0(FOUNDED)], &word(3), 40);
    s.w().log([9; 20], &[topic0(FOUNDED)], &word(4), 41);
    let net = s.net();
    let _doing = s.open();
    let at = view::height(&net).expect("a height");
    let topics = Topics::of(&[topic0(FOUNDED)]).expect("named");
    let there = |who: &[u8; 20], block| logs::in_block(&net, who, &topics, block, at).map(|l| l.len());
    assert_eq!((there(&COMPANY, 40), there(&COMPANY, 41), there(&[8; 20], 40)), (Ok(1), Ok(0), Ok(0)), "victim: one whose link names a block where another company was founded");
    assert!(there(&COMPANY, 101).is_err(), "a block past this reading is not one with nothing in it");
    let asked: Vec<String> = s.nodes.iter().flat_map(|n| n.asked()).filter(|(m, _)| m == "eth_getLogs").map(|(_, p)| p).collect();
    assert!(!asked.is_empty() && asked.iter().all(|p| p.contains("\"fromBlock\":\"0x28\"") || p.contains("\"fromBlock\":\"0x29\"")), "{asked:?}");
}

#[test]
fn every_batch_of_what_is_asked_after_something_does_that_thing_first() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]);
    s.w().code.insert(MULTICALL3, (0, vec![0x60]));
    for i in 0..150u64 {
        s.w().view(COMPANY, &word(i), 1, word(i * 2));
    }
    s.w().view(COMPANY, b"book", 1, Vec::new());
    let asks: Vec<Ask> = (0..150).map(|i| Ask { to: COMPANY, data: word(i), gas: 20_000 }).collect();
    let first = [Ask { to: COMPANY, data: b"book".to_vec(), gas: 200_000 }];
    let net = s.net();
    {
        let _doing = s.open();
        let at = view::height(&net).expect("a height");
        let got = multi::read_after(&net, &first, &asks, at).expect("read");
        assert!(got.led && got.rows.len() == 150 && got.rows.iter().enumerate().all(|(i, g)| matches!(g, Said::Yes(b, _) if *b == word(i as u64 * 2))));
        let batches: Vec<String> = s.nodes[0].asked().into_iter().filter(|(m, _)| m == "eth_call").map(|(_, p)| p).collect();
        assert!(batches.len() == 2 && batches.iter().all(|p| p.contains("626f6f6b")), "victim: the holders past the first hundred, told they are owed less than those before them");
    }
    s.w().refuse(COMPANY, b"book", 1, r#"{"code":3,"message":"execution reverted"}"#);
    let _doing = s.open();
    let at = view::height(&net).expect("a height");
    let got = multi::read_after(&net, &first, &asks[..1], at).expect("read");
    assert!(!got.led && matches!(&got.rows[0], Said::Yes(b, _) if *b == word(0)), "what could not be done first is told");
    let bare = Scene::new(8453, &[100, 100]);
    bare.w().view(COMPANY, &word(1), 1, word(5));
    let net = bare.net();
    let _doing = bare.open();
    let at = view::height(&net).expect("a height");
    let got = multi::read_after(&net, &first, &asks[1..2], at).expect("a chain without Multicall3");
    assert!(!got.led && matches!(&got.rows[0], Said::Yes(b, _) if *b == word(5)));
}

#[test]
fn block_times_are_read_together_and_the_old_ones_kept() {
    let _one = alone();
    let dir = scratch("times");
    shelf(&dir);
    let room = chelek_chain::kept::Sealed(dir.clone());
    let s = Scene::new(OP, &[2_000, 2_000]);
    let net = s.net();
    let want = |b: u64| 1_700_000_000 + b * 2;
    {
        let _doing = s.open();
        let at = view::height(&net).expect("a height");
        let got = times::of(&net, &[1_999, 5, 6, 5, 2_001], at, Some(&room));
        assert_eq!(got.iter().map(|(b, t)| (*b, t.yes().copied())).collect::<Vec<_>>(), [(5, Some(want(5))), (6, Some(want(6))), (1_999, Some(want(1_999))), (2_001, None)]);
    }
    for n in &s.nodes {
        n.forget_asked();
    }
    let _doing = s.open();
    let at = view::height(&net).expect("a height");
    assert!(times::of(&net, &[5, 6, 1_999], at, Some(&room)).iter().all(|(b, t)| t.yes() == Some(&want(*b))));
    let asked: Vec<String> = s.nodes.iter().flat_map(|n| n.asked()).filter(|(m, _)| m == "eth_getBlockByNumber").map(|(_, p)| p).collect();
    assert!(!asked.is_empty() && asked.iter().all(|p| p.contains("0x7cf")), "only the one near the head is asked again: {asked:?}");
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn a_proof_of_a_slot_and_the_time_of_the_head() {
    let _one = alone();
    let s = Scene::new(1, &[100, 100]);
    s.w().storage.insert((COMPANY, [1; 32]), [4; 32]);
    let net = s.net();
    let _doing = s.open();
    let at = view::height(&net).expect("a height");
    assert_eq!(view::now(&net, at), Ok(1_700_000_200));
    assert!(matches!(view::slot(&net, &COMPANY, [1; 32], at), Said::Yes(x, _) if x == [4; 32]));
    assert!(matches!(proof::storage(&net, &COMPANY, &[0; 32], 100), Said::Yes(p, _) if p.root == [7; 32] && p.nodes == [vec![0xf8, 0]] && p.value == [1]));
    let other = Scene::new(OP, &[5, 5]);
    assert!(matches!(view::code(&other.net(), &COMPANY, at), Said::Unread(Fault::Usage(_))), "a height of one chain does not read another");
}

fn fact(s: &Scene, block: u64) -> Fact {
    let topics = vec![topic0("Locked(uint256,bytes32,address,address,uint256,address,uint256)"), [0; 32], [8; 32]];
    s.w().view(COMPANY, b"lockOf", block, word(5));
    let tx = s.w().log(COMPANY, &topics, &word(5), block);
    Fact { tx, events: vec![Event { address: COMPANY, topics, data: word(5) }], views: vec![Stands { to: COMPANY, data: b"lockOf".to_vec(), reads: word(5) }] }
}

#[test]
fn what_cannot_be_undone_stands_on_two_hosts_and_none_that_differs() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]);
    let f = fact(&s, 80);
    for n in &s.nodes {
        n.finalized(Final::At(90));
    }
    let net = s.net();
    {
        let doing = s.open();
        let made = finality::stand(&net, std::slice::from_ref(&f)).expect("it stands");
        assert_eq!((made.chain(), made.at(), made.through(), made.of(&f.tx), made.holds()), (OP, 100, 90, true, true));
        drop(doing);
        let _next = s.open();
        assert!(!made.holds(), "good for the one action it was made in");
    }
    for n in &s.nodes {
        n.finalized(Final::At(79));
    }
    let stand = |net: &chelek_chain::Net, f: &Fact| {
        let _doing = open_on(net, None, NOW);
        finality::stand(net, std::slice::from_ref(f)).map(|_| ())
    };
    assert_eq!(stand(&net, &f), Err(NotFinal::Waiting { chain: OP, block: 80, through: 79 }), "victim: a seller whose seats on the other chains are held for a payment a reorganisation takes back");
    for n in &s.nodes {
        n.finalized(Final::At(90));
    }
    let wrong = Fact { events: vec![Event { data: word(6), ..f.events[0].clone() }], ..f.clone() };
    assert!(matches!(stand(&net, &wrong), Err(NotFinal::Unlike { .. })));
    assert!(matches!(stand(&net, &Fact { events: Vec::new(), ..f.clone() }), Err(NotFinal::Unread(Fault::Usage(_)))));
    let one_host = s.net_of(&[format!("{}/a", s.nodes[0].url()), format!("{}/b", s.nodes[0].url())]);
    assert_eq!(stand(&one_host, &f), Err(NotFinal::OneAnswer { chain: OP }), "two paths of one host are one");
    s.nodes[1].finalized(Final::Unknown);
    assert_eq!(stand(&net, &f), Err(NotFinal::OneAnswer { chain: OP }));
    s.nodes[0].finalized(Final::Unknown);
    let why = stand(&net, &f).expect_err("no node knows the word");
    assert!(matches!(&why, NotFinal::Unread(Fault::Unread(_))), "not brought down to the head: {why:?}");
}

#[test]
fn a_third_node_that_says_otherwise_stops_what_cannot_be_undone_and_is_named() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100, 100]);
    let f = fact(&s, 80);
    let urls = s.urls();
    s.nodes[1].lies("eth_call", "0x6c6f636b4f66", &format!("\"0x{}\"", "33".repeat(32)));
    let net = s.net();
    let _doing = s.open();
    let at = view::height(&net).expect("a height");
    assert!(matches!(view::call(&net, &COMPANY, b"lockOf", at), Said::Yes(b, _) if b == word(5)), "an ordinary reading goes by the two");
    assert_eq!(finality::stand(&net, &[f]).map(|_| ()), Err(NotFinal::Differ { chain: OP, node: urls[1].clone() }), "victim: a buyer whose two nodes are one company's, and who does not see that the third says otherwise");
}

#[test]
fn the_final_height_counts_one_host_once() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]);
    s.nodes[0].finalized(Final::At(100));
    s.nodes[1].finalized(Final::At(90));
    let net = s.net_of(&[format!("{}/a", s.nodes[0].url()), format!("{}/b", s.nodes[0].url()), s.nodes[1].named()]);
    let _doing = open_on(&net, None, NOW);
    assert_eq!(finality::height(&net), Ok(90), "victim: a buyer who signs on a height one company alone has said");
}

#[test]
fn a_price_is_half_as_much_again_under_one_transaction_s_line_and_with_the_fee_for_mainnet_data() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]);
    s.w().code.insert(ORACLE, (0, vec![0x60]));
    s.w().data_fee = 1_234;
    s.w().gas = Ok(12_000_000);
    let net = s.net();
    let priced = |net: &chelek_chain::Net, d: &Deed| {
        let _doing = open_on(net, None, NOW);
        let at = view::height(net).expect("a height");
        send::price(net, &ME, d, at)
    };
    let d = deed(COMPANY, 0, b"act");
    match priced(&net, &d) {
        Said::Yes(p, _) => {
            assert_eq!((p.estimate, p.limit, p.data_fee, p.at), (12_000_000, 16_777_216, 1_234, 100));
            assert_eq!(p.cap_wei(), 16_777_216 * u128::from(p.max_fee) + 1_234);
        }
        other => panic!("{other:?}"),
    }
    let oracle: Vec<String> = s.nodes.iter().flat_map(|n| n.asked()).filter(|(_, p)| p.contains("420000000000000000000000000000000000000f")).map(|(_, p)| p).collect();
    assert!(!oracle.is_empty() && oracle.iter().all(|p| p.contains("\"0x64\"")), "asked at the height of this reading: {oracle:?}");
    s.w().gas = Ok(16_777_217);
    let why = priced(&net, &d);
    assert!(matches!(&why, Said::Unread(f) if said::named(f).name == "E_TX_OVER_GAS"), "{why:?}");
    s.w().gas = Err(r#"{"code":3,"message":"execution reverted","data":"0x01020304"}"#.into());
    assert!(matches!(priced(&net, &d), Said::No(r, _) if r.data == [1, 2, 3, 4]));
    s.w().gas = Ok(50_000);
    for n in &s.nodes {
        n.lies("eth_call", "420000000000000000000000000000000000000f", r#"error:{"code":-32000,"message":"missing trie node"}"#);
    }
    assert!(matches!(priced(&net, &d), Said::Unread(f) if said::named(&f).name == "E_L1_FEE"), "victim: one told it costs less than it does");
}

#[test]
fn a_batch_is_weighed_as_if_no_piece_may_fail_and_sent_as_if_any_may() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100]);
    let net = s.net();
    let _doing = s.open();
    let at = view::height(&net).expect("a height");
    let d = Deed { strict: Some(b"strict".to_vec()), ..deed(COMPANY, 0, b"loose") };
    assert!(matches!(send::price(&net, &ME, &d, at), Said::Yes(..)));
    let weighed: Vec<String> = s.nodes.iter().flat_map(|n| n.asked()).filter(|(m, _)| m == "eth_estimateGas").map(|(_, p)| p).collect();
    assert!(!weighed.is_empty() && weighed.iter().all(|p| p.contains("0x737472696374")), "{weighed:?}");
}

#[test]
fn several_chains_are_read_side_by_side_and_one_that_fails_spoils_no_other() {
    let _one = alone();
    let (a, b) = (Scene::new(OP, &[10, 10]), Scene::new(1, &[20, 20]));
    for n in &b.nodes {
        n.off(true);
    }
    let _doing = act::open(act::Given { nets: vec![a.net(), b.net()], now: NOW, ..Default::default() }).expect("opened");
    let mut landed = Vec::new();
    let got = act::each_chain(vec![a.net(), b.net()], None, |n| view::height(n).map(|h| h.block()), |c, r| landed.push((c, r.is_ok())));
    assert_eq!(got.iter().map(|(c, r)| (*c, r.as_ref().ok().copied())).collect::<Vec<_>>(), [(OP, Some(10)), (1, None)]);
    landed.sort();
    assert_eq!(landed, [(1, false), (OP, true)]);
    assert!(act::entry(|| true));
}

#[test]
fn the_numbers_read_last_answer_without_a_node() {
    let _one = alone();
    let mut s = recall::Store::fresh(OP);
    s.set_head(9, 100, chelek_chain::read::Agreement::Agreed, 2);
    let table = chelek_chain::table::Table::new(OP, vec!["http://127.0.0.1:9".into()]).expect("a table");
    let book = recall::Recall::over(std::sync::Arc::new(s));
    let got = recall::within(&book, || chelek_chain::read::height(&chelek_chain::transport::Auto, &table)).expect("kept");
    assert_eq!((got.0, got.1.endpoints), (9, 2));
    let none = recall::within(&book, || chelek_chain::read::balance(&chelek_chain::transport::Auto, &table, &format!("0x{}", "ab".repeat(20)), chelek_chain::seam::TAG_LATEST));
    assert!(matches!(none, Err(Fault::Unread(_))) && book.missed());
    assert!(deploy::gas_cap(OP) > 0);
}
