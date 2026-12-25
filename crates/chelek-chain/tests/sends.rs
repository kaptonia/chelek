mod common;

use std::path::PathBuf;
use std::sync::Mutex;
use std::time::Duration;

use chelek_chain::act::Doing;
use chelek_chain::fault::Fault;
use chelek_chain::send::{self, Again, Deed, DeedKey, Grip, Outcome, Piece, Priced, Seal, Sending, Signer, State, Step, Unsigned, Veiled};
use chelek_chain::{said, view, Net, Said};
use chelek_seal::envelope::Doc;
use common::*;
use fakenode::{Broadcast, FLog};

const KEY: [u8; 32] = [5; 32];

struct Hand;

impl Signer for Hand {
    fn from(&self) -> Option<[u8; 20]> {
        chelek::cryptox::address_of_privkey(&KEY)
    }
    fn sign(&self, u: &Unsigned) -> Option<(Vec<u8>, [u8; 32])> {
        send::sign_with(&KEY, u)
    }
    fn seal_at(&self, dir: &std::path::Path) -> Option<Seal> {
        Some(Seal::of(&KEY, dir))
    }
}

fn me() -> [u8; 20] {
    Hand.from().expect("an address")
}

struct Bench {
    s: Scene,
    net: Net,
    dir: PathBuf,
}

impl Drop for Bench {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}

fn bench(tag: &str) -> Bench {
    let s = Scene::new(OP, &[100, 100]);
    s.w().code.insert(COMPANY, (0, vec![0x60]));
    for n in &s.nodes {
        n.follows();
    }
    let net = s.net();
    Bench { s, net, dir: scratch(tag) }
}

fn deed(act: &str, data: &[u8], again: Again) -> Deed {
    Deed { to: COMPANY, value: 0, data: data.to_vec(), strict: None, keys: vec![DeedKey::new(&me(), OP, act, &["1".into()])], again, urgent: false, by: "person".into() }
}

impl Bench {
    fn doing(&self) -> Doing {
        open_on(&self.net, Some(shelf(&self.dir)), NOW)
    }

    fn price(&self, d: &Deed) -> Priced {
        let at = view::height(&self.net).expect("a height");
        match send::price(&self.net, &me(), d, at) {
            Said::Yes(p, _) | Said::One(p) => p,
            other => panic!("{other:?}"),
        }
    }

    fn go<X>(&self, wait: u64, step: &dyn Fn(Step), f: impl FnOnce(&Sending<'_>) -> X) -> X {
        let doing = self.doing();
        let grip = Grip::turns(pen(&self.dir), "test");
        f(&Sending { doing: &doing, net: &self.net, machine: &self.dir, grip: &grip, signer: &Hand, wait: Duration::from_secs(wait), results: &send::whole, step })
    }

    fn send(&self, d: &Deed) -> Result<Outcome, Fault> {
        self.go(2, &|_| {}, |x| {
            x.clear(d)?;
            let p = self.price(d);
            x.send(d, &p)
        })
    }

    fn table(&self) -> PathBuf {
        self.dir.join(chelek_seal::rooms::store_rel(send::FILE))
    }

    fn forgets(&self) {
        std::fs::remove_file(self.table()).expect("a table to lose");
    }

    fn told(&self, o: &Outcome) {
        self.go(0, &|_| {}, |x| x.told(o)).expect("told");
    }

    fn broadcast(&self, b: Broadcast) {
        for n in &self.s.nodes {
            n.on_broadcast(b.clone());
        }
    }

    fn mined(&self) -> usize {
        self.s.w().txs.values().filter(|t| t.from == me() && t.block.is_some()).count()
    }

    fn heard(&self) -> usize {
        self.s.nodes.iter().map(|n| n.count("eth_sendRawTransaction")).sum()
    }
}

fn pieces(o: &Outcome) -> Vec<Piece> {
    o.results.iter().map(|(_, p)| *p).collect()
}

fn block(o: &Outcome) -> Option<(u64, bool)> {
    match o.state {
        State::Fell { block, ok, .. } => Some((block, ok)),
        State::Out => None,
    }
}

#[test]
fn one_goes_out_once_and_its_answer_is_given_before_the_next_is_made() {
    let _one = alone();
    let b = bench("once");
    let d = deed("transfer", b"seats", Again::Another);
    let steps = Mutex::new(Vec::new());
    let o = b.go(2, &|s| steps.lock().unwrap().push(s), |x| x.send(&d, &b.price(&d))).expect("sent");
    assert_eq!((block(&o), o.joined, o.resumed, pieces(&o), o.unkept.clone()), (Some((101, true)), false, false, vec![Piece::Did], None));
    assert_eq!(steps.into_inner().unwrap(), [Step::Signing, Step::Noting, Step::Noted, Step::Handed, Step::Fell, Step::Kept]);
    let again = b.send(&d).expect("the first is answered");
    assert_eq!((again.signed.tx, again.resumed, b.mined()), (o.signed.tx, true, 1), "victim: one whose transfer of ten seats timed out, who asks again and transfers ten more");
    b.told(&again);
    let next = b.send(&d).expect("a second one");
    assert_ne!(next.signed.tx, o.signed.tx);
    assert_eq!((next.resumed, b.mined()), (false, 2));
    let rows = send::rows(&shelf(&b.dir)).expect("kept");
    assert_eq!(rows.iter().map(|r| (r.told(), r.out())).collect::<Vec<_>>(), [(true, false), (false, false)]);
    let floor = chelek_chain::floor::held(&shelf(&b.dir), NOW).expect("kept");
    assert_eq!(floor.iter().map(|r| (r.chain, r.block)).collect::<Vec<_>>(), [(OP, 102)]);
}

#[test]
fn what_is_only_right_once_is_not_done_twice() {
    let _one = alone();
    let b = bench("same");
    let d = deed("affirm", b"affirm", Again::Same);
    let o = b.send(&d).expect("sent");
    b.told(&o);
    let again = b.send(&d).expect("the same one");
    assert_eq!((again.signed.tx, again.resumed, b.mined()), (o.signed.tx, true, 1));
}

#[test]
fn one_still_waiting_is_joined_and_another_amount_under_its_key_is_refused() {
    let _one = alone();
    let b = bench("held");
    b.broadcast(Broadcast::Hold);
    let d = deed("transfer", b"ten", Again::Another);
    let o = b.send(&d).expect("out");
    assert_eq!((block(&o), b.heard()), (None, 1));
    let joined = b.send(&d).expect("joined");
    assert_eq!((joined.joined, joined.signed.tx, b.heard()), (true, o.signed.tx, 1));
    let why = b.send(&deed("transfer", b"twenty", Again::Another)).expect_err("another amount");
    assert_eq!(said::named(&why).name, "E_V_PRECHECK", "victim: one who corrects ten to twenty while ten is under way, and both go through: {why:?}");
    let node = b.s.nodes.iter().find(|n| n.holds(&o.signed.tx)).expect("held");
    node.mine(&o.signed.tx);
    for n in &b.s.nodes {
        n.head(101);
    }
    let done = b.send(&d).expect("it fell");
    assert_eq!((block(&done), done.signed.tx, b.mined()), (Some((101, true)), o.signed.tx, 1));
}

#[test]
fn a_different_amount_takes_the_place_of_one_no_node_holds() {
    let _one = alone();
    let b = bench("replace");
    b.broadcast(Broadcast::Forget);
    let o = b.send(&deed("transfer", b"ten", Again::Another)).expect("out");
    assert_eq!(block(&o), None);
    b.broadcast(Broadcast::Mine);
    let next = b.send(&deed("transfer", b"twenty", Again::Another)).expect("sent");
    assert_eq!((next.signed.nonce, next.signed.data.as_slice(), block(&next)), (o.signed.nonce, &b"twenty"[..], Some((101, true))), "victim: one whose first try turns up later beside the second");
    assert!(next.signed.max_fee * 10 >= o.signed.max_fee * 11 && next.signed.tip * 10 >= o.signed.tip * 11);
}

#[test]
fn one_nobody_heard_of_is_handed_in_again_as_it_was_signed() {
    let _one = alone();
    let b = bench("unused");
    b.broadcast(Broadcast::Forget);
    let d = deed("affirm", b"affirm", Again::Same);
    let o = b.send(&d).expect("out");
    b.broadcast(Broadcast::Mine);
    let again = b.send(&d).expect("handed in again");
    assert_eq!((again.signed.tx, block(&again), b.mined()), (o.signed.tx, Some((101, true)), 1), "the same transaction, not a second");
    let c = bench("unused-gas");
    c.broadcast(Broadcast::Forget);
    let o = c.send(&d).expect("out");
    c.broadcast(Broadcast::Mine);
    c.s.w().gas = Ok(90_000);
    let raised = c.send(&d).expect("signed again");
    assert_eq!((raised.signed.nonce, raised.signed.limit), (o.signed.nonce, 135_000), "victim: one whose call now needs more gas than it was signed with, sent to fail");
    assert_ne!(raised.signed.tx, o.signed.tx);
}

#[test]
fn a_number_taken_by_another_transaction_voids_the_old_and_a_new_one_is_made() {
    let _one = alone();
    let b = bench("void");
    b.broadcast(Broadcast::Forget);
    let d = deed("transfer", b"ten", Again::Another);
    let o = b.send(&d).expect("out");
    b.s.w().nonces.insert(me(), 1);
    b.broadcast(Broadcast::Mine);
    let next = b.send(&d).expect("a new one");
    assert_eq!((next.signed.nonce, o.signed.nonce, b.mined()), (1, 0, 1));
}

#[test]
fn with_one_node_answering_nothing_is_decided_about_an_earlier_one() {
    let _one = alone();
    let b = bench("one-node");
    b.broadcast(Broadcast::Forget);
    let d = deed("transfer", b"ten", Again::Another);
    b.send(&d).expect("out");
    b.s.w().nonces.insert(me(), 1);
    b.broadcast(Broadcast::Mine);
    b.s.nodes[1].off(true);
    let why = b.send(&d).expect_err("not told");
    assert_eq!((said::named(&why).name, b.mined()), ("E_V_UNCONFIRMED", 0), "victim: a seller whose transfer is signed again under a new number on one node's word: {why:?}");
}

#[test]
fn a_transaction_of_this_key_unknown_here_is_waited_for_and_an_objection_is_not_held_up() {
    let _one = alone();
    let b = bench("foreign");
    b.broadcast(Broadcast::Hold);
    let (raw, tx) = send::sign_with(&KEY, &Unsigned { chain_id: OP, nonce: 0, max_priority_fee: 10, max_fee: 10_000, gas: 21_000, to: COMPANY, value: 1, data: Vec::new() }).expect("signed");
    for n in &b.s.nodes {
        fakenode::post(&n.url(), &format!("{{\"id\":1,\"jsonrpc\":\"2.0\",\"method\":\"eth_sendRawTransaction\",\"params\":[\"{}\"]}}", chelek::hexfmt::encode(&raw))).expect("heard");
        assert!(n.holds(&tx));
    }
    let why = b.send(&deed("transfer", b"ten", Again::Another)).expect_err("another machine's");
    assert_eq!(said::named(&why).name, "E_SEND_FOREIGN", "victim: one whose two computers each hold the same seats for a sale: {why:?}");
    let p = b.price(&deed("transfer", b"ten", Again::Another));
    let at_once = b.go(60, &|_| {}, |x| x.send(&deed("transfer", b"ten", Again::Another), &p)).expect_err("checked again with the lock held, and not waited for there");
    assert_eq!(said::named(&at_once).name, "E_SEND_FOREIGN");
    let o = b.send(&Deed { urgent: true, ..deed("object", b"no", Again::Same) }).expect("goes out all the same");
    assert_eq!(o.signed.nonce, 1);
}

#[test]
fn a_refused_one_is_told_and_then_may_be_made_anew() {
    let _one = alone();
    let b = bench("reverted");
    b.s.w().reverts.push(b"ten".to_vec());
    let d = deed("transfer", b"ten", Again::Another);
    let o = b.send(&d).expect("fell");
    assert_eq!((block(&o), pieces(&o)), (Some((101, false)), vec![Piece::Failed]));
    b.told(&o);
    b.s.w().reverts.clear();
    assert_eq!(block(&b.send(&d).expect("anew")), Some((102, true)));
}

#[test]
fn a_dearer_one_takes_the_same_number() {
    let _one = alone();
    let b = bench("raise");
    b.broadcast(Broadcast::Hold);
    let d = deed("transfer", b"ten", Again::Another);
    let o = b.send(&d).expect("out");
    let p = b.price(&d);
    b.broadcast(Broadcast::Mine);
    let r = b.go(2, &|_| {}, |x| x.raise(&o.signed.tx, &p)).expect("raised");
    assert_eq!((r.signed.nonce, r.signed.data.clone(), block(&r)), (o.signed.nonce, o.signed.data.clone(), Some((101, true))));
    assert!(r.signed.max_fee * 10 >= o.signed.max_fee * 11 && r.signed.tip * 10 >= o.signed.tip * 11);
    assert!(b.go(0, &|_| {}, |x| x.raise(&o.signed.tx, &p)).is_err(), "one that fell is not raised");
}

#[test]
fn an_intent_that_cannot_be_written_sends_nothing() {
    let _one = alone();
    let b = bench("unwritten");
    std::fs::create_dir_all(b.table()).expect("a folder where the file should be");
    let why = b.send(&deed("transfer", b"ten", Again::Another)).expect_err("nowhere to write");
    assert!(why.detail().contains(send::FILE) && b.heard() == 0, "victim: one whose seats moved and whose app has no memory of it: {why:?}");
}

#[test]
fn one_that_fell_and_could_not_be_noted_says_so() {
    let _one = alone();
    let b = bench("unkept");
    let d = deed("transfer", b"ten", Again::Another);
    let file = b.table();
    let o = b
        .go(2, &|s| {
            if s == Step::Fell {
                std::fs::remove_file(&file).expect("taken away");
                std::fs::create_dir_all(&file).expect("a folder in its place");
            }
        }, |x| x.send(&d, &b.price(&d)))
        .expect("on chain");
    assert!(block(&o) == Some((101, true)) && o.unkept.is_some(), "victim: one told it failed, who sends it again");
}

fn coin(n: &str) -> DeedKey {
    DeedKey::new(&me(), OP, "book", &[n.to_string()])
}

fn booked(coins: &[&str], data: &[u8]) -> Deed {
    Deed { keys: coins.iter().map(|c| coin(c)).collect(), ..deed("book", data, Again::Another) }
}

fn taken_in(b: &Bench, data: &[u8], coins: &[u8]) {
    for c in coins {
        b.s.w().emits.push((data.to_vec(), FLog { address: COMPANY, topics: vec![[*c; 32]], data: Vec::new(), block: 0, tx: [0; 32], index: 0 }));
    }
}

fn by_event(r: &chelek_chain::txs::Receipt, k: &DeedKey) -> Option<bool> {
    let topic = [("usdc", 1u8), ("usdt", 2), ("dai", 3)].iter().find(|(n, _)| *k == coin(n))?.1;
    Some(r.logs.iter().any(|l| l.topics == [[topic; 32]]))
}

impl Bench {
    fn books(&self, d: &Deed) -> Outcome {
        let doing = self.doing();
        let grip = Grip::turns(pen(&self.dir), "test");
        let x = Sending { doing: &doing, net: &self.net, machine: &self.dir, grip: &grip, signer: &Hand, wait: Duration::from_secs(2), results: &by_event, step: &|_| {} };
        x.send(d, &self.price(d)).expect("answered")
    }
}

#[test]
fn a_batch_holds_a_key_for_each_piece_and_each_has_its_own_result() {
    let _one = alone();
    let b = bench("batch");
    taken_in(&b, b"both", &[1]);
    let o = b.books(&booked(&["usdc", "usdt"], b"both"));
    assert_eq!(o.results, [(coin("usdc"), Piece::Did), (coin("usdt"), Piece::Failed)], "victim: one whose second coin was not taken in, told both were");
    let joined = b.books(&booked(&["usdt"], b"usdt"));
    assert_eq!((joined.resumed, joined.signed.tx), (true, o.signed.tx));
    assert_eq!(joined.results, [(coin("usdt"), Piece::Failed)], "victim: one who asks after the coin that was not taken in and reads the other's result as its own");
    b.told(&joined);
    let first = b.books(&booked(&["usdc"], b"usdc"));
    assert_eq!((first.resumed, first.results.clone(), b.mined()), (true, vec![(coin("usdc"), Piece::Did)], 1), "victim: one never told of the first coin, for whom it is done twice");
    b.told(&first);
    taken_in(&b, b"usdt", &[2]);
    let anew = b.books(&booked(&["usdt"], b"usdt"));
    assert_eq!((anew.resumed, anew.results, b.mined()), (false, vec![(coin("usdt"), Piece::Did)], 2));
}

#[test]
fn a_piece_the_earlier_one_did_not_carry_is_told_as_not_sent() {
    let _one = alone();
    let b = bench("partly");
    taken_in(&b, b"usdc", &[1]);
    let o = b.books(&booked(&["usdc"], b"usdc"));
    let both = booked(&["dai", "usdc"], b"two");
    let again = b.books(&both);
    assert_eq!((again.resumed, again.signed.tx, b.mined()), (true, o.signed.tx, 1));
    assert_eq!(again.results, [(coin("dai"), Piece::NotSent), (coin("usdc"), Piece::Did)], "victim: one told both coins were taken in, when only one was ever sent");
    b.told(&again);
    taken_in(&b, b"two", &[1, 3]);
    let anew = b.books(&both);
    assert_eq!((anew.resumed, pieces(&anew), b.mined()), (false, vec![Piece::Did, Piece::Did], 2));
    let twice = b.go(0, &|_| {}, |x| x.send(&booked(&["usdc", "usdc"], b"two"), &b.price(&both)));
    assert!(matches!(twice, Err(Fault::Usage(_))), "two pieces under one key could not be told apart");
}

#[test]
fn a_batch_no_node_holds_gives_its_place_to_what_is_asked_now_and_the_answer_is_of_the_one_that_fell() {
    let _one = alone();
    let b = bench("narrowed");
    b.broadcast(Broadcast::Forget);
    let o = b.books(&booked(&["usdc", "usdt"], b"both"));
    assert_eq!((block(&o), pieces(&o)), (None, vec![Piece::Open, Piece::Open]));
    b.broadcast(Broadcast::Mine);
    taken_in(&b, b"usdt", &[2]);
    let one = b.books(&booked(&["usdt"], b"usdt"));
    assert_eq!((one.signed.nonce, one.results.clone()), (o.signed.nonce, vec![(coin("usdt"), Piece::Did)]));
    b.told(&one);
    assert!(send::rows(&shelf(&b.dir)).expect("kept").iter().all(send::Row::told), "the coin that never went holds nothing up");
}

fn the_same_once_more(tag: &str, lose: &dyn Fn(&Bench)) {
    for (again, sent) in [(Again::Another, 1), (Again::Rest, 1), (Again::Same, 0)] {
        let b = bench(&format!("{tag}-{again:?}"));
        let d = Deed { value: 5, data: Vec::new(), ..deed("pay", b"", again) };
        let o = b.send(&d).expect("the first month");
        b.told(&o);
        lose(&b);
        assert!(send::rows(&shelf(&b.dir)).expect("reads").iter().all(|r| r.signed.iter().all(|s| s.tx != o.signed.tx)), "{again:?}: the table no longer knows it");
        let before = b.mined();
        let next = b.send(&d).expect("the next month");
        assert_eq!((b.mined() - before, next.resumed, next.signed.tx == o.signed.tx), (sent, sent == 0, sent == 0), "{again:?}: victim: one who pays the same amount every month, told last year's payment for this month's: {next:?}");
        assert_eq!((block(&next).map(|(_, ok)| ok), pieces(&next)), (Some(true), vec![Piece::Did]));
        b.told(&next);
    }
}

#[test]
fn one_on_chain_whose_row_was_pushed_out_is_not_the_answer_to_the_next() {
    let _one = alone();
    the_same_once_more("evicted", &|b| {
        let told: Vec<String> = (0..256u64)
            .map(|i| {
                let (raw, tx) = send::sign_with(&KEY, &Unsigned { chain_id: OP, nonce: 1000 + i, max_priority_fee: 1, max_fee: 9, gas: 21_000, to: COMPANY, value: 1, data: Vec::new() }).expect("signed");
                let (raw, tx, me) = (chelek::hexfmt::encode(&raw), chelek::hexfmt::encode(&tx), chelek::hexfmt::encode(&me()));
                format!(r#"{{"again":"another","by":"person","chain":{OP},"fell":{{"block":9,"ok":true,"pieces":[{{"did":true,"key":"k{i}","told":true}}],"tx":"{tx}"}},"from":"{me}","signed":[{{"keys":["k{i}"],"raw":"{raw}"}}],"time":{i}}}"#)
            })
            .collect();
        shelf(&b.dir)
            .change(&pen(&b.dir), Doc::TxReceipt, send::FILE, |was| {
                let was = String::from_utf8(was.expect("a table")).expect("text");
                let (rows, form) = was.rsplit_once("],\"v\"").expect("its rows, then its form");
                Ok((format!("{rows},{}],\"v\"{form}", told.join(",")).into_bytes(), ()))
            })
            .expect("written");
        assert_eq!(send::rows(&shelf(&b.dir)).expect("reads").len(), 257);
        let o = b.send(&deed("other", b"other", Again::Another)).expect("one more");
        b.told(&o);
    });
}

#[test]
fn one_on_chain_whose_table_is_gone_is_not_the_answer_to_the_next() {
    let _one = alone();
    the_same_once_more("no-table", &Bench::forgets);
}

#[test]
fn with_the_table_gone_one_on_its_way_is_joined_and_one_nobody_heard_of_goes_as_it_was_signed() {
    let _one = alone();
    let d = deed("transfer", b"ten", Again::Another);
    let b = bench("no-table-held");
    b.broadcast(Broadcast::Hold);
    let o = b.send(&d).expect("out");
    b.forgets();
    let joined = b.go(0, &|_| {}, |x| x.send(&d, &b.price(&d))).expect("joined");
    assert_eq!((joined.joined, joined.signed.tx, b.heard()), (true, o.signed.tx, 1), "victim: one whose ten seats are on their way, and ten more go out");
    let c = bench("no-table-unheard");
    c.broadcast(Broadcast::Forget);
    let o = c.send(&d).expect("out");
    c.forgets();
    c.broadcast(Broadcast::Mine);
    let same = c.send(&d).expect("handed in again");
    assert_eq!((same.signed.tx, c.mined()), (o.signed.tx, 1));
}

#[test]
fn an_earlier_one_is_past_only_when_two_places_say_its_number_is_used() {
    let _one = alone();
    let b = bench("no-table-one-node");
    let d = deed("transfer", b"ten", Again::Another);
    let o = b.send(&d).expect("sent");
    b.told(&o);
    b.forgets();
    b.s.nodes[1].off(true);
    let why = b.send(&d).expect_err("one node's word");
    assert_eq!((said::named(&why).name, b.mined()), ("E_V_UNCONFIRMED", 1), "{why:?}");
    b.s.nodes[1].off(false);
    chelek_chain::endpoints::forget_limits();
    assert_eq!((b.send(&d).expect("anew").resumed, b.mined()), (false, 2));
}

#[test]
fn a_short_balance_is_told_before_anything_is_signed() {
    let _one = alone();
    let b = bench("short");
    b.s.w().balances.insert(me(), vec![(0, 10)]);
    let why = b.send(&deed("transfer", b"ten", Again::Another)).expect_err("too little");
    assert_eq!((said::named(&why).name, b.heard()), ("E_INSUFFICIENT_FUNDS", 0));
    b.s.w().balances.insert(me(), vec![(0, 10), (101, 10u128.pow(20))]);
    b.s.nodes[0].head(101);
    b.s.nodes[1].climbs(1, 101);
    let late = b.send(&deed("transfer", b"ten", Again::Another));
    assert!(late.is_ok(), "{late:?}: looked at once more at the highest head: money that has just come in is seen");
    let wrong = Deed { keys: vec![DeedKey::new(&[9; 20], OP, "transfer", &[])], ..deed("transfer", b"x", Again::Another) };
    assert!(matches!(b.send(&wrong), Err(Fault::Usage(_))));
}

const SIGNATURE: [u8; 65] = [0x5a; 65];

fn veiled(act: &str) -> Veiled {
    let with = |sig: &[u8]| [&b"release"[..], sig].concat();
    Veiled::new(deed(act, &with(&SIGNATURE), Again::Same), with(&[0xff; 65]), 400_000).expect("as long, and another")
}

impl Bench {
    fn shown(&self) -> Vec<String> {
        let sig = chelek::hexfmt::encode(&SIGNATURE)[2..].to_string();
        self.s.nodes.iter().flat_map(|n| n.asked()).filter(|(_, p)| p.contains(&sig)).map(|(m, _)| m).collect()
    }

    fn quoted(&self, v: &Veiled) -> Priced {
        let _doing = self.doing();
        v.quote(&self.net, view::height(&self.net).expect("a height")).expect("quoted")
    }

    fn unveil(&self, v: &Veiled, quote: &Priced) -> Result<Result<Outcome, chelek_chain::view::Revert>, Fault> {
        self.go(2, &|_| {}, |x| x.send_veiled(v, quote))
    }
}

#[test]
fn a_receipt_is_shown_to_no_node_before_everything_else_is_known_to_be_in_order() {
    let _one = alone();
    let b = bench("veil");
    b.s.w().code.insert(fakenode::ORACLE, (0, vec![0x60]));
    b.s.w().data_fee = 777;
    let v = veiled("release");
    let q = b.quoted(&v);
    assert_eq!((q.estimate, q.limit, q.data_fee), (400_000, 600_000, 777));
    let oracle: Vec<String> = b.s.nodes.iter().flat_map(|n| n.asked()).filter(|(m, p)| m == "eth_call" && p.contains("420000000000000000000000000000000000000f")).map(|(_, p)| p).collect();
    assert!(!oracle.is_empty() && oracle.iter().all(|p| p.contains(&"ff".repeat(65))), "the fee is asked with as many bytes that are not zero: {oracle:?}");
    assert!(b.shown().is_empty() && b.s.nodes.iter().all(|n| n.count("eth_estimateGas") == 0), "victim: a buyer whose signature a node keeps while he is still reading the sheet");
    assert!(!format!("{v:?}").contains("5a"));

    b.s.w().balances.insert(me(), vec![(0, 10)]);
    assert_eq!(b.unveil(&v, &q).map_err(|f| said::named(&f).name).err(), Some("E_INSUFFICIENT_FUNDS"));
    assert!(b.shown().is_empty(), "victim: a buyer whose signature is out while his own transaction never could be");
    b.s.w().balances.clear();

    b.broadcast(Broadcast::Hold);
    let (raw, theirs) = send::sign_with(&KEY, &Unsigned { chain_id: OP, nonce: 0, max_priority_fee: 10, max_fee: 10_000, gas: 21_000, to: COMPANY, value: 1, data: Vec::new() }).expect("signed");
    for n in &b.s.nodes {
        fakenode::post(&n.url(), &format!("{{\"id\":1,\"jsonrpc\":\"2.0\",\"method\":\"eth_sendRawTransaction\",\"params\":[\"{}\"]}}", chelek::hexfmt::encode(&raw))).expect("heard");
    }
    assert_eq!(b.unveil(&v, &q).map_err(|f| said::named(&f).name).err(), Some("E_SEND_FOREIGN"));
    assert!(b.shown().is_empty(), "victim: a buyer whose other computer is spending the same key");
    b.s.nodes.iter().for_each(|n| {
        n.mine(&theirs);
    });
    b.broadcast(Broadcast::Mine);

    b.s.w().gas = Err(r#"{"code":3,"message":"execution reverted","data":"0x01020304"}"#.into());
    assert!(matches!(b.unveil(&v, &q), Ok(Err(r)) if r.data == [1, 2, 3, 4]));
    assert_eq!(b.heard(), 2, "only the other computer's");
    b.s.w().gas = Ok(90_000);
    b.s.nodes.iter().for_each(|n| n.forget_asked());
    let o = b.unveil(&v, &q).expect("sent").expect("not refused");
    assert_eq!((pieces(&o), o.signed.limit), (vec![Piece::Did], 135_000), "the limit is of the true one");
    assert!(b.shown().iter().all(|m| m == "eth_estimateGas" || m == "eth_sendRawTransaction"), "{:?}", b.shown());
    assert!(Veiled::new(deed("release", &SIGNATURE, Again::Same), vec![0xff; 64], 1).is_err() && Veiled::new(deed("release", &SIGNATURE, Again::Same), SIGNATURE.to_vec(), 1).is_err());
}

#[test]
fn one_that_landed_while_nobody_looked_is_answered_though_it_could_not_be_priced_again() {
    let _one = alone();
    let b = bench("answered");
    let d = deed("thaw", b"seven", Again::Same);
    let asked = |b: &Bench| b.go(2, &|_| {}, |x| x.answered(&d.keys)).expect("read");
    assert!(asked(&b).is_none(), "nothing of it was ever sent");
    b.broadcast(Broadcast::Hold);
    let first = b.send(&d).expect("out");
    assert!(asked(&b).is_none(), "on its way still");
    b.s.nodes.iter().for_each(|n| {
        n.mine(&first.signed.tx);
    });
    b.s.w().gas = Err(r#"{"code":3,"message":"execution reverted","data":"0x01020304"}"#.into());
    let at = view::height(&b.net).expect("a height");
    assert!(matches!(send::price(&b.net, &me(), &d, at), Said::No(..)), "done, it is refused");
    let o = asked(&b).expect("victim: one told his seats cannot be taken off hold, who did it himself a minute ago");
    assert_eq!((pieces(&o), o.signed.tx, o.resumed), (vec![Piece::Did], first.signed.tx, true));
    b.told(&o);
    assert!(asked(&b).is_none(), "told once");
}

#[test]
fn one_undone_as_a_whole_is_still_told_by_whoever_sent_it() {
    let _one = alone();
    let b = bench("undone");
    let d = deed("unlock", b"nine", Again::Same);
    b.broadcast(Broadcast::Hold);
    let first = b.send(&d).expect("out");
    b.s.nodes.iter().for_each(|n| {
        n.mine(&first.signed.tx);
    });
    b.s.w().txs.get_mut(&first.signed.tx).expect("held").ok = false;
    let doing = b.doing();
    let grip = Grip::turns(pen(&b.dir), "test");
    let settled = |r: &chelek_chain::txs::Receipt, _: &DeedKey| (!r.ok).then_some(true);
    let x = Sending { doing: &doing, net: &b.net, machine: &b.dir, grip: &grip, signer: &Hand, wait: Duration::from_secs(2), results: &settled, step: &|_| {} };
    let o = x.answered(&d.keys).expect("read").expect("landed");
    assert!(matches!(o.state, State::Fell { ok: false, .. }));
    assert_eq!(pieces(&o), vec![Piece::Did], "victim: a buyer told his money could not be taken back, when another had just brought it back for him");
}

#[test]
fn everything_of_a_wallet_goes_again_as_the_rest_and_not_as_another_amount() {
    let _one = alone();
    let b = bench("rest");
    b.broadcast(Broadcast::Hold);
    let rest = |value| Deed { value, data: Vec::new(), ..deed("rest", b"", Again::Rest) };
    let o = b.send(&rest(1_000_000)).expect("out");
    let again = b.send(&rest(999_000)).expect("the fee moved, the wish did not");
    assert_eq!((again.joined, again.signed.tx, again.signed.value), (true, o.signed.tx, 1_000_000), "the amount told is the one that was signed");
}

#[test]
fn a_restored_table_whose_sent_log_stayed_behind_hands_in_the_same_transaction() {
    let _one = alone();
    let d = deed("transfer", b"ten", Again::Another);
    let b = bench("restored");
    b.broadcast(Broadcast::Forget);
    let o = b.send(&d).expect("out");
    let log = b.dir.join("cli-sent");
    assert!(log.is_dir(), "the log of what was signed is there");
    std::fs::remove_dir_all(&log).expect("it is not in a backup");
    b.broadcast(Broadcast::Mine);
    let again = b.send(&d).expect("handed in again");
    assert_eq!((again.signed.tx, again.signed.nonce, b.mined()), (o.signed.tx, o.signed.nonce, 1), "victim: one restored on a new computer, whose ten seats go out under a second transaction: {again:?}");
}

#[test]
fn nothing_goes_out_without_the_writers_pen_and_none_after_another_device_took_over() {
    let _one = alone();
    let b = bench("no-pen");
    let d = deed("transfer", b"ten", Again::Another);
    b.go(0, &|_| {}, |x| {
        std::fs::write(chelek_seal::writer::mark_path(&b.dir.join(chelek_seal::envelope::SETTINGS_DIR)), format!("{}\n", "ab".repeat(16))).expect("taken over elsewhere");
        let why = x.send(&d, &b.price(&d)).expect_err("read-only now");
        assert!(why.detail().contains("abab"), "it is said which: {why:?}");
    });
    assert_eq!((b.heard(), b.table().exists()), (0, false), "victim: one whose two computers both send from the same key");
    let elsewhere = scratch("no-pen-elsewhere");
    let why = shelf(&b.dir).change(&pen(&elsewhere), Doc::TxReceipt, send::FILE, |_| Ok((Vec::new(), ()))).expect_err("another home's pen");
    assert!(matches!(why, Fault::Usage(_)));
    let _ = std::fs::remove_dir_all(&elsewhere);
}

#[test]
fn the_wait_for_a_receipt_leaves_the_home_free_and_a_home_taken_meanwhile_is_told_as_not_noted() {
    let _one = alone();
    let b = bench("rest");
    let d = deed("transfer", b"ten", Again::Another);
    let other = Mutex::new(None);
    let o = b
        .go(2, &|s| {
            if s == Step::Fell {
                assert!(chelek_seal::pen::held_here(&b.dir).is_none(), "victim: one whose window is read-only while a command line waits a minute for a block");
                let at = chelek_seal::writer::lock_path(&b.dir.join(chelek_seal::envelope::SETTINGS_DIR));
                let f = chelek_os::LockFile::open(chelek_os::Options::new().read(true).write(true), &at).expect("another descriptor");
                assert!(chelek_os::lock_now(f.file()));
                *other.lock().unwrap() = Some(f);
            }
        }, |x| x.send(&d, &b.price(&d)))
        .expect("on chain");
    assert!(block(&o) == Some((101, true)) && o.unkept.is_some(), "{o:?}");
    drop(other.into_inner().unwrap());
    let again = b.send(&d).expect("answered from the chain");
    assert_eq!((again.signed.tx, again.resumed, b.mined()), (o.signed.tx, true, 1));
}

fn reverted(b: &Bench, tx: &[u8; 32]) -> String {
    let honest = fakenode::post(&b.s.nodes[0].url(), &format!("{{\"id\":1,\"jsonrpc\":\"2.0\",\"method\":\"eth_getTransactionReceipt\",\"params\":[\"{}\"]}}", chelek::hexfmt::encode(tx))).expect("a receipt");
    let start = honest.find("\"result\":").expect("answered") + 9;
    let body = &honest[start..honest.rfind('}').expect("whole")];
    assert!(body.contains("\"status\":\"0x1\""), "{body}");
    body.replace("\"status\":\"0x1\"", "\"status\":\"0x0\"")
}

#[test]
fn what_one_place_alone_calls_undone_is_not_settled_and_what_two_do_is() {
    let _one = alone();
    let b = bench("one-undone");
    let d = deed("transfer", b"rent", Again::Another);
    b.broadcast(Broadcast::Hold);
    let first = b.send(&d).expect("out");
    b.s.nodes.iter().for_each(|n| {
        n.mine(&first.signed.tx);
    });
    b.s.nodes[0].lies("eth_getTransactionReceipt", "", &reverted(&b, &first.signed.tx));
    b.s.nodes[1].lies("eth_getTransactionReceipt", "", "error:{\"code\":-32000,\"message\":\"header not found\"}");
    let why = b.send(&d).expect_err("not known");
    assert_eq!(said::named(&why).name, "E_V_UNCONFIRMED", "victim: one who pays his rent twice, one node having called the first payment undone");
    b.s.nodes.iter().for_each(|n| n.honest());
    b.broadcast(Broadcast::Mine);
    let o = b.send(&d).expect("the first is answered");
    assert_eq!((o.signed.tx, pieces(&o), b.mined()), (first.signed.tx, vec![Piece::Did], 1));
    b.told(&o);

    b.broadcast(Broadcast::Hold);
    let next = b.send(&d).expect("the next month's");
    b.s.nodes.iter().for_each(|n| {
        n.mine(&next.signed.tx);
    });
    b.s.w().txs.get_mut(&next.signed.tx).expect("held").ok = false;
    b.s.nodes[1].head(101);
    b.s.nodes[1].climbs(1, 102);
    let o = b.send(&d).expect("the second place catches up while it is waited for");
    assert_eq!((o.signed.tx, pieces(&o)), (next.signed.tx, vec![Piece::Failed]), "two say it");
    b.told(&o);
    b.s.nodes.iter().for_each(|n| n.follows());
    b.broadcast(Broadcast::Mine);
    assert_ne!(b.send(&d).expect("made anew").signed.tx, next.signed.tx);

    let single = b.s.net_of(&[b.s.nodes[0].url()]);
    let alone = Bench { s: Scene { world: b.s.world.clone(), nodes: b.s.nodes.clone(), index: None }, net: single, dir: scratch("one-node") };
    let o = alone.send(&deed("transfer", b"other", Again::Another)).expect("one node's word that it went is taken");
    assert!(matches!(o.state, State::Fell { ok: true, two: None, .. }), "and marked: {o:?}");
}

#[test]
fn of_three_nodes_the_one_that_has_the_receipt_is_heard() {
    let _one = alone();
    let s = Scene::new(OP, &[100, 100, 100]);
    s.w().code.insert(COMPANY, (0, vec![0x60]));
    let net = s.net();
    let b = Bench { s, net, dir: scratch("three") };
    let d = deed("transfer", b"ten", Again::Another);
    b.broadcast(Broadcast::Hold);
    let first = b.send(&d).expect("out");
    b.s.w().mine(&first.signed.tx);
    b.s.nodes[0].head(101);
    let o = b.send(&d).expect("victim: one told his payment could not be confirmed, a second after it landed");
    assert_eq!((o.signed.tx, block(&o), pieces(&o)), (first.signed.tx, Some((101, true)), vec![Piece::Did]));
}

#[test]
fn a_receipt_no_node_kept_is_weighed_again_before_it_is_shown_again() {
    let _one = alone();
    let b = bench("veil-again");
    let v = veiled("release");
    let q = b.quoted(&v);
    b.broadcast(Broadcast::Forget);
    let first = b.unveil(&v, &q).expect("out").expect("not refused");
    assert_eq!(pieces(&first), vec![Piece::Open]);
    b.s.w().gas = Err(r#"{"code":3,"message":"execution reverted","data":"0x01020304"}"#.into());
    b.s.nodes.iter().for_each(|n| n.forget_asked());
    b.broadcast(Broadcast::Mine);
    assert!(matches!(b.unveil(&v, &q), Ok(Err(r)) if r.data == [1, 2, 3, 4]), "victim: a buyer whose seats went back to the seller an hour ago, and whose receipt is put on chain all the same");
    assert_eq!((b.heard(), b.mined()), (0, 0));
    b.s.w().gas = Ok(90_000);
    let o = b.unveil(&v, &q).expect("sent").expect("not refused");
    assert_eq!((o.signed.nonce, pieces(&o), b.mined()), (first.signed.nonce, vec![Piece::Did], 1));
    let shown = b.shown();
    assert_eq!((shown.first().map(String::as_str), shown.iter().filter(|m| *m == "eth_sendRawTransaction").count() > 0), (Some("eth_estimateGas"), true));
}
