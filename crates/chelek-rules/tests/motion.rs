use std::collections::BTreeMap;

use chelek_literals::u256::U256;
use chelek_proposal::{Call, Minted};
use chelek_rules::action::{Action, BookAct, Keep, Kind, OwnAct, Terms, UpperAct, WalletAct};
use chelek_rules::book::Lock;
use chelek_rules::cause::{Blocked, Cause, Lack, Needless, Shut, Stuck, Void};
use chelek_rules::copies::Verdict as Register;
use chelek_rules::motion::{judge, Appointment, Capsule, Column, Dry, Funder, Key, Me, Motion, Organs, Outside, Payer, Period, Purse, Record, Recorded, Retention, Stand, State, Venue, Verdict};
use chelek_rules::note::Note;
use chelek_rules::read::{At, Place, Read};
use chelek_rules::refusal::{Inner, Refusal};

const DEADLINE: u128 = 100_000;
const EXPIRY: u128 = 200_000;
const ID: u64 = 7;

fn at(n: u8) -> At {
    [n; 20]
}

fn n(v: u64) -> U256 {
    U256::from_u64(v)
}

const CO: u8 = 0xc0;
const WALLET: u8 = 0xc1;
const LEDGER: u8 = 0xc2;
const BOOK: u8 = 0xc3;
const TOK: u8 = 0x70;
const LIN: u8 = 1;
const WANG: u8 = 2;
const D: u8 = 0xd;
const E: u8 = 0xe;
const P: u8 = 0x9;
const S1: u8 = 0x51;
const S2: u8 = 0x52;

fn no(name: &str) -> Dry {
    Dry::Refused(Refusal::named(name).expect("one of the contract's own refusals"))
}

fn inside(name: &str) -> Refusal {
    Refusal::of_call(0, Inner::Refused(Box::new(Refusal::named(name).expect("a refusal"))))
}

fn is<T>(v: T) -> Read<T> {
    Read::Is(v)
}

fn spend() -> Motion {
    let to = at(0xaa);
    Motion {
        company: Place { chain: 1, at: at(CO) },
        organs: Organs { wallet: at(WALLET), ledger: at(LEDGER), book: at(BOOK) },
        id: ID,
        now: is(DEADLINE),
        record: is(Record { state: Recorded::Pending, structural: false, deadline: DEADLINE, expiry: EXPIRY, token: [0; 20], share: U256::ZERO, affirmed: 0 }),
        calls: is(vec![Call { to: at(WALLET), value: U256::ZERO, data: vec![1; 100] }]),
        actions: is(vec![Action::Wallet(WalletAct::Pay { token: at(TOK), to, amount: n(100) })]),
        issue: is(Vec::new()),
        affirmers: is(Vec::new()),
        seats_at_posting: is(20),
        seats: is(20),
        standing: is(None),
        successor: is(None),
        epoch: is(0),
        appointment: Read::Moot,
        count: is(u128::from(ID) + 1),
        eth: is(U256::ZERO),
        payers: BTreeMap::new(),
        funders: Read::Moot,
        purses: BTreeMap::from([(at(TOK), Purse { balance: is(n(100)), unbooked: is(U256::ZERO), retention: is(Retention { bps: 0, cap: U256::ZERO, period: 0, start: 0, retained: U256::ZERO }) })]),
        subscription: Read::Moot,
        receipt: Read::Moot,
        register: is(Register::Single),
        alone: is(true),
        other_chain_refused: Read::Moot,
        finalize: is(Dry::Passed),
        execute: is(Dry::Passed),
        stuck: Read::Moot,
        kind: None,
        outside: Outside::default(),
        me: Me { key: at(LIN), current: is(true), seats: is(4), former: is(Vec::new()), through: is(false), upper_voice: is(false), payer_voice: is(false), funds_myself: is(false), to_sign: is(false) },
    }
}

fn with(mut m: Motion, f: impl FnOnce(&mut Motion)) -> Motion {
    f(&mut m);
    m
}

fn rec(m: &mut Motion) -> &mut Record {
    let Read::Is(r) = &mut m.record else { panic!("read") };
    r
}

fn structural(affirmed: u128) -> Motion {
    with(spend(), |m| {
        rec(m).structural = true;
        rec(m).affirmed = affirmed;
        m.finalize = is(if 2 * affirmed > 20 { Dry::Passed } else { no("NoMajority") });
        m.calls = is(vec![Call { to: at(CO), value: U256::ZERO, data: vec![2; 68] }]);
        m.actions = is(vec![Action::Own(OwnAct::SetRetention(Keep::of(at(TOK), 100, U256::ZERO, 0).expect("a rule the company takes")))]);
    })
}

fn issue(list: &[(u8, u8, u64, u64)]) -> Motion {
    with(structural(16), |m| {
        rec(m).token = at(TOK);
        m.calls = is(Vec::new());
        m.actions = is(Vec::new());
        m.issue = is(list.iter().map(|(h, p, s, a)| Minted { holder: at(*h), payer: at(*p), seats: n(*s), amount: n(*a) }).collect());
        let ready = Payer { current: Read::Unread, consented: is(true), balance: is(n(1_000)), allowance: is(n(1_000)) };
        m.payers = list.iter().map(|(_, p, ..)| (at(*p), Payer { current: is(at(*p)), ..ready })).collect();
    })
}

fn note(signers: &[u8], until: u64) -> Note {
    Note { deal: [9; 32], signers: signers.iter().map(|s| at(*s)).collect(), until: n(until) }
}

fn lock(signers: &[u8]) -> Lock {
    Lock { id: 3, token: at(TOK), amount: n(500), payee: at(WALLET), deal: [9; 32], signers: signers.iter().map(|s| at(*s)).collect(), until: 300_000, live: true, paid: false, seats: n(2), buyer: at(D), bid: 0, posted: u128::from(ID) + 1 }
}

fn mint(signers: &[u8]) -> Motion {
    with(issue(&[(D, BOOK, 2, 0)]), |m| {
        m.calls = is(vec![Call { to: at(BOOK), value: U256::ZERO, data: note(signers, 250_000).bytes() }]);
        m.actions = is(vec![Action::Note(note(signers, 250_000))]);
        m.payers.clear();
        m.subscription = is(Some(lock(signers)));
        m.receipt = is(false);
    })
}

fn at_second(m: Motion, now: u128) -> Motion {
    with(m, |m| m.now = is(now))
}

fn finalized(m: Motion) -> Motion {
    with(m, |m| {
        rec(m).state = Recorded::Final;
        if !m.issue.is(&Vec::new()) {
            m.standing = is(Some(Stand { id: ID, expiry: EXPIRY }));
        }
    })
}

fn said(m: &Motion) -> (Capsule, State, Option<Cause>) {
    let v = judge(m);
    (v.capsule, v.state, v.cause)
}

fn void(m: &Motion) -> Option<Void> {
    match judge(m) {
        Verdict { state: State::Void, cause: Some(Cause::Void(v)), .. } => Some(v),
        _ => None,
    }
}

fn blocked(m: &Motion) -> Option<Blocked> {
    match judge(m) {
        Verdict { state: State::NotReady, cause: Some(Cause::Blocked(b)), keys, .. } => {
            assert!(!keys.iter().any(|k| matches!(k, Key::Execute | Key::PayIn | Key::Mint | Key::Finalize)), "{keys:?}");
            Some(b)
        }
        _ => None,
    }
}

#[test]
fn the_window_and_the_term_change_on_their_second() {
    let m = spend();
    let v = judge(&at_second(m.clone(), DEADLINE - 1));
    assert_eq!((v.capsule, v.state, &v.keys[..]), (Capsule::Veto, State::Open, &[Key::Object, Key::Affirm][..]));
    let v = judge(&at_second(m.clone(), DEADLINE));
    assert_eq!((v.capsule, v.state), (Capsule::Ready, State::Ready));
    assert!(v.keys.contains(&Key::Execute) && !v.keys.contains(&Key::Object), "victim: a holder who presses a veto the contract no longer takes: {:?}", v.keys);
    assert_eq!(said(&at_second(m.clone(), EXPIRY)).1, State::Ready);
    assert_eq!(said(&at_second(m, EXPIRY + 1)), (Capsule::Expired, State::Expired, None));
}

#[test]
fn half_of_the_seats_is_no_majority_and_one_more_is() {
    let half = |f: fn(&mut Motion)| with(structural(10), f);
    let agreed = |m: &mut Motion| m.affirmers = is(vec![at(LIN)]);
    let former = |m: &mut Motion| {
        m.me.seats = is(0);
        m.me.former = is(vec![(at(0x11), 4)]);
    };
    for (now, state) in [(DEADLINE - 1, State::Need), (DEADLINE, State::Short)] {
        assert_eq!(said(&at_second(half(agreed), now)), (Capsule::AwaitMajority, state, None));
        let fresh = judge(&at_second(half(|_| {}), now));
        assert_eq!((fresh.capsule, fresh.state), (Capsule::ToAffirm, state));
        assert!(fresh.keys.contains(&Key::Affirm));
        let old = judge(&at_second(half(former), now));
        assert_eq!((old.capsule, old.keys.contains(&Key::TakeOver), old.keys.contains(&Key::Affirm)), (Capsule::ToAffirm, true, false));
    }
    assert_eq!(said(&at_second(structural(11), DEADLINE - 1)).0, Capsule::Veto);
    assert_eq!(said(&structural(11)).0, Capsule::Ready);
    let counted = with(former_said(), |_| {});
    assert_eq!(said(&at_second(counted, DEADLINE - 1)).0, Capsule::AwaitMajority, "a former key that agreed is still counted, and moving its seats would take that away");
}

fn former_said() -> Motion {
    with(structural(10), |m| {
        m.me.seats = is(0);
        m.me.former = is(vec![(at(0x11), 4)]);
        m.affirmers = is(vec![at(0x11)]);
    })
}

#[test]
fn after_the_deadline_the_dry_run_speaks_for_the_majority_and_nothing_else_of_it_does() {
    let m = with(structural(10), |m| m.finalize = is(Dry::Passed));
    assert_eq!(said(&m).0, Capsule::Ready);
    let m = with(structural(11), |m| m.finalize = is(no("NoMajority")));
    assert_eq!(said(&m).0, Capsule::ToAffirm, "victim: a caller whose execution the contract refuses");
    let m = with(issue(&[(E, E, 3, 0)]), |m| {
        m.seats = is(23);
        m.finalize = is(no("SeatsChanged"));
    });
    let v = judge(&m);
    assert_eq!((v.capsule, v.keys.contains(&Key::Execute), v.keys.contains(&Key::FinalizeAside)), (Capsule::Ready, true, false), "an issue for nothing still executes after the seats changed, though it cannot be finalized");
}

#[test]
fn every_seat_agreeing_runs_ahead_of_the_window_unless_an_issue_stands() {
    let whole = with(structural(20), |m| {
        m.now = is(DEADLINE - 1);
        m.finalize = Read::Moot;
        m.affirmers = is(vec![at(LIN)]);
    });
    let v = judge(&whole);
    assert_eq!((v.capsule, &v.keys[..]), (Capsule::Ready, &[Key::Object, Key::Execute][..]));
    let stands = with(whole.clone(), |m| m.standing = is(Some(Stand { id: 3, expiry: DEADLINE + 5 })));
    assert_eq!(said(&stands), (Capsule::Veto, State::Open, None));
    let signed = with(mint(&[S1]), |m| {
        m.now = is(DEADLINE - 1);
        rec(m).affirmed = 20;
        m.finalize = Read::Moot;
    });
    assert_eq!(said(&signed).0, Capsule::Veto, "victim: a buyer whose seats are minted before he has signed");
    let bare = with(mint(&[]), |m| {
        m.now = is(DEADLINE - 1);
        rec(m).affirmed = 20;
        m.finalize = Read::Moot;
    });
    assert_eq!(said(&bare).0, Capsule::ToMint);
    for m in [whole, bare] {
        let v = judge(&with(m, |m| m.execute = Read::Moot));
        assert_eq!((v.unread, &v.keys[..]), (Some(Column::Execute), &[][..]), "victim: one whose execution, open ahead of the deadline, was never tried and is offered as if it had been");
    }
}

#[test]
fn each_of_the_twelve_voids_is_named_pending_and_final() {
    type Case = (Void, bool, Motion);
    let gated = || issue(&[(D, P, 5, 0)]);
    let manager = |active, epoch| {
        with(spend(), |m| {
            m.epoch = is(2);
            m.appointment = is(Appointment { active, epoch });
        })
    };
    let cases: Vec<Case> = vec![
        (Void::Closed, true, with(spend(), |m| m.successor = is(Some(at(0x5c))))),
        (Void::SeatsChanged, true, with(gated(), |m| m.seats = is(23))),
        (Void::PayerMoved, true, with(gated(), |m| m.payers.get_mut(&at(P)).expect("payer").current = is(at(0x99)))),
        (Void::Payers, true, issue(&[(D, P, 1, 0), (E, 0x33, 1, 0)])),
        (Void::OwnContract, true, issue(&[(LEDGER, LEDGER, 1, 0)])),
        (Void::SeatsOver, true, issue(&[(D, D, u64::MAX - 19, 0)])),
        (Void::Dismissed, false, manager(false, 3)),
        (Void::Reappointed, false, manager(true, 4)),
        (Void::Slot, true, with(mint(&[]), |m| m.count = is(u128::from(ID) + 2))),
        (Void::Late, true, with(mint(&[S1]), |m| m.calls = is(vec![Call { to: at(BOOK), value: U256::ZERO, data: note(&[S1], DEADLINE as u64 - 1).bytes() }]))),
        (Void::Note, true, with(mint(&[S1]), |m| m.calls = is(vec![Call { to: at(BOOK), value: U256::ZERO, data: vec![1, 2, 3, 4] }]))),
        (Void::Eth, true, with(spend(), |m| m.calls = is(vec![Call { to: at(WALLET), value: U256::ONE, data: vec![] }]))),
    ];
    assert_eq!(cases.iter().map(|c| c.0).collect::<Vec<_>>(), Void::ALL);
    for (v, both, m) in cases {
        assert_eq!(void(&m), Some(v));
        assert_eq!(void(&finalized(m.clone())), both.then_some(v), "{v:?} once finalized");
        let early = judge(&at_second(m.clone(), DEADLINE - 1));
        let keeps = if v == Void::Closed { vec![] } else { vec![Key::Object] };
        if !matches!(v, Void::Late) {
            assert_eq!((early.state, early.keys), (State::Void, keeps), "victim: a holder who cannot stop what the page calls void and the contract still performs: {v:?}");
        }
    }
    let seats = |s| void(&issue(&[(D, D, s, 0)]));
    assert_eq!((seats(u64::MAX - 20), seats(u64::MAX - 19)), (None, Some(Void::SeatsOver)));
    let folded = with(issue(&[(D, D, 1, 0)]), |m| m.issue = is(vec![Minted { holder: at(D), payer: at(D), seats: U256([0, 1, 0, 0]), amount: U256::ZERO }]));
    assert_eq!(void(&folded), Some(Void::SeatsOver));
}

#[test]
fn the_first_void_of_the_table_speaks_and_a_reading_it_needs_is_not_guessed() {
    let m = with(issue(&[(D, P, 1, 0), (LEDGER, 0x33, 1, 0)]), |m| m.seats = is(21));
    assert_eq!(void(&m), Some(Void::SeatsChanged));
    assert_eq!(void(&with(m.clone(), |m| m.seats = is(20))), Some(Void::Payers));
    assert_eq!(judge(&with(m, |m| m.seats_at_posting = Read::Unread)).unread, Some(Column::SeatsAtPosting));
}

#[test]
fn what_only_looks_like_a_minting_into_the_book_is_judged_by_what_anyone_may_execute() {
    let pays = with(spend(), |m| {
        m.calls = is(vec![Call { to: at(BOOK), value: U256::ZERO, data: vec![1, 2, 3, 4] }, Call { to: at(WALLET), value: U256::ZERO, data: vec![1; 100] }]);
        m.actions = is(vec![Action::Unrecognised, Action::Wallet(WalletAct::Pay { token: at(TOK), to: at(E), amount: n(100) })]);
        if let Read::Is(c) = &mut m.calls {
            c[0].data = note(&[], 1).bytes();
        }
    });
    assert_eq!(said(&pays).0, Capsule::Ready, "victim: holders who let a payment pass because a dead note in front of it made the page call it void");
    let gift = with(mint(&[]), |m| m.issue = is(vec![Minted { holder: at(E), payer: at(E), seats: n(2), amount: U256::ZERO }]));
    assert_eq!(said(&gift).0, Capsule::Ready);
}

#[test]
fn a_minting_that_does_not_match_is_void_exactly_where_the_book_refuses_it() {
    let bare = |f: &dyn Fn(&mut Motion)| with(mint(&[]), f);
    let data = |d: Vec<u8>| move |m: &mut Motion| m.calls = is(vec![Call { to: at(BOOK), value: U256::ZERO, data: d.clone() }]);
    assert_eq!(said(&mint(&[])).0, Capsule::ToMint);
    let tail = [note(&[], 250_000).bytes(), vec![0; 5]].concat();
    assert_eq!(void(&bare(&data(tail.clone()))), None, "victim: a buyer told his minting is void while the book still mints it");
    assert_eq!(void(&bare(&data(tail[..tail.len() - 6].to_vec()))), Some(Void::Note));
    let refused: Vec<(&str, Box<dyn Fn(&mut Motion)>)> = vec![
        ("no subscription here", Box::new(|m| m.subscription = is(None))),
        ("a subscription with signers", Box::new(|m| m.subscription = is(Some(lock(&[S1]))))),
        ("two calls", Box::new(|m| {
            if let Read::Is(c) = &mut m.calls {
                c.push(c[0].clone());
            }
        })),
        ("a share", Box::new(|m| rec(m).share = n(1))),
        ("another holder", Box::new(|m| m.issue = is(vec![Minted { holder: at(E), payer: at(BOOK), seats: n(2), amount: U256::ZERO }]))),
        ("other seats", Box::new(|m| m.issue = is(vec![Minted { holder: at(D), payer: at(BOOK), seats: n(3), amount: U256::ZERO }]))),
        ("a price", Box::new(|m| m.issue = is(vec![Minted { holder: at(D), payer: at(BOOK), seats: n(2), amount: n(1) }]))),
        ("two issues", Box::new(|m| m.issue = is(vec![Minted { holder: at(D), payer: at(BOOK), seats: n(2), amount: U256::ZERO }, Minted { holder: at(E), payer: at(BOOK), seats: n(2), amount: U256::ZERO }]))),
    ];
    for (what, f) in refused {
        assert_eq!(void(&with(mint(&[]), |m| f(m))), Some(Void::Note), "{what}");
    }
    for signers in [&[][..], &[S1]] {
        let paid = with(mint(signers), |m| {
            m.calls = is(vec![Call { to: at(BOOK), value: U256::ONE, data: note(signers, 250_000).bytes() }]);
            m.eth = is(n(5));
        });
        assert_eq!(void(&paid), Some(Void::Note), "victim: a buyer asked to sign for seats that can never be minted: the note takes no ether");
    }
    let first = with(mint(&[]), |m| m.calls = is(vec![Call { to: at(0xbe), value: U256::ZERO, data: note(&[], 250_000).bytes() }]));
    assert_eq!(void(&first), Some(Void::Note));
    let priced = with(mint(&[S1]), |m| m.issue = is(vec![Minted { holder: at(D), payer: at(BOOK), seats: n(3), amount: n(1) }]));
    assert_eq!(void(&priced), None, "with signers the book reads no roster: the gate does");
    assert_eq!(void(&with(mint(&[S1]), |m| m.subscription = is(Some(lock(&[]))))), Some(Void::Note), "a note with signers over money that names none");
    assert_eq!(void(&with(mint(&[0]), |m| m.subscription = is(None))), Some(Void::Note), "nobody signs for the zero address");
    assert_eq!(void(&with(mint(&[S1]), |m| m.subscription = is(None))), None, "the money is on another chain");
}

#[test]
fn a_subscriptions_time_ends_a_minting_only_while_its_money_was_never_paid() {
    let of = |f: fn(&mut Lock)| {
        with(mint(&[S1]), |m| {
            let mut k = lock(&[S1]);
            f(&mut k);
            m.subscription = is(Some(k));
        })
    };
    assert_eq!(void(&of(|k| k.until = DEADLINE - 1)), Some(Void::Late));
    assert_eq!(void(&of(|k| k.live = false)), Some(Void::Late));
    let paid = of(|k| (k.live, k.paid, k.until) = (false, true, 1));
    assert_eq!(said(&paid).0, Capsule::ToFinalize, "victim: a buyer whose money the company has and whose seats the page says can no longer be minted");
    assert_eq!(void(&of(|k| k.until = DEADLINE)), None);
}

#[test]
fn a_manager_who_held_seats_when_posting_leaves_no_void_behind() {
    let m = with(spend(), |m| m.appointment = is(Appointment { active: false, epoch: 9 }));
    assert_eq!(said(&m).0, Capsule::Ready);
    let gone = with(spend(), |m| {
        m.epoch = is(1);
        m.appointment = is(Appointment { active: true, epoch: 1 });
        m.finalize = is(no("ManagerGone"));
    });
    assert_eq!(void(&gone), Some(Void::Dismissed));
    let back = with(gone, |m| {
        m.appointment = is(Appointment { active: false, epoch: 2 });
        m.finalize = is(Dry::Passed);
    });
    assert_eq!(void(&back), Some(Void::Dismissed), "no dry run turns a void back");
}

#[test]
fn the_standing_issue_of_the_standards_own_plays() {
    let x = finalized(issue(&[(D, P, 5, 0)]));
    let v = judge(&with(x.clone(), |m| m.me.key = at(P)));
    assert_eq!((v.capsule, v.keys.contains(&Key::PayIn)), (Capsule::ToPay, true));
    assert_eq!(said(&x).0, Capsule::AwaitPay);
    let stand = Stand { id: ID - 1, expiry: 150_000 };
    let y = with(issue(&[(E, E, 3, 0)]), |m| {
        m.standing = is(Some(stand));
        m.execute = is(no("Held"));
    });
    assert_eq!(blocked(&y), Some(Blocked::Held { id: ID - 1, until: 150_000 }));
    assert_eq!(judge(&y).unfinal, Some(Blocked::Held { id: ID - 1, until: 150_000 }));
    let plain = with(spend(), |m| m.standing = is(Some(stand)));
    assert_eq!(said(&plain).0, Capsule::Ready, "an act that mints nothing passes as ever");
    let lapsed = with(y, |m| {
        m.standing = is(None);
        m.execute = is(Dry::Passed);
    });
    assert_eq!(said(&lapsed).0, Capsule::Ready);
    let closed = with(x, |m| m.successor = is(Some(at(0x5c))));
    assert_eq!(void(&closed), Some(Void::Closed), "the last act ran while the issue stood");
}

#[test]
fn a_contribution_waits_for_each_holder_and_a_finalized_one_fires_again() {
    let ready = Funder { holder: at(LIN), seats: 10, binding: is(Some((at(0xf1), true))), balance: is(n(100)), allowance: is(n(100)) };
    let m = |third: Funder| {
        with(spend(), |m| {
            (rec(m).token, rec(m).share) = (at(TOK), n(10));
            m.calls = is(vec![Call { to: at(0x5a), value: U256::ZERO, data: vec![] }]);
            m.actions = is(vec![Action::Unrecognised]);
            m.funders = is(vec![ready, Funder { holder: at(WANG), seats: 6, ..ready }, third]);
            m.execute = is(no("PullFailed"));
        })
    };
    let c = Funder { holder: at(3), seats: 4, binding: is(Some((at(0xf3), false))), balance: is(n(40)), allowance: is(n(40)) };
    for (f, lack) in [(c, Lack::Unaccepted), (Funder { binding: is(None), ..c }, Lack::Unbound), (Funder { binding: ready.binding, balance: is(n(39)), ..c }, Lack::Balance), (Funder { binding: ready.binding, allowance: is(n(39)), ..c }, Lack::Allowance)] {
        let m = m(f);
        assert_eq!(blocked(&m), Some(Blocked::Unfunded(vec![(at(3), lack)])));
        assert!(judge(&m).keys.contains(&Key::FinalizeAside), "what passed may be fixed before the holders are ready");
        assert_eq!(blocked(&finalized(m)), Some(Blocked::Unfunded(vec![(at(3), lack)])));
    }
    let off = with(m(Funder { binding: ready.binding, ..c }), |m| m.execute = is(Dry::Refused(inside("NotPending"))));
    assert_eq!(blocked(&off), Some(Blocked::Refused(inside("NotPending"))));
    assert_eq!(said(&with(finalized(off), |m| m.execute = is(Dry::Passed))).0, Capsule::Ready);
}

#[test]
fn the_wallet_is_short_by_what_the_ledger_and_the_same_act_do_not_bring() {
    let short = |f: &dyn Fn(&mut Motion)| {
        blocked(&with(spend(), |m| {
            m.execute = is(Dry::Refused(inside("TransferFailed")));
            m.actions = is(vec![Action::Wallet(WalletAct::Pay { token: at(TOK), to: at(E), amount: n(150) })]);
            f(m);
        }))
    };
    let by = |v| Some(Blocked::WalletShort { token: at(TOK), by: n(v) });
    assert_eq!(short(&|_| {}), by(50));
    let kept = |bps, cap: u64, retained: u64, start| move |m: &mut Motion| {
        let p = m.purses.get_mut(&at(TOK)).expect("a purse");
        p.unbooked = is(n(1_000));
        p.retention = is(Retention { bps, cap: n(cap), period: 1_000, start, retained: n(retained) });
    };
    assert_eq!(short(&kept(300, 0, 0, 0)), by(20), "three per cent of what arrived is booked in first");
    assert_eq!(short(&kept(300, 40, 30, DEADLINE as u64)), by(40), "no more than the cap leaves");
    assert_eq!(short(&kept(300, 40, 30, DEADLINE as u64 - 1_000)), by(20), "a new period opens the cap");
    assert_eq!(short(&|m| {
        (rec(m).token, rec(m).share) = (at(TOK), n(2));
        m.funders = is(Vec::new());
    }), by(10), "what the act pulls it may pay out at once");
    let bid = |payer| BookAct::Bid { subscribes: false, token: at(TOK), price: n(30), seats: n(4), payer, until: n(150_000), terms: Terms::Posted(n(1)) };
    assert_eq!(short(&|m| {
        kept(300, 0, 0, 0)(m);
        m.actions = is(vec![Action::UpperBook { company: at(0x77), act: bid(at(WALLET)) }]);
    }), by(20), "a price drawn on an allowance books nothing in");
    assert_eq!(short(&|m| m.actions = is(vec![Action::UpperBook { company: at(0x77), act: bid(at(0x44)) }])), Some(Blocked::Refused(inside("TransferFailed"))));
    assert_eq!(short(&|m| {
        m.actions = is(vec![Action::Wallet(WalletAct::Pay { token: at(TOK), to: at(E), amount: n(50) })]);
        m.stuck = is(Some(Stuck::Recipient));
    }), Some(Blocked::Frozen(Stuck::Recipient)));
}

#[test]
fn a_priced_issue_waits_for_its_payer_and_says_what_he_still_owes() {
    let mine = |f: &dyn Fn(&mut Payer)| {
        with(issue(&[(D, P, 5, 500)]), |m| {
            m.me.key = at(P);
            m.execute = is(no("PullFailed"));
            f(m.payers.get_mut(&at(P)).expect("payer"));
        })
    };
    let v = judge(&mine(&|p| (p.consented, p.allowance) = (is(false), is(U256::ZERO))));
    assert_eq!((v.capsule, &v.owes[..], v.keys.contains(&Key::PayIn)), (Capsule::ToPay, &[Lack::Allowance, Lack::Consent][..], true), "victim: a payer never told it is his turn because he has not paid yet");
    let v = judge(&mine(&|p| p.balance = is(n(499))));
    assert_eq!((v.capsule, v.cause), (Capsule::NotReady, Some(Cause::Blocked(Blocked::PayerShort))));
    let done = with(mine(&|_| {}), |m| m.execute = is(Dry::Passed));
    assert_eq!((judge(&done).capsule, judge(&done).owes), (Capsule::ToPay, vec![]));
    let company = with(done, |m| {
        m.me.key = at(LIN);
        m.me.payer_voice = is(true);
    });
    let v = judge(&company);
    assert_eq!((v.capsule, v.keys.contains(&Key::PayAsCompany), v.keys.contains(&Key::FinalizeAside)), (Capsule::AwaitPay, true, true));
}

#[test]
fn a_minting_with_signers_is_finalized_then_signed_then_minted() {
    let m = mint(&[S1, S2]);
    let v = judge(&m);
    assert_eq!((v.capsule, v.state, v.keys.contains(&Key::Finalize)), (Capsule::ToFinalize, State::Settle, true));
    let f = finalized(m.clone());
    assert_eq!(said(&f), (Capsule::AwaitSign, State::Sign, None));
    assert_eq!(said(&with(f.clone(), |m| m.me.to_sign = is(true))).0, Capsule::ToSign);
    let signed = with(f.clone(), |m| m.receipt = is(true));
    let v = judge(&signed);
    assert_eq!((v.capsule, v.state, v.keys.contains(&Key::Mint)), (Capsule::ToMint, State::Sign, true));

    let lost = |m: Motion| with(m, |m| m.other_chain_refused = is(true));
    for m in [m, f.clone()] {
        assert_eq!(blocked(&lost(m)), Some(Blocked::OtherChainRefused), "victim: a buyer asked to sign for seats one chain has already refused");
    }
    assert_eq!(said(&lost(signed)).0, Capsule::ToMint, "once all have signed the other chains still mint");
    let other = with(f, |m| m.subscription = is(Some(lock(&[S1]))));
    assert_eq!(blocked(&other), Some(Blocked::SignersDiffer));
    let paid = with(other, |m| {
        if let Read::Is(Some(k)) = &mut m.subscription {
            (k.live, k.paid) = (false, true);
        }
    });
    assert_eq!(said(&paid).0, Capsule::AwaitSign, "the money once paid, the note's own signers mint");
}

#[test]
fn a_minting_without_signers_waits_until_the_company_stands_alone() {
    let m = with(mint(&[]), |m| {
        m.alone = is(false);
        m.register = is(Register::Aligned);
        m.execute = is(no("NotAlone"));
    });
    assert_eq!(blocked(&m), Some(Blocked::NotAlone));
    let v = judge(&mint(&[]));
    assert_eq!((v.capsule, v.state, v.keys.contains(&Key::FinalizeAside)), (Capsule::ToMint, State::Settle, false));
}

fn of_kind(kind: Kind, f: impl FnOnce(&mut Motion)) -> Motion {
    with(structural(16), |m| {
        m.kind = Some(kind);
        m.outside = Outside {
            superseded: is(false),
            rolls_same: is(true),
            twin: is(Some(State::Ready)),
            trades_open: is(false),
            shut: is(None),
            already_frozen: is(false),
            already_issued: is(false),
            bid_open: is(true),
            free_seats: is(n(4)),
            unbound: is(None),
            period: Read::Moot,
            venue: Read::Moot,
            upper: Read::Moot,
        };
        f(m);
    })
}

#[test]
fn what_the_contract_does_not_compare_is_refused_by_the_readings_though_the_dry_run_passes() {
    type Turn = Box<dyn FnOnce(&mut Motion)>;
    let cases: Vec<(Kind, Turn, Blocked)> = vec![
        (Kind::Upgrade, Box::new(|m| m.outside.rolls_same = is(false)), Blocked::RollsDiffer),
        (Kind::DropChain, Box::new(|m| m.outside.trades_open = is(true)), Blocked::TradesOpen),
        (Kind::BuyUpper, Box::new(|m| m.outside.shut = is(Some(Shut::Adding))), Blocked::Shut(Shut::Adding)),
        (Kind::SellUpper, Box::new(|m| m.outside.shut = is(Some(Shut::CopiesApart))), Blocked::Shut(Shut::CopiesApart)),
        (Kind::HoldUpper, Box::new(|m| m.outside.already_frozen = is(true)), Blocked::AlreadyFrozen),
    ];
    for (kind, turn, want) in cases {
        let clean = of_kind(kind, |_| {});
        assert_eq!(said(&clean).0, Capsule::Ready, "{kind:?}");
        let v = judge(&of_kind(kind, turn));
        assert_eq!((v.state, v.cause), (State::NotReady, Some(Cause::Blocked(want.clone()))), "victim: a company whose act passes the dry run and leaves its register apart");
        assert!(want.by_reading_alone() && want.contract_says().is_empty());
        assert!(!v.keys.contains(&Key::Execute));
    }
    let residual = of_kind(Kind::DropChain, |m| {
        m.outside.trades_open = is(true);
        m.register = is(Register::Residual);
    });
    assert_eq!(said(&residual).0, Capsule::Ready, "a copy that only strikes its own records waits for no trade");
    for (register, want) in [(Register::Apart, Some(Blocked::CopiesApart)), (Register::Residual, None), (Register::Aligned, None)] {
        assert_eq!(blocked(&with(issue(&[(E, E, 1, 0)]), |m| m.register = is(register))), want);
    }
    assert_eq!(judge(&with(issue(&[(E, E, 1, 0)]), |m| m.register = is(Register::Unread))).unread, Some(Column::Register));
    let again = with(issue(&[(E, E, 1, 0)]), |m| {
        m.kind = Some(Kind::Issue);
        m.outside.already_issued = is(true);
    });
    assert_eq!(blocked(&again), Some(Blocked::AlreadyIssued));
}

#[test]
fn ether_sent_to_a_contract_of_the_standard_never_goes_whatever_the_company_holds() {
    let paying = |to: At| {
        with(spend(), |m| {
            m.calls = is(vec![Call { to, value: U256::ONE, data: vec![] }]);
            m.eth = is(n(9));
        })
    };
    use chelek_literals::standard::{CURRENT, SUCCESSION};
    for to in [at(CO), at(WALLET), at(LEDGER), at(BOOK), CURRENT.copies.at, CURRENT.clock.at, SUCCESSION.at] {
        assert_eq!(void(&paying(to)), Some(Void::Eth), "victim: holders told a proposal is ready that no one can execute");
    }
    assert_eq!(void(&paying(at(0xbe))), None, "another contract may take it");
}

#[test]
fn a_retention_the_company_would_refuse_cannot_be_written() {
    let of = |bps, cap: u64, period| Keep::of(at(TOK), bps, n(cap), period).is_some();
    assert_eq!([of(10_000, 0, 0), of(10_001, 0, 0), of(1, 5, 1), of(1, 5, 0)], [true, false, true, false], "victim: holders who pass a rule that dies at its execution");
}

#[test]
fn a_transfer_that_will_not_go_is_told_by_what_the_probe_found() {
    let of = |r: Dry, s| {
        blocked(&with(spend(), |m| {
            m.execute = is(r.clone());
            m.stuck = is(s);
        }))
    };
    let silent = Refusal::of_call(0, Inner::Bytes(vec![]));
    assert_eq!(of(no("PullFailed"), Some(Stuck::Payer(at(P)))), Some(Blocked::Frozen(Stuck::Payer(at(P)))));
    assert_eq!(of(Dry::Refused(silent.clone()), Some(Stuck::Token)), Some(Blocked::Frozen(Stuck::Token)), "a coin that refuses without a word");
    assert_eq!(of(Dry::Refused(silent.clone()), None), Some(Blocked::Refused(silent.clone())));
    assert_eq!((silent.last(), silent.path()), (None, vec!["CallFailed".to_string(), "0".into(), "0x".into()]));
    assert_eq!(of(Dry::Refused(inside("NotPending")), Some(Stuck::Token)), Some(Blocked::Refused(inside("NotPending"))));
    assert_eq!(Refusal::named("OutOfGas"), None, "what is no error of the contracts is no refusal of theirs");
}

#[test]
fn each_kinds_own_reasons_are_read_before_the_dry_run_is_quoted() {
    let refused = |kind, f: &dyn Fn(&mut Motion)| {
        blocked(&of_kind(kind, |m| {
            m.execute = is(Dry::Refused(inside("NotPending")));
            f(m);
        }))
    };
    for (twin, want) in [(Some(State::Open), Blocked::TwinVeto), (Some(State::Short), Blocked::TwinShort), (Some(State::Expired), Blocked::TwinOver), (None, Blocked::TwinOver)] {
        assert_eq!(refused(Kind::Upgrade, &|m| m.outside.twin = is(twin)), Some(want));
    }
    let good = Period { active: true, ended: false, after_end: false, paid: false, earlier_unpaid: false, begun: true, same_amount: true };
    for (p, want) in [
        (Period { active: false, ..good }, Blocked::ContractIdle),
        (Period { earlier_unpaid: true, ..good }, Blocked::PeriodBefore),
        (Period { begun: false, ..good }, Blocked::PeriodAhead),
        (Period { same_amount: false, ..good }, Blocked::AmountChanged),
    ] {
        assert_eq!(refused(Kind::Venue, &|m| m.outside.period = is(p)), Some(want));
    }
    let v = Venue { over: None, order_moved: false, contract_moved: false, short_of: None };
    assert_eq!(refused(Kind::Venue, &|m| m.outside.venue = is(Venue { order_moved: true, ..v })), Some(Blocked::OrderMoved));
    assert_eq!(refused(Kind::Venue, &|m| m.outside.venue = is(Venue { contract_moved: true, ..v })), Some(Blocked::ContractMoved));
    assert_eq!(refused(Kind::Venue, &|m| m.outside.venue = is(Venue { short_of: Some(at(TOK)), ..v })), Some(Blocked::CompanyShort { token: at(TOK) }));
    let freeze = |seats, until| Action::UpperBook { company: at(0x77), act: BookAct::Freeze { deal: [0; 32], to: at(E), seats: n(seats), signers: vec![], until: n(until) } };
    assert_eq!(refused(Kind::HoldUpper, &|m| m.actions = is(vec![freeze(1, DEADLINE as u64)])), Some(Blocked::TermOver));
    assert_eq!(refused(Kind::HoldUpper, &|m| m.actions = is(vec![freeze(5, 150_000)])), Some(Blocked::SeatsShort { free: n(4) }));
    assert_eq!(refused(Kind::HoldUpper, &|m| m.outside.unbound = is(Some(at(E)))), Some(Blocked::Unbound(at(E))));
    assert_eq!(refused(Kind::SellUpper, &|m| m.outside.bid_open = is(false)), Some(Blocked::BidGone));
    let sent = |m: &mut Motion| m.actions = is(vec![Action::Upper { company: at(0x77), act: UpperAct::TransferSeats { to: at(E), seats: n(5) } }]);
    assert_eq!(refused(Kind::SendUpper, &sent), Some(Blocked::SeatsShort { free: n(4) }));
    assert_eq!(refused(Kind::PayUpper, &|m| m.outside.upper = is(State::Expired)), Some(Blocked::UpperOver));
    assert_eq!(refused(Kind::Call, &|_| {}), Some(Blocked::Refused(inside("NotPending"))));
}

#[test]
fn what_no_longer_needs_doing_keeps_only_the_veto() {
    let good = Period { active: true, ended: false, after_end: false, paid: false, earlier_unpaid: false, begun: true, same_amount: true };
    let v = Venue { over: Some(Needless::ConfirmPassed), order_moved: false, contract_moved: false, short_of: None };
    let venue = |f: &dyn Fn(&mut Outside)| of_kind(Kind::Venue, |m| f(&mut m.outside));
    let cases = [
        (venue(&|o| o.period = is(Period { ended: true, ..good })), Needless::ContractEnded),
        (venue(&|o| o.period = is(Period { after_end: true, ..good })), Needless::PeriodAfterEnd),
        (venue(&|o| o.period = is(Period { paid: true, ..good })), Needless::PeriodPaid),
        (venue(&|o| o.venue = is(v)), Needless::ConfirmPassed),
        (of_kind(Kind::AffirmUpper, |m| m.outside.upper = is(State::Vetoed)), Needless::UpperOver),
        (of_kind(Kind::Contribution, |m| m.outside.upper = is(State::Executed)), Needless::UpperOver),
    ];
    for (m, why) in cases {
        assert_eq!(said(&m), (Capsule::NoNeed, State::NoNeed, Some(Cause::Needless(why))));
        assert_eq!(judge(&m).keys, []);
        assert_eq!(judge(&at_second(m, DEADLINE - 1)).keys, [Key::Object], "the contract does not know it is no longer needed, and the veto is the only stop");
    }
}

#[test]
fn an_upgrade_a_newer_one_took_the_place_of_says_so_in_its_cause() {
    let redone = of_kind(Kind::Upgrade, |m| m.outside.superseded = is(true));
    for (m, keys) in [(redone.clone(), vec![]), (finalized(redone.clone()), vec![]), (at_second(redone.clone(), DEADLINE - 1), vec![Key::Object])] {
        assert_eq!(said(&m), (Capsule::Superseded, State::Superseded, Some(Cause::Superseded)), "victim: one who goes by the cause, never told that a newer upgrade took its place while the contract would still perform this one");
        assert_eq!(judge(&m).keys, keys);
    }
    assert_eq!(Cause::Superseded.word(), "redo");
    assert!(Void::ALL.iter().all(|v| v.word() != Cause::Superseded.word()));
    let closed = with(redone.clone(), |m| m.successor = is(Some(at(0x5c))));
    assert_eq!(void(&closed), Some(Void::Closed), "a void of the table speaks first");
    assert_eq!(judge(&with(redone, |m| m.outside.superseded = Read::Unread)).unread, Some(Column::Outside));
}

#[test]
fn the_eight_readings_give_each_its_own_word_and_key() {
    let shares = |m: Motion| {
        with(m, |m| {
            (rec(m).token, rec(m).share) = (at(TOK), n(1));
            m.funders = is(Vec::new());
        })
    };
    let two = || [spend(), structural(16), issue(&[(D, D, 1, 0)]), issue(&[(D, P, 1, 0)]), issue(&[(D, D, 1, 9)])];
    let want = [(Capsule::Ready, Key::Execute), (Capsule::Ready, Key::Execute), (Capsule::Ready, Key::Execute), (Capsule::AwaitPay, Key::FinalizeAside), (Capsule::AwaitPay, Key::FinalizeAside)];
    for (i, (m, (capsule, key))) in two().into_iter().chain(two().into_iter().map(shares)).zip(want.into_iter().cycle()).enumerate() {
        let v = judge(&m);
        assert_eq!((v.capsule, v.keys.contains(&key)), (capsule, true), "{i}: {v:?}");
    }
}

#[test]
fn a_reading_that_is_missing_is_said_and_gives_no_key() {
    type Turn = fn(&mut Motion);
    let blanks: Vec<(Column, Motion, Turn)> = vec![
        (Column::Record, spend(), |m| m.record = Read::Unread),
        (Column::Now, spend(), |m| m.now = Read::Unread),
        (Column::Calls, spend(), |m| m.calls = Read::Unread),
        (Column::Issue, spend(), |m| m.issue = Read::Unread),
        (Column::Successor, spend(), |m| m.successor = Read::Unread),
        (Column::Epoch, spend(), |m| m.epoch = Read::Unread),
        (Column::Appointment, with(spend(), |m| m.epoch = is(1)), |m| m.appointment = Read::Unread),
        (Column::Seats, structural(16), |m| m.seats = Read::Unread),
        (Column::SeatsAtPosting, issue(&[(D, P, 1, 0)]), |m| m.seats_at_posting = Read::Unread),
        (Column::Payer, issue(&[(D, P, 1, 0)]), |m| m.payers.clear()),
        (Column::Finalize, structural(16), |m| m.finalize = Read::Unread),
        (Column::Execute, spend(), |m| m.execute = Read::Unread),
        (Column::Execute, spend(), |m| m.execute = Read::Moot),
        (Column::Actions, with(spend(), |m| m.execute = is(no("NotFounded"))), |m| m.actions = Read::Unread),
        (Column::Purse, with(spend(), |m| m.execute = is(no("NotFounded"))), |m| m.purses.clear()),
        (Column::Standing, with(issue(&[(E, E, 1, 0)]), |m| m.execute = is(no("NotFounded"))), |m| m.standing = Read::Unread),
        (Column::Count, mint(&[]), |m| m.count = Read::Unread),
        (Column::Subscription, mint(&[S1]), |m| m.subscription = Read::Unread),
        (Column::Receipt, finalized(mint(&[S1])), |m| m.receipt = Read::Unread),
        (Column::OtherChains, mint(&[S1]), |m| m.other_chain_refused = Read::Unread),
        (Column::Alone, with(mint(&[]), |m| m.execute = is(no("NotFounded"))), |m| m.alone = Read::Unread),
        (Column::Register, mint(&[S1]), |m| m.register = Read::Unread),
        (Column::Eth, with(spend(), |m| m.calls = is(vec![Call { to: at(E), value: U256::ONE, data: vec![] }])), |m| m.eth = Read::Unread),
        (Column::Affirmers, at_second(structural(3), 5), |m| m.affirmers = Read::Unread),
        (Column::Me, at_second(spend(), 5), |m| m.me.seats = Read::Unread),
        (Column::Outside, of_kind(Kind::Upgrade, |_| {}), |m| m.outside.rolls_same = Read::Unread),
    ];
    for (column, m, blank) in blanks {
        let v = judge(&with(m, blank));
        assert_eq!((v.capsule, v.state, v.unread, &v.keys[..]), (Capsule::Unread, State::Unread, Some(column), &[][..]), "victim: a holder shown an answer the readings do not carry: {column:?}");
    }
    let before = at_second(with(spend(), |m| (m.execute, m.finalize, m.standing, m.purses) = (Read::Moot, Read::Moot, Read::Unread, BTreeMap::new())), DEADLINE - 1);
    assert_eq!(said(&before).0, Capsule::Veto, "what this moment does not ask is not missed");
    let done = with(spend(), |m| {
        rec(m).state = Recorded::Executed;
        (m.now, m.calls, m.issue, m.successor) = (Read::Unread, Read::Unread, Read::Unread, Read::Unread);
    });
    assert_eq!(said(&done).0, Capsule::Executed);
}

fn unread(m: &Motion, column: Column) {
    let v = judge(m);
    assert_eq!((v.capsule, v.state, v.unread, v.cause, &v.keys[..]), (Capsule::Unread, State::Unread, Some(column), None, &[][..]));
}

#[test]
fn a_contribution_to_a_proposal_above_whose_state_was_not_read_gives_no_key() {
    for upper in [Read::Unread, is(State::Unread)] {
        for dry in [Dry::Passed, no("NotFounded")] {
            unread(&of_kind(Kind::Contribution, |m| (m.outside.upper, m.execute) = (upper, is(dry.clone()))), Column::Outside);
        }
    }
    assert!(judge(&of_kind(Kind::Contribution, |m| m.outside.upper = is(State::Open))).keys.contains(&Key::Execute));
}

#[test]
fn an_affirmation_of_a_proposal_above_whose_state_was_not_read_gives_no_key() {
    for upper in [Read::Unread, is(State::Unread)] {
        for dry in [Dry::Passed, no("NotFounded")] {
            unread(&of_kind(Kind::AffirmUpper, |m| (m.outside.upper, m.execute) = (upper, is(dry.clone()))), Column::Outside);
        }
    }
    assert!(judge(&of_kind(Kind::AffirmUpper, |m| m.outside.upper = is(State::Open))).keys.contains(&Key::Execute));
}

#[test]
fn a_payment_above_that_will_not_go_is_not_explained_by_a_state_that_was_not_read() {
    for upper in [Read::Unread, is(State::Unread)] {
        unread(&of_kind(Kind::PayUpper, |m| (m.outside.upper, m.execute) = (upper, is(no("NotFounded")))), Column::Outside);
    }
}

#[test]
fn a_chain_is_not_dropped_on_a_register_that_was_not_read() {
    for register in [Read::Unread, is(Register::Unread)] {
        for trades in [false, true] {
            unread(&of_kind(Kind::DropChain, |m| (m.register, m.outside.trades_open) = (register, is(trades))), Column::Register);
        }
    }
}

#[test]
fn who_looks_decides_the_keys_and_never_the_contracts_part() {
    let who = |f: fn(&mut Me), m: Motion| judge(&with(m, |m| f(&mut m.me))).keys;
    let nobody: fn(&mut Me) = |me| me.seats = is(0);
    let early = || at_second(spend(), DEADLINE - 1);
    assert_eq!(who(nobody, early()), []);
    assert_eq!(who(nobody, spend()), [Key::Execute]);
    let above: fn(&mut Me) = |me| (me.seats, me.through, me.upper_voice) = (is(0), is(true), is(true));
    assert_eq!(who(above, early()), [Key::ObjectThrough, Key::AffirmAsCompany]);
    assert_eq!(who(above, structural(3)), [Key::AffirmAsCompany], "past the deadline short of a majority nothing else is left");
    let stale: fn(&mut Me) = |me| me.current = is(false);
    assert_eq!(who(stale, early()), []);
    let holder: fn(&mut Me) = |_| {};
    assert_eq!(who(holder, spend()), [Key::Execute, Key::Sweep(at(TOK))]);
    let manager = with(spend(), |m| {
        m.epoch = is(1);
        m.appointment = is(Appointment { active: true, epoch: 1 });
    });
    assert_eq!(who(holder, manager.clone()), [Key::Execute, Key::Dismiss, Key::Sweep(at(TOK))]);
    assert_eq!(who(holder, finalized(manager)), [Key::Execute, Key::Sweep(at(TOK))], "once finalized the dismissal unmakes nothing");
    let round = with(spend(), |m| {
        (rec(m).token, rec(m).share) = (at(TOK), n(5));
        m.funders = is(Vec::new());
        m.me.funds_myself = is(true);
    });
    assert_eq!(who(holder, round), [Key::Execute, Key::RevokeFunding], "what is pulled and paid at once the sweep cannot stop");
}

#[test]
fn every_reason_the_contract_gives_is_one_of_its_own_errors() {
    let names = chelek_literals::contract::names();
    let all = [
        Blocked::Held { id: 0, until: 0 },
        Blocked::Unfunded(vec![]),
        Blocked::WalletShort { token: at(0), by: n(0) },
        Blocked::Frozen(Stuck::Token),
        Blocked::PayerShort,
        Blocked::TwinVeto,
        Blocked::TwinShort,
        Blocked::TwinOver,
        Blocked::ContractIdle,
        Blocked::NotAlone,
        Blocked::SignersDiffer,
        Blocked::BidGone,
        Blocked::TermOver,
        Blocked::SeatsShort { free: n(0) },
        Blocked::Unbound(at(0)),
        Blocked::UpperOver,
        Blocked::SeatsMoved,
        Blocked::Refused(inside("NotPending")),
    ];
    for e in all.iter().flat_map(|b| b.contract_says()).chain(Void::ALL.iter().flat_map(|v| v.contract_says())) {
        assert!(names.contains(e), "{e} is no error of the contract");
    }
    assert!(all.iter().all(|b| !b.by_reading_alone()));
}
