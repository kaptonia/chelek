use std::collections::{BTreeMap, BTreeSet};

use chelek_literals::u256::U256;
use chelek_rules::book::{Freeze, Lock};
use chelek_rules::gate::Trade;
use chelek_rules::issue::Proposed;
use chelek_rules::motion::State;
use chelek_rules::read::{At, Colour, Read};
use chelek_rules::stage::{stage, to_carry, Carried, Deal, Receipts, Stage};

const A: u64 = 1;
const B: u64 = 10;
const NOW: u128 = 1_000;
const WINDOW: u128 = 3_600;
const X: At = [0xd; 20];
const S1: At = [0x51; 20];
const DEAL: [u8; 32] = [9; 32];

fn lock(sale: bool) -> Lock {
    Lock { id: 1, token: [0x70; 20], amount: U256::from_u64(300), payee: [0xc1; 20], deal: DEAL, signers: if sale { vec![] } else { vec![S1] }, until: NOW + 2 * WINDOW, live: true, paid: false, seats: U256::from_u64(3), buyer: X, bid: u64::from(sale), posted: 0 }
}

fn held(until: u128) -> Freeze {
    Freeze { id: 1, seller: [1; 20], to: X, seats: U256::from_u64(3), deal: DEAL, signers: vec![S1], until, live: true, moved: Read::Moot }
}

fn ended(moved: bool) -> Freeze {
    Freeze { live: false, moved: Read::Is(moved), ..held(NOW + WINDOW) }
}

const SELLER: At = [1; 20];

fn sale(on_a: Vec<Freeze>, on_b: Vec<Freeze>) -> Deal {
    let leg = |freezes| (NOW, Carried::Sale { to: X, sellers: vec![SELLER], ties: Read::Is(vec![(1, 1)]), freezes });
    Deal { trade: Trade::Sale, paying: A, lock: Read::Is(lock(true)), receipt: Read::Is(Receipts::None), closed: Read::Is(false), taken: Read::Moot, made_up: BTreeSet::new(), chains: vec![A, B], legs: BTreeMap::from([(A, leg(on_a)), (B, leg(on_b))]) }
}

fn offered(state: Option<State>) -> Carried {
    let issues = state.into_iter().map(|state| Proposed { id: 7, state, is_final: state == State::Sign, deadline: NOW }).collect();
    Carried::Subscription { standing: Read::Is(Some(7)), issues }
}

fn issue(on_a: Option<State>, on_b: Option<State>) -> Deal {
    Deal { trade: Trade::Subscription, lock: Read::Is(lock(false)), legs: BTreeMap::from([(A, (NOW, offered(on_a))), (B, (NOW, offered(on_b)))]), ..sale(vec![], vec![]) }
}

fn money(d: Deal, live: bool, paid: bool) -> Deal {
    let Read::Is(k) = d.lock else { panic!("read") };
    Deal { lock: Read::Is(Lock { live, paid, ..k }), ..d }
}

fn shown(d: Deal) -> Deal {
    Deal { receipt: Read::Is(Receipts::Shown), ..d }
}

fn later(mut d: Deal, now: u128) -> Deal {
    d.legs.values_mut().for_each(|l| l.0 = now);
    d
}

fn valid() -> Vec<Freeze> {
    vec![held(NOW + WINDOW)]
}

#[test]
fn the_nine_courses_of_the_standards_two_chains() {
    let up = sale(vec![held(NOW + 2 * WINDOW)], valid());
    assert_eq!(stage(&up), Stage::ToSign);
    assert_eq!(stage(&shown(up.clone())), Stage::ToCarry);

    let done = money(sale(vec![ended(true)], vec![ended(true)]), false, true);
    assert_eq!(stage(&done), Stage::Done, "a transfer walked whole");

    let thawed = later(sale(vec![held(NOW + 2 * WINDOW)], vec![ended(false)]), NOW + WINDOW + 1);
    assert_eq!(stage(&thawed), Stage::Late, "no receipt: the first chain has let go");
    assert_eq!(stage(&money(sale(vec![held(NOW - 1)], vec![ended(false)]), false, false)), Stage::ToThaw);
    assert_eq!(stage(&money(sale(vec![ended(false)], vec![ended(false)]), false, false)), Stage::Ended);

    let brought = sale(vec![held(NOW + 2 * WINDOW)], vec![ended(true)]);
    assert_eq!(stage(&brought), Stage::ToCarry, "a receipt brought to one chain is there for the other");

    let never = money(sale(vec![ended(false)], vec![ended(true)]), false, false);
    assert_eq!(stage(&never), Stage::PartOpen, "victim: a seller whose seats are gone on one chain and whose price went back, shown as a trade that merely ended");
    let not_yet = money(sale(vec![held(NOW - 1)], vec![ended(true)]), false, false);
    assert_eq!((stage(&not_yet), stage(&not_yet).colour(false)), (Stage::PartOpen, Colour::Red));

    let minted = money(issue(Some(State::Executed), Some(State::Executed)), false, true);
    assert_eq!(stage(&minted), Stage::Done, "an issue minted everywhere");
    let lapsed = money(issue(Some(State::Expired), Some(State::Expired)), false, false);
    assert_eq!(stage(&lapsed), Stage::Ended);
    let refused = issue(Some(State::Vetoed), Some(State::Executed));
    assert_eq!(stage(&shown(refused.clone())), Stage::PartOpen, "an objection on the paying chain and a receipt signed anyway: the money may still be paid");
    assert_eq!(stage(&money(refused, false, true)), Stage::PartOver);
}

#[test]
fn a_sale_goes_through_its_stages_and_a_strangers_hold_does_not_stop_it() {
    assert_eq!(stage(&sale(valid(), vec![])), Stage::ToHold);
    let other = Freeze { signers: vec![], ..held(NOW + WINDOW) };
    assert_eq!(stage(&sale(valid(), vec![other])), Stage::ToHold, "a hold for other signers is none");
    let stranger = |f: Freeze| Freeze { id: 9, seller: [0x77; 20], ..f };
    assert_eq!(stage(&sale(valid(), vec![stranger(held(NOW + WINDOW))])), Stage::ToSign);
    assert_eq!(stage(&sale(valid(), vec![stranger(held(NOW - 1))])), Stage::ToHold, "victim: a seller who has not frozen yet, told by a stranger's one-second hold that the trade is over");
    let (paid_out, own) = (money(shown(sale(vec![ended(true)], vec![stranger(ended(true)), held(NOW + WINDOW)])), false, true), sale(vec![stranger(ended(true)), held(NOW + WINDOW)], valid()));
    assert_eq!((stage(&paid_out), to_carry(&paid_out)), (Stage::ToCarry, BTreeMap::from([(B, 1)])), "victim: a seller whose own hold still stands while a stranger's went over first");
    assert_eq!((stage(&own), to_carry(&own)), (Stage::ToSign, BTreeMap::from([(A, 1), (B, 1)])), "the price waits for the hold it is tied to");
    let left = money(sale(vec![ended(false)], vec![stranger(held(u128::MAX)), ended(false)]), false, false);
    assert_eq!(stage(&left), Stage::Ended, "victim: a trade that never ends because a stranger froze a seat for ever");
    let other_names = money(sale(vec![ended(false)], vec![Freeze { signers: vec![], ..held(NOW + WINDOW) }]), false, false);
    assert_eq!(stage(&other_names), Stage::ToThaw, "his own seats on hold under the trade's name are his to have back, whoever was to sign");
    assert_eq!(stage(&sale(valid(), vec![held(NOW - 1)])), Stage::Late);
    assert_eq!(stage(&sale(valid(), vec![ended(false), held(NOW + WINDOW)])), Stage::ToSign, "put on hold again after a release");
    assert_eq!(stage(&later(sale(valid(), vec![]), NOW + 2 * WINDOW + 1)), Stage::Late);
    let lost = shown(sale(valid(), vec![held(NOW - 1)]));
    assert_eq!(stage(&lost), Stage::ToCarry, "one chain can still be carried");
    let all = money(shown(sale(vec![ended(true)], vec![held(NOW - 1)])), false, true);
    assert_eq!(stage(&all), Stage::PartOpen);
    let short = money(shown(sale(vec![ended(true)], vec![ended(false)])), false, true);
    assert_eq!(stage(&short), Stage::PartOver);
    assert_eq!(stage(&Deal { made_up: BTreeSet::from([B]), ..short.clone() }), Stage::Done, "victim: a buyer whose missing seats the seller sent him, still shown a trade in part");
    assert_eq!(stage(&Deal { made_up: BTreeSet::from([A]), ..short }), Stage::PartOver);
}

#[test]
fn signatures_no_chain_has_seen_leave_a_trade_whose_time_is_over_merely_late() {
    let gathered = |d: Deal| Deal { receipt: Read::Is(Receipts::Gathered), ..d };
    let over = later(sale(valid(), valid()), NOW + 2 * WINDOW + 1);
    assert_eq!((stage(&gathered(over.clone())), stage(&shown(over.clone()))), (Stage::Late, Stage::PartOpen), "victim: a buyer and a seller who signed and pressed nothing, told in red that a part of it went");
    assert_eq!(stage(&gathered(sale(valid(), valid()))), Stage::ToCarry);
    assert_eq!(stage(&gathered(sale(valid(), vec![held(NOW - 1)]))), Stage::ToCarry, "one chain can still be carried");
    assert_eq!(stage(&gathered(money(over, false, true))), Stage::PartOpen, "what the chain shows needs no signature in hand");
    assert_eq!(stage(&gathered(issue(Some(State::Vetoed), Some(State::Expired)))), Stage::Refused);
}

#[test]
fn a_trade_that_is_paid_for_is_carried_on_without_a_word_of_its_receipt() {
    let unheard = |d: Deal| Deal { receipt: Read::Unread, ..d };
    let paid = |on_b| unheard(money(sale(vec![ended(true)], on_b), false, true));
    let d = paid(valid());
    assert_eq!((stage(&d), to_carry(&d)), (Stage::ToCarry, BTreeMap::from([(B, 1)])), "victim: a buyer whose price is paid and whose other seats run out of time, told that nothing was read");
    assert_eq!(stage(&unheard(sale(valid(), vec![ended(true)]))), Stage::ToCarry, "seats that went on one chain say it as well");
    assert_eq!((stage(&paid(vec![ended(false)])), stage(&paid(vec![held(NOW - 1)]))), (Stage::PartOver, Stage::PartOpen), "a chain that can go no more");
    assert_eq!(stage(&unheard(sale(valid(), valid()))), Stage::Unread, "with neither, the receipt is asked for");
    let mut minted = unheard(money(issue(Some(State::Executed), Some(State::Sign)), false, true));
    if let Some((_, Carried::Subscription { standing, .. })) = minted.legs.get_mut(&A) {
        *standing = Read::Unread;
    }
    assert_eq!((stage(&minted), to_carry(&minted)), (Stage::ToCarry, BTreeMap::from([(B, 7)])), "what is minted waits on nothing that stands");
}

#[test]
fn a_subscription_goes_through_its_stages() {
    use State::{Executed, Expired, NotReady, Open, Settle, Sign, Void};
    let two = |a, b| stage(&issue(a, b));
    assert_eq!(two(None, None), Stage::ToPropose);
    assert_eq!(two(Some(Open), None), Stage::Voting);
    assert_eq!(two(Some(Sign), Some(Settle)), Stage::Voting);
    assert_eq!(two(Some(Sign), Some(NotReady)), Stage::Voting);
    assert_eq!(two(Some(Sign), Some(Sign)), Stage::ToSign);
    for dead in [State::Vetoed, Expired, Void] {
        assert_eq!(two(Some(Sign), Some(dead)), Stage::Refused);
    }
    assert_eq!(stage(&Deal { closed: Read::Is(true), ..issue(Some(Sign), Some(Sign)) }), Stage::Refused);
    assert_eq!(stage(&Deal { closed: Read::Is(true), ..issue(None, None) }), Stage::Void);
    assert_eq!(stage(&shown(issue(Some(Executed), Some(Sign)))), Stage::ToCarry);

    let bare = |state, taken| {
        let d = issue(state, None);
        let Read::Is(k) = d.lock else { panic!("read") };
        stage(&Deal { trade: Trade::Subscription, lock: Read::Is(Lock { signers: vec![], ..k }), taken: Read::Is(taken), chains: vec![A], legs: BTreeMap::from([(A, (NOW, offered(state)))]), ..sale(vec![], vec![]) })
    };
    assert_eq!([bare(None, false), bare(None, true), bare(Some(Settle), false), bare(Some(Open), false), bare(Some(Void), true)], [Stage::ToPropose, Stage::Void, Stage::ToMint, Stage::Voting, Stage::Refused]);
}

#[test]
fn what_is_not_read_is_said_and_each_stage_has_its_colour() {
    let gone = |f: fn(&mut Deal)| {
        let mut d = sale(valid(), valid());
        f(&mut d);
        stage(&d)
    };
    assert_eq!(gone(|d| drop(d.legs.remove(&B))), Stage::Unread, "victim: a buyer told every chain is ready when one was never read");
    assert_eq!(gone(|d| d.lock = Read::Unread), Stage::Unread);
    assert_eq!(gone(|d| d.receipt = Read::Unread), Stage::Unread);
    assert_eq!(gone(|d| d.legs.insert(B, sale(vec![], vec![Freeze { live: false, moved: Read::Unread, ..held(5) }]).legs[&B].clone()).map_or((), drop)), Stage::Unread);
    let without = |edit: fn(&mut Read<Vec<(u64, u64)>>, &mut Vec<Freeze>)| {
        let mut d = sale(valid(), valid());
        if let Some((_, Carried::Sale { ties, freezes, .. })) = d.legs.get_mut(&A) {
            edit(ties, freezes);
        }
        stage(&d)
    };
    assert_eq!(without(|t, _| *t = Read::Unread), Stage::Unread, "which hold the price is tied to was not read");
    assert_eq!(without(|_, f| f[0].signers.clear()), Stage::Unread, "victim: a buyer matched against an empty list of signers");
    assert_eq!(stage(&issue(Some(State::Unread), Some(State::Sign))), Stage::Unread);
    assert_eq!([Stage::Done, Stage::ToCarry, Stage::ToMint, Stage::PartOpen, Stage::PartOver, Stage::Refused, Stage::Void].map(|s| s.colour(true)), [Colour::Green, Colour::Blue, Colour::Blue, Colour::Red, Colour::Grey, Colour::Red, Colour::Grey]);
    for s in [Stage::ToSign, Stage::ToHold, Stage::ToPropose, Stage::Voting] {
        assert_eq!([s.colour(true), s.colour(false)], [Colour::Yellow, Colour::Grey]);
    }
}
