use chelek_literals::u256::U256;
use chelek_proposal::act::selector;
use chelek_proposal::Call;
use chelek_rules::book::{bid_state, collect, counted, frozen_by, pays, slot, Bid, BidState, Collect, Freeze, FreezeState, Held, Holds, Lock, LockState, Refund, Slot, Standing, Wanted};
use chelek_rules::issue::{farthest, Proposed};
use chelek_rules::motion::State;
use chelek_rules::note::Note;
use chelek_rules::read::{At, Colour, Read};

fn n(v: u64) -> U256 {
    U256::from_u64(v)
}

const BOOK: At = [0xb0; 20];
const S1: At = [0x51; 20];
const S2: At = [0x52; 20];
const DEAL: [u8; 32] = [9; 32];
const OTHER: [u8; 32] = [8; 32];
const UNTIL: u128 = 86_400;

fn lock(bid: u64, signers: &[At]) -> Lock {
    Lock { id: 1, token: [0x70; 20], amount: n(300), payee: [0xc1; 20], deal: DEAL, signers: signers.to_vec(), until: UNTIL, live: true, paid: false, seats: n(3), buyer: [0xd; 20], bid, posted: 1 }
}

fn paid(k: Lock) -> Lock {
    Lock { live: false, paid: true, ..k }
}

fn returned(k: Lock) -> Lock {
    Lock { live: false, paid: false, ..k }
}

fn standing(signers: &[At], seats: u64, locks: Vec<Lock>) -> Standing {
    Standing {
        now: Read::Is(10),
        bid: Read::Is(Some(Bid { price: n(100), seats: n(seats), until: UNTIL, signers: signers.to_vec(), posted: 4 })),
        placed: Read::Is(n(10)),
        filled: Read::Is(n(10 - seats)),
        withdrawn: Read::Is(false),
        locks: Read::Is(locks),
        count: Read::Is(4),
        alone: Read::Is(true),
        closed: Read::Is(false),
        goes: Read::Is(true),
    }
}

fn said(s: &Standing) -> (BidState, Refund) {
    let a = bid_state(s);
    (a.state, a.refund)
}

#[test]
fn an_order_is_in_one_of_eight_states_and_says_when_its_money_is_free() {
    let after = Refund::After(UNTIL);
    let bare = standing(&[], 10, vec![]);
    let signed = |seats, locks| standing(&[S1], seats, locks);
    assert_eq!(said(&bare), (BidState::Open, after));
    assert_eq!(said(&standing(&[], 4, vec![])), (BidState::Part, after));
    assert_eq!(said(&signed(7, vec![lock(1, &[])])), (BidState::Busy, after));
    assert_eq!(bid_state(&signed(7, vec![lock(1, &[])])).busy, n(3));
    assert_eq!(said(&signed(7, vec![paid(lock(1, &[]))])), (BidState::Part, after));
    assert_eq!(said(&signed(0, vec![lock(1, &[]), paid(lock(1, &[]))])), (BidState::Busy, Refund::Never));
    assert_eq!(said(&signed(0, vec![paid(lock(1, &[])), returned(lock(1, &[]))])), (BidState::Filled, Refund::Never));
    assert_eq!(said(&signed(0, vec![returned(lock(1, &[]))])), (BidState::Back, Refund::Never));
    let gone = |s: Standing, withdrawn| Standing { bid: Read::Is(None), withdrawn: Read::Is(withdrawn), ..s };
    assert_eq!(said(&gone(signed(0, vec![paid(lock(1, &[]))]), true)), (BidState::Filled, Refund::Never), "victim: a buyer whose finished order turns to withdrawn because someone took its empty rest out");
    assert_eq!(said(&gone(standing(&[], 0, vec![]), false)), (BidState::Filled, Refund::Never));
    assert_eq!(said(&gone(standing(&[], 4, vec![]), true)), (BidState::Back, Refund::Never));
    assert_eq!(said(&Standing { count: Read::Is(5), ..bare.clone() }), (BidState::Void, Refund::Now));
    assert_eq!(said(&Standing { count: Read::Is(5), ..signed(10, vec![]) }), (BidState::Open, after), "an order with signers reads no count");
    assert_eq!(said(&Standing { now: Read::Is(UNTIL), ..bare.clone() }), (BidState::Open, after));
    assert_eq!(said(&Standing { now: Read::Is(UNTIL + 1), ..bare.clone() }), (BidState::Late, Refund::Now));
    assert_eq!(said(&Standing { alone: Read::Is(false), ..bare.clone() }), (BidState::Stuck, after));
    assert_eq!(said(&Standing { alone: Read::Is(false), ..signed(10, vec![]) }), (BidState::Open, after));
    for s in [bare.clone(), signed(10, vec![])] {
        assert_eq!(said(&Standing { closed: Read::Is(true), ..s }), (BidState::Stuck, after), "an order left on an upgraded company's old book");
    }
    let none = (BidState::Unread, Refund::Unread);
    let unheard = |s: Standing| said(&Standing { locks: Read::Unread, ..s });
    assert_eq!([unheard(Standing { count: Read::Is(5), ..bare.clone() }), unheard(Standing { now: Read::Is(UNTIL + 1), ..signed(10, vec![]) }), unheard(bare.clone())], [(BidState::Void, Refund::Now), (BidState::Late, Refund::Now), none], "what is over is over, whatever was sold from it");
    assert_eq!(said(&Standing::default()), none);
    assert_eq!(said(&Standing { count: Read::Unread, ..bare.clone() }), none);
    assert_eq!(said(&Standing { placed: Read::Unread, filled: Read::Unread, ..gone(bare.clone(), false) }), none);
    assert_eq!(said(&Standing { placed: Read::Unread, ..standing(&[], 4, vec![]) }), (BidState::Open, after), "without the log only the rest is known");
    assert_eq!((BidState::Filled.colour(), BidState::Busy.colour(), BidState::Void.colour()), (Colour::Green, Colour::Blue, Colour::Grey));
}

#[test]
fn an_order_says_how_many_seats_it_bought_and_never_that_frozen_money_can_be_had() {
    let three = standing(&[S1], 0, vec![paid(lock(1, &[])), returned(Lock { seats: n(7), ..lock(1, &[]) })]);
    let a = bid_state(&three);
    assert_eq!((a.state, a.sold), (BidState::Filled, Read::Is(n(3))), "victim: a buyer of ten told his order was filled when three seats came and the price of seven went back");
    let sold = |s: Standing| bid_state(&s).sold;
    assert_eq!((sold(standing(&[], 4, vec![])), sold(standing(&[S1], 10, vec![])), sold(standing(&[S1], 7, vec![lock(1, &[])]))), (Read::Is(n(6)), Read::Is(U256::ZERO), Read::Is(U256::ZERO)));
    assert_eq!(sold(Standing { filled: Read::Unread, ..standing(&[], 4, vec![]) }), Read::Unread);
    let late = Standing { now: Read::Is(UNTIL + 1), ..standing(&[], 10, vec![]) };
    assert_eq!(said(&Standing { goes: Read::Is(false), ..late.clone() }), (BidState::Late, Refund::Frozen), "victim: a buyer sent to take back money the issuer holds where it is");
    assert_eq!(said(&Standing { goes: Read::Unread, ..late }).1, Refund::Unread);
    assert_eq!(said(&Standing { goes: Read::Is(false), ..standing(&[], 10, vec![]) }), (BidState::Open, Refund::Frozen));
}

#[test]
fn the_locks_of_the_standards_lock_suite() {
    let (plain, named) = (lock(0, &[]), lock(0, &[S1]));
    let yes = Read::Is(true);
    for t in [10, UNTIL] {
        assert_eq!([plain.refund(t, Read::Is(1), yes), named.refund(t, Read::Is(9), yes)], [Refund::After(UNTIL); 2], "locked through its last second");
    }
    assert_eq!([plain.refund(UNTIL + 1, Read::Unread, yes), named.refund(UNTIL + 1, Read::Unread, yes)], [Refund::Now; 2]);
    assert_eq!(plain.refund(10, Read::Is(2), yes), Refund::Now, "a proposal past the one it names frees it early");
    assert_eq!(plain.refund(10, Read::Unread, yes), Refund::Unread);
    assert_eq!(lock(3, &[]).refund(10, Read::Is(9), yes), Refund::After(UNTIL), "the price of a sale waits for its own time");
    assert_eq!(returned(plain.clone()).refund(UNTIL + 1, Read::Is(9), yes), Refund::Never);
    assert_eq!([Read::Is(false), Read::Unread, Read::Moot].map(|goes| plain.refund(UNTIL + 1, Read::Is(1), goes)), [Refund::Frozen, Refund::Unread, Refund::Now], "a price that goes back to its order moves no money");
    assert_eq!(plain.state(Read::Unread), LockState::Held);
    assert_eq!(paid(plain.clone()).state(Read::Unread), LockState::Paid);
    assert_eq!(returned(plain).state(Read::Unread), LockState::BackToPayer);
    assert_eq!([Read::Is(true), Read::Is(false), Read::Unread].map(|r| returned(lock(3, &[])).state(r)), [LockState::BackToBid, LockState::BackToPayer, LockState::Back]);
}

#[test]
fn a_subscription_without_signers_has_one_place_and_says_who_has_it() {
    assert_eq!(slot(3, 4, false, false), Slot::Waiting);
    assert_eq!(slot(4, 4, true, false), Slot::Going);
    assert_eq!(slot(4, 4, false, false), Slot::Taken, "victim: a company that votes a minting the book will never fire");
    assert_eq!(slot(5, 4, false, false), Slot::Gone);
    assert_eq!(slot(5, 4, true, true), Slot::Gone);
    assert_eq!([slot(3, 4, false, true), slot(4, 4, true, true)], [Slot::Closed; 2]);
}

fn call(to: At, data: Vec<u8>) -> Call {
    Call { to, value: U256::ZERO, data }
}

fn note(deal: [u8; 32]) -> Vec<u8> {
    Note { deal, signers: vec![S1], until: n(500) }.bytes()
}

#[test]
fn the_payment_gate_of_the_standards_gate_suite() {
    let k = lock(0, &[S1]);
    let ask = |calls: Option<Vec<Call>>| collect(&k, &BOOK, 10, &Read::Is(calls), Read::Is(true), Read::Is(true));
    let own = note(DEAL);
    assert_eq!(ask(Some(vec![call(BOOK, own.clone())])), Collect::WithTheSeats, "victim: a buyer whose price is swept out before his seats are minted");
    assert_eq!(ask(None), Collect::Pays, "the second after its expiry the minting stands no longer");
    for unrelated in [vec![call(BOOK, note(OTHER))], vec![]] {
        assert_eq!(ask(Some(unrelated)), Collect::Pays);
    }
    let subscription_of = selector("subscriptionOf(bytes32)");
    let variants = [
        vec![call([0xbe; 20], own.clone())],
        vec![call(BOOK, [&subscription_of[..], &DEAL].concat())],
        vec![call(BOOK, own[..35].to_vec())],
        vec![call([0xbe; 20], vec![]), call(BOOK, own.clone())],
    ];
    for v in variants {
        assert_eq!(ask(Some(v)), Collect::Pays);
    }
    let sel = &own[..4];
    let wild = |word: [u8; 32], v: u8| match v {
        0 => [sel, &word].concat(),
        1 => [sel, &word, &n(0x60).to_be(), &[0; 7]].concat(),
        2 => [sel, &word, &U256::MAX.to_be(), &n(500).to_be(), &n(1).to_be()].concat(),
        _ => [sel, &word, &n(0x60).to_be(), &n(500).to_be(), &U256::MAX.to_be()].concat(),
    };
    for v in 0..4 {
        assert_eq!(ask(Some(vec![call(BOOK, wild(DEAL, v))])), Collect::WithTheSeats, "the deal alone is read, whatever follows it");
        assert_eq!(ask(Some(vec![call(BOOK, wild(OTHER, v))])), Collect::Pays);
    }
    let at = |k: &Lock, now, receipt| collect(k, &BOOK, now, &Read::Is(None), receipt, Read::Is(true));
    assert_eq!([at(&k, UNTIL, Read::Is(true)), at(&k, UNTIL + 1, Read::Is(true)), at(&k, 10, Read::Is(false)), at(&paid(k.clone()), 10, Read::Is(true))], [Collect::Pays, Collect::Over, Collect::NoReceipt, Collect::Ended]);
    assert_eq!(collect(&k, &BOOK, 10, &Read::Unread, Read::Is(true), Read::Is(true)), Collect::Unread);
    let takes = |takes| collect(&k, &BOOK, 10, &Read::Is(None), Read::Is(true), takes);
    assert_eq!([takes(Read::Is(false)), takes(Read::Unread)], [Collect::Frozen, Collect::Unread], "a wallet its issuer froze takes no price");
    let sale = lock(3, &[]);
    assert_eq!(at(&sale, 10, Read::Is(true)), Collect::NoReceipt, "a sale's price is paid by the release of its hold alone");
    assert_eq!(collect(&sale, &BOOK, 10, &Read::Is(Some(vec![call(BOOK, own)])), Read::Is(true), Read::Is(true)), Collect::WithTheSeats);
}

const LIN: At = [1; 20];
const BUYER: At = [0xd; 20];

fn freeze(id: u64) -> Freeze {
    Freeze { id, seller: LIN, to: BUYER, seats: n(3), deal: DEAL, signers: vec![S1, S2], until: 100, live: true, moved: Read::Moot }
}

fn want(signers: &[At]) -> Wanted<'_> {
    Wanted { deal: DEAL, to: BUYER, seats: n(3), signers }
}

fn elsewhere<'a>(list: &'a [Freeze], w: &Wanted<'_>, now: u128) -> Option<Held<'a>> {
    counted(&Holds { list, ties: None, lock: 1, sellers: &[LIN] }, w, now)
}

#[test]
fn a_seller_counts_only_his_own_hold_and_a_signer_any_that_gives_the_same_seats() {
    let both = [S1, S2];
    let w = want(&both);
    let good = freeze(1);
    assert_eq!(frozen_by(std::slice::from_ref(&good), &LIN, &w, 100), Some(&good));
    let stranger = Freeze { seller: [0x77; 20], ..good.clone() };
    assert_eq!(frozen_by(std::slice::from_ref(&stranger), &LIN, &w, 5), None, "victim: a seller whose seats are never put on hold because a stranger froze one");
    assert_eq!(elsewhere(std::slice::from_ref(&stranger), &w, 5), Some(Held::Yes(&stranger)));
    let turns: Vec<(Freeze, fn(&Freeze) -> Held<'_>)> = vec![
        (Freeze { to: [0xe; 20], ..good.clone() }, |_| Held::No),
        (Freeze { seats: n(2), ..good.clone() }, |_| Held::No),
        (Freeze { signers: vec![S2, S1], ..good.clone() }, |_| Held::OtherSigners),
        (Freeze { signers: vec![S1], ..good.clone() }, |_| Held::OtherSigners),
        (Freeze { until: 4, ..good.clone() }, |f| Held::Over(f)),
        (Freeze { live: false, moved: Read::Is(false), ..good.clone() }, |f| Held::Over(f)),
        (Freeze { live: false, moved: Read::Is(true), ..good.clone() }, |f| Held::Moved(f)),
        (Freeze { deal: OTHER, ..good.clone() }, |_| Held::No),
    ];
    for (f, held) in &turns {
        let list = std::slice::from_ref(f);
        assert_eq!((frozen_by(list, &LIN, &w, 5), elsewhere(list, &w, 5)), (None, Some(held(f))), "{f:?}");
    }
    let (short, long) = (Freeze { until: 20, ..freeze(2) }, Freeze { until: 90, ..freeze(3) });
    assert_eq!(elsewhere(&[short, long.clone()], &w, 5), Some(Held::Yes(&long)), "of two of his own the longer counts");
}

#[test]
fn a_strangers_hold_counts_only_where_the_seller_has_none_and_never_for_the_price() {
    let both = [S1, S2];
    let w = want(&both);
    let own = freeze(1);
    let theirs = |until, live, moved| Freeze { id: 9, seller: [0x77; 20], until, live, moved, ..freeze(9) };
    for t in [theirs(4, true, Read::Moot), theirs(100, false, Read::Is(true)), theirs(1_000, true, Read::Moot), theirs(100, false, Read::Unread)] {
        assert_eq!(elsewhere(&[t.clone(), own.clone()], &w, 5), Some(Held::Yes(&own)), "victim: a seller whose trade reads as over, or as done, by a stranger's one seat: {t:?}");
    }
    let lapsed = Freeze { until: 4, ..own.clone() };
    assert_eq!(elsewhere(&[theirs(100, true, Read::Moot), lapsed.clone()], &w, 5), Some(Held::Over(&lapsed)));
    assert_eq!(elsewhere(&[theirs(4, true, Read::Moot)], &w, 5), Some(Held::No), "a stranger's hold past its second is as if it had never been");
    assert_eq!(elsewhere(&[theirs(100, false, Read::Unread)], &w, 5), None, "whether those seats came is not known");
    let gone = theirs(100, false, Read::Is(true));
    assert_eq!(elsewhere(std::slice::from_ref(&gone), &w, 5), Some(Held::Moved(&gone)));

    let ties = Read::Is(vec![(1, 7)]);
    let paying = |list: &[Freeze], ties: &Read<Vec<(u64, u64)>>, lock| counted(&Holds { list, ties: Some(ties), lock, sellers: &[LIN] }, &w, 5).map(|h| format!("{h:?}").split('(').next().unwrap_or_default().to_string());
    let list = [Freeze { live: false, moved: Read::Is(true), ..theirs(100, false, Read::Is(true)) }, own.clone()];
    assert_eq!(paying(&list, &ties, 7).as_deref(), Some("Yes"), "victim: a seller who stops asking for his price because the buyer froze a seat of another key and let it go to himself");
    let again = Freeze { id: 2, live: false, moved: Read::Is(true), ..own };
    assert_eq!(paying(&[freeze(1), again], &ties, 7).as_deref(), Some("Yes"), "a second hold of the seller's own pays nothing either");
    assert_eq!([paying(&list, &Read::Unread, 7), paying(&list, &ties, 8), paying(&list[..1], &ties, 7)], [None, None, None], "which hold pays is not known");
}

#[test]
fn of_several_issues_under_one_name_the_farthest_counts() {
    let p = |id, state, is_final, deadline| Proposed { id, state, is_final, deadline };
    let dead = p(1, State::Vetoed, false, 5);
    let (open, sooner) = (p(2, State::Open, false, 90), p(3, State::Need, false, 40));
    let stands = p(4, State::Sign, true, 200);
    let done = p(5, State::Executed, true, 300);
    let first = |list: &[Proposed], standing| farthest(list, standing).map(|p| p.id);
    assert_eq!(first(&[dead, open, sooner, stands, done], Some(4)), Some(5));
    assert_eq!(first(&[dead, open, sooner, stands], Some(4)), Some(4));
    assert_eq!(first(&[dead, open, sooner], None), Some(3), "victim: a subscriber told his minting failed while a second proposal for it is being voted");
    assert_eq!(first(&[dead, open], None), Some(2));
    assert_eq!((first(&[dead], None), first(&[], None)), (Some(1), None));
}

#[test]
fn a_hold_is_released_by_its_last_second_and_only_the_tied_one_pays() {
    let f = freeze(4);
    assert_eq!([f.state(100), f.state(101)], [FreezeState::Standing, FreezeState::ToRelease]);
    let ended = |moved| Freeze { live: false, moved, ..f.clone() }.state(5);
    assert_eq!([ended(Read::Is(true)), ended(Read::Is(false)), ended(Read::Unread)], [FreezeState::Moved, FreezeState::Released, FreezeState::Ended]);
    let ties = Read::Is(vec![(4, 1), (6, 2)]);
    assert_eq!((pays(&ties, 1), pays(&ties, 9), pays(&Read::Unread, 1)), (Read::Is(4), Read::Unread, Read::Unread), "victim: a seller whose seats go while the hold that pays him is left behind");
}
