use chelek::hexfmt::{decode, scalar32};
use chelek_literals::json::{read, In};
use chelek_literals::law::STRUCTURAL;
use chelek_literals::u256::U256;
use chelek_proposal::act::selector;
use chelek_proposal::{check, Call, Minted};
use chelek_rules::book::{Freeze, Lock};
use chelek_rules::copies::{Gap, Register, Verdict};
use chelek_rules::gate::{gate, unfit, Backed, Finality, Leg, Minting, Order, Refusal, Signing, Subscribed, Trade, Unexecuted, Unfit};
use chelek_rules::issue::Proposed;
use chelek_rules::motion::State;
use chelek_rules::note::Note;
use chelek_rules::read::{At, Place, Read};
use chelek_rules::receipt::DealName;
use chelek_rules::ruler::HOUR;

const ETH: u64 = 1;
const OP: u64 = 10;
const NOW: u128 = 1_000_000;
const UNTIL: u128 = NOW + 72 * HOUR;

fn at(n: u8) -> At {
    [n; 20]
}

fn n(v: u64) -> U256 {
    U256::from_u64(v)
}

const BUYER: u8 = 0xd;
const S1: u8 = 0x51;
const S2: u8 = 0x52;
const WALLET: u8 = 0xc1;

fn company(chain: u64) -> At {
    at(chain as u8 + 0xa0)
}

fn book(chain: u64) -> At {
    at(chain as u8 + 0xb0)
}

fn signers() -> Vec<At> {
    vec![at(S1), at(S2)]
}

fn deal() -> [u8; 32] {
    DealName::of(ETH, &book(ETH), 4).0
}

fn register(chains: &[u64], verdict: Verdict) -> Register {
    let copies: Vec<Place> = chains.iter().map(|c| Place { chain: *c, at: company(*c) }).collect();
    Register { verdict, writable: copies.clone(), copies, causes: vec![], gaps: vec![], heir: Read::Moot }
}

fn leg(chain: u64) -> Leg {
    Leg {
        company: company(chain),
        book: book(chain),
        now: Read::Is(NOW),
        to: at(BUYER),
        mine: Read::Is(true),
        sellers: vec![at(1)],
        ties: Read::Is(vec![(6, 4)]),
        freezes: Read::Moot,
        mintings: Read::Moot,
        standing: Read::Is(None),
        successor: Read::Is(None),
        unexecuted: Read::Is(vec![]),
        seats: Read::Is(20),
        window: Read::Is(10_800),
        backed: Read::Is(Backed { id: 6, lock: Some(4), said: Finality::Whole }),
    }
}

fn freeze(chain: u64) -> Freeze {
    Freeze { id: 6, seller: at(1), to: at(BUYER), seats: n(3), deal: deal(), signers: signers(), until: if chain == ETH { UNTIL } else { UNTIL - 6 * HOUR }, live: true, moved: Read::Moot }
}

fn whole(trade: Trade, chains: &[u64]) -> Signing {
    let sale = trade == Trade::Sale;
    let lock = Lock { id: 4, token: at(0x70), amount: n(300), payee: at(if sale { 0x99 } else { WALLET }), deal: deal(), signers: if sale { vec![] } else { signers() }, until: UNTIL, live: true, paid: false, seats: n(3), buyer: at(BUYER), bid: u64::from(sale) * 2, posted: 0 };
    let legs = chains
        .iter()
        .map(|c| {
            let mut l = leg(*c);
            if sale {
                l.freezes = Read::Is(vec![freeze(*c)]);
            } else {
                l.mintings = Read::Is(vec![minting(*c)]);
                l.backed = Read::Is(Backed { id: 7, lock: Some(4), said: Finality::Whole });
                l.standing = Read::Is(Some(7));
            }
            (*c, l)
        })
        .collect();
    Signing {
        trade,
        paying: ETH,
        lock: Read::Is(lock),
        order: Read::Is(Order { token: at(0x70), price: n(100), seats: n(3), buyer: at(BUYER), signers: signers() }),
        wallet: at(WALLET),
        payee_takes: Read::Is(true),
        register: register(chains, if chains.len() == 1 { Verdict::Single } else { Verdict::Aligned }),
        legs,
    }
}

fn noted(chain: u64) -> Note {
    Note { deal: deal(), signers: signers(), until: n((UNTIL - if chain == ETH { 6 * HOUR } else { 12 * HOUR }) as u64) }
}

fn minting(chain: u64) -> Minting {
    Minting { said: Proposed { id: 7, state: State::Sign, is_final: true, deadline: NOW }, expiry: NOW + 48 * HOUR, calls: vec![Call { to: book(chain), value: U256::ZERO, data: noted(chain).bytes() }], issue: vec![Minted { holder: at(BUYER), payer: book(chain), seats: n(3), amount: U256::ZERO }], share: U256::ZERO }
}

fn on(s: &mut Signing, chain: u64) -> &mut Leg {
    s.legs.get_mut(&chain).expect("a leg")
}

fn lock(s: &mut Signing) -> &mut Lock {
    let Read::Is(k) = &mut s.lock else { panic!("read") };
    k
}

fn first(s: &mut Signing, chain: u64) -> &mut Freeze {
    let Read::Is(f) = &mut on(s, chain).freezes else { panic!("read") };
    &mut f[0]
}

fn act(s: &mut Signing, chain: u64) -> &mut Minting {
    let Read::Is(m) = &mut on(s, chain).mintings else { panic!("read") };
    &mut m[0]
}

fn finality(s: &mut Signing, chain: u64, said: Finality) {
    let Read::Is(b) = &mut on(s, chain).backed else { panic!("read") };
    b.said = said;
}

fn with(mut s: Signing, f: &dyn Fn(&mut Signing)) -> Signing {
    f(&mut s);
    s
}

fn refused(s: &Signing) -> Vec<Refusal> {
    let g = gate(s);
    assert_eq!(g.may_sign(), g.refusals.is_empty());
    g.refusals
}

type Row<'a> = (u8, &'a dyn Fn(&mut Signing), Vec<Refusal>);

#[test]
fn a_whole_trade_may_be_signed_until_an_hour_before_its_first_end() {
    for trade in [Trade::Sale, Trade::Subscription] {
        for chains in [&[ETH][..], &[ETH, OP]] {
            let g = gate(&whole(trade, chains));
            assert_eq!(g.refusals, [], "{trade:?} on {chains:?}");
            let first = match (trade, chains.len()) {
                (Trade::Sale, 1) => UNTIL,
                (Trade::Sale, _) => UNTIL - 6 * HOUR,
                _ => NOW + 48 * HOUR,
            };
            assert_eq!(g.sign_before, Some(first - HOUR));
        }
    }
}

#[test]
fn each_row_of_a_sales_gate_refuses_on_its_own_and_names_the_chain() {
    let rows: Vec<Row<'_>> = vec![
        (1, &|s| lock(s).live = false, vec![Refusal::NotLocked]),
        (1, &|s| lock(s).amount = n(299), vec![Refusal::NotLocked]),
        (1, &|s| lock(s).token = at(0x71), vec![Refusal::NotLocked]),
        (1, &|s| lock(s).buyer = at(0xe), vec![Refusal::NotLocked]),
        (1, &|s| {
            lock(s).id = 5;
            on(s, ETH).ties = Read::Is(vec![(6, 5)]);
            on(s, ETH).backed = Read::Is(Backed { id: 6, lock: Some(5), said: Finality::Whole });
        }, vec![Refusal::NotLocked]),
        (2, &|s| on(s, OP).freezes = Read::Is(vec![]), vec![Refusal::NotFrozen(OP)]),
        (2, &|s| first(s, OP).seats = n(2), vec![Refusal::NotFrozen(OP)]),
        (2, &|s| on(s, OP).mine = Read::Is(false), vec![Refusal::NotFrozen(OP)]),
        (2, &|s| first(s, OP).until = NOW - 1, vec![Refusal::FreezeOver(OP)]),
        (4, &|s| first(s, OP).until = NOW + HOUR, vec![Refusal::TimeShort(OP)]),
        (5, &|s| first(s, OP).signers = vec![at(S1)], vec![Refusal::SignersDiffer(OP)]),
        (5, &|s| first(s, OP).signers.reverse(), vec![Refusal::SignersDiffer(OP)]),
        (6, &|s| s.register.verdict = Verdict::Apart, vec![Refusal::CopiesApart]),
        (7, &|s| on(s, OP).successor = Read::Is(Some(at(3))), vec![Refusal::Closed(OP)]),
        (13, &|s| finality(s, ETH, Finality::Waiting), vec![Refusal::Waiting(ETH)]),
        (13, &|s| finality(s, OP, Finality::OneNode), vec![Refusal::OneNode(OP)]),
        (13, &|s| finality(s, OP, Finality::NodesDiffer), vec![Refusal::NodesDiffer(OP)]),
    ];
    for (i, (row, f, want)) in rows.into_iter().enumerate() {
        let got = refused(&with(whole(Trade::Sale, &[ETH, OP]), f));
        assert_eq!(got, want, "victim: a buyer whose signature gives his money for seats he does not get: case {i}");
        assert!(got.iter().all(|r| r.row() == row));
    }
    let hour = with(whole(Trade::Sale, &[ETH, OP]), &|s| first(s, OP).until = NOW + HOUR + 1);
    assert_eq!(refused(&hour), [], "one second more than an hour is enough and an hour is not");
    let theirs = |edit: fn(&mut Freeze)| with(whole(Trade::Sale, &[ETH, OP]), &|s| {
        let f = first(s, OP);
        f.seller = at(0x77);
        edit(f);
    });
    assert_eq!(refused(&theirs(|_| {})), [], "whoever froze them, the seats are the buyer's");
    assert_eq!(refused(&theirs(|f| f.until = NOW - 1)), [Refusal::NotFrozen(OP)], "victim: a buyer told the seller's hold is over who has made none");
    let g = gate(&whole(Trade::Sale, &[ETH, OP]));
    assert_eq!(g.on, [(ETH, 6), (OP, 6)].into(), "the hold each chain was judged by is named");
    let of_another = with(whole(Trade::Sale, &[ETH, OP]), &|s| on(s, OP).backed = Read::Is(Backed { id: 5, lock: None, said: Finality::Whole }));
    assert_eq!(refused(&of_another), [Refusal::Waiting(OP)], "victim: a buyer whose signature stands on a hold no one saw become final, because a stranger's had");
    let of_another_lock = with(whole(Trade::Sale, &[ETH, OP]), &|s| on(s, ETH).backed = Read::Is(Backed { id: 6, lock: None, said: Finality::Whole }));
    assert_eq!(refused(&of_another_lock), [Refusal::Waiting(ETH)], "the price is part of what must be final");
    let frozen = with(whole(Trade::Sale, &[ETH, OP]), &|s| s.payee_takes = Read::Is(false));
    assert_eq!(refused(&frozen), [Refusal::SellerRefuses], "victim: a buyer who signs a trade the paying chain can never carry out");
    let gone = with(whole(Trade::Sale, &[ETH, OP]), &|s| match &mut s.order {
        Read::Is(o) => o.signers.clear(),
        _ => panic!("read"),
    });
    assert_eq!(refused(&gone), [Refusal::Unread(ETH)], "victim: a buyer whose order was taken out of the book, matched against the empty list it then answers");
    let short = with(whole(Trade::Sale, &[ETH, OP]), &|s| lock(s).until = NOW + HOUR);
    assert_eq!(refused(&short), [Refusal::TimeShort(ETH)], "the hold that outlasts the money does not lengthen it");
}

#[test]
fn each_row_of_a_subscriptions_gate_refuses_on_its_own() {
    let mis = |c| vec![Refusal::Misshapen(c)];
    let rows: Vec<Row<'_>> = vec![
        (1, &|s| lock(s).payee = at(0x99), vec![Refusal::NotLocked]),
        (3, &|s| act(s, OP).said.is_final = false, vec![Refusal::NotReady(OP)]),
        (3, &|s| on(s, OP).standing = Read::Is(Some(6)), vec![Refusal::NotReady(OP)]),
        (3, &|s| on(s, OP).mintings = Read::Is(vec![]), vec![Refusal::NotReady(OP)]),
        (5, &|s| lock(s).signers = vec![at(S1)], vec![Refusal::SignersDiffer(ETH)]),
        (8, &|s| act(s, OP).share = n(1), mis(OP)),
        (8, &|s| on(s, OP).mine = Read::Is(false), mis(OP)),
        (9, &|s| on(s, OP).seats = Read::Is(21), vec![Refusal::SeatsDiffer]),
        (11, &|s| (on(s, ETH).seats, on(s, OP).seats) = (Read::Is(u128::from(u64::MAX) - 2), Read::Is(u128::from(u64::MAX) - 2)), vec![Refusal::SeatsOver(ETH), Refusal::SeatsOver(OP)]),
        (12, &|s| s.payee_takes = Read::Is(false), vec![Refusal::WalletRefuses]),
    ];
    for (i, (row, f, want)) in rows.into_iter().enumerate() {
        let got = refused(&with(whole(Trade::Subscription, &[ETH, OP]), f));
        assert_eq!(got, want, "case {i}");
        assert!(got.iter().all(|r| r.row() == row));
    }
    let over = with(whole(Trade::Subscription, &[ETH, OP]), &|s| act(s, OP).expiry = NOW - 1);
    assert_eq!(refused(&over), [Refusal::Expired(OP), Refusal::TimeShort(OP)]);
    let term = with(whole(Trade::Subscription, &[ETH, OP]), &|s| act(s, ETH).expiry = UNTIL - 6 * HOUR + 1);
    assert_eq!(refused(&term), [Refusal::Misshapen(ETH), Refusal::TermShort]);
    let names = with(whole(Trade::Subscription, &[ETH, OP]), &|s| {
        let other = Note { signers: vec![at(S2), at(S1)], ..noted(OP) };
        act(s, OP).calls[0].data = other.bytes();
    });
    assert_eq!(refused(&names), [Refusal::SignersDiffer(OP), Refusal::Misshapen(OP)], "the order of the names is part of the list");
}

#[test]
fn a_chain_or_a_reading_that_is_missing_is_never_passed_over() {
    let two = whole(Trade::Sale, &[ETH, OP]);
    let gone = with(two.clone(), &|s| drop(s.legs.remove(&OP)));
    assert_eq!(refused(&gone), [Refusal::Unread(OP)], "victim: a buyer who signs with one chain's seats never put on hold");
    let other = with(two.clone(), &|s| on(s, OP).company = at(0x44));
    assert_eq!(refused(&other), [Refusal::Unread(OP)], "another company's reading is no reading of this one");
    let blanks: Vec<&dyn Fn(&mut Signing)> = vec![
        &|s| on(s, OP).now = Read::Unread,
        &|s| on(s, OP).mine = Read::Unread,
        &|s| on(s, OP).freezes = Read::Unread,
        &|s| on(s, OP).successor = Read::Unread,
        &|s| on(s, OP).unexecuted = Read::Unread,
        &|s| on(s, OP).backed = Read::Unread,
        &|s| on(s, OP).window = Read::Unread,
    ];
    for (i, f) in blanks.into_iter().enumerate() {
        assert_eq!(refused(&with(two.clone(), f)), [Refusal::Unread(OP)], "{i}");
    }
    let dark = with(two.clone(), &|s| (s.register.verdict, s.register.gaps) = (Verdict::Unread, vec![Gap::NotRead(8453)]));
    assert_eq!(refused(&dark), [Refusal::Unread(8453)]);
    assert_eq!(refused(&with(two.clone(), &|s| s.register.verdict = Verdict::Unread)), [Refusal::Unread(ETH)]);
    assert_eq!(refused(&with(two.clone(), &|s| s.lock = Read::Unread)), [Refusal::Unread(ETH)]);
    let sub = whole(Trade::Subscription, &[ETH, OP]);
    for f in [&(|s: &mut Signing| on(s, OP).mintings = Read::Unread) as &dyn Fn(&mut Signing), &|s| on(s, OP).standing = Read::Unread, &|s| on(s, OP).seats = Read::Unread] {
        assert_eq!(refused(&with(sub.clone(), f)), [Refusal::Unread(OP)]);
    }
    assert_eq!(refused(&with(sub, &|s| s.payee_takes = Read::Unread)), [Refusal::Unread(ETH)]);
    let residual = with(whole(Trade::Sale, &[ETH]), &|s| s.register.verdict = Verdict::Residual);
    assert_eq!(refused(&residual), [Refusal::CopiesApart], "one copy that still records others is not a company on one chain");
    let closed = with(two, &|s| {
        s.register = Register { copies: vec![], ..register(&[], Verdict::Closed) };
        on(s, ETH).successor = Read::Is(Some(at(9)));
    });
    assert_eq!(refused(&closed), [Refusal::Closed(ETH)]);
}

#[test]
fn a_proposal_that_would_close_the_company_stops_the_signature_whatever_follows_its_first_bytes() {
    let successor = STRUCTURAL.iter().find(|s| s.starts_with("setSuccessor")).expect("in the law");
    let data = [&selector(successor)[..], &[0; 12], &at(0x5c), &[1, 2, 3]].concat();
    let with_act = |to: At, expiry| {
        with(whole(Trade::Sale, &[ETH, OP]), &|s| {
            on(s, OP).unexecuted = Read::Is(vec![Unexecuted { id: 9, expiry, calls: vec![Call { to: at(1), value: U256::ZERO, data: vec![] }, Call { to, value: U256::ZERO, data: data.clone() }] }]);
        })
    };
    assert_eq!(refused(&with_act(company(OP), NOW)), [Refusal::Closing(OP)], "victim: a buyer into a company that closes the hour after he signs");
    assert_eq!(refused(&with_act(company(OP), NOW - 1)), []);
    assert_eq!(refused(&with_act(at(0x44), NOW)), []);
}

#[test]
fn a_short_window_is_said_and_stops_nothing() {
    let g = gate(&with(whole(Trade::Sale, &[ETH, OP]), &|s| on(s, OP).window = Read::Is(3_599)));
    assert_eq!((g.may_sign(), g.short_window), (true, vec![OP]));
    let g = gate(&with(whole(Trade::Sale, &[ETH, OP]), &|s| on(s, OP).window = Read::Is(3_600)));
    assert_eq!(g.short_window, []);
}

fn said(m: &Minting, chain: u64) -> Vec<Unfit> {
    let names = signers();
    unfit(m, &book(chain), &Subscribed { deal: deal(), to: at(BUYER), seats: n(3), signers: &names, until: UNTIL, paying: chain == ETH }, 20)
}

#[test]
fn a_minting_has_one_shape_and_each_turn_from_it_is_named() {
    type Turn<'a> = (&'a dyn Fn(&mut Minting), &'a [Unfit]);
    fn data(f: fn(&mut Note)) -> Vec<u8> {
        let mut note = noted(OP);
        f(&mut note);
        note.bytes()
    }
    let turns: Vec<Turn<'_>> = vec![
        (&|_| {}, &[]),
        (&|m| m.issue[0].holder = at(0xe), &[Unfit::Issue]),
        (&|m| m.issue[0].payer = at(0xe), &[Unfit::Issue]),
        (&|m| m.issue[0].seats = n(4), &[Unfit::Issue]),
        (&|m| m.issue[0].amount = n(1), &[Unfit::Issue]),
        (&|m| m.issue.push(m.issue[0]), &[Unfit::Issue]),
        (&|m| m.share = n(1), &[Unfit::Share]),
        (&|m| m.calls.push(m.calls[0].clone()), &[Unfit::Call, Unfit::Until]),
        (&|m| m.calls[0].value = n(1), &[Unfit::Call, Unfit::Until]),
        (&|m| m.calls[0].to = at(3), &[Unfit::Call, Unfit::Until]),
        (&|m| m.calls[0].data.push(0), &[Unfit::Call, Unfit::Until]),
        (&|m| m.calls[0].data = data(|n| n.deal[0] ^= 1), &[Unfit::Call]),
        (&|m| m.calls[0].data = data(|n| n.signers.reverse()), &[Unfit::Call]),
        (&|m| m.calls[0].data = data(|n| n.until = U256::ONE), &[Unfit::Until]),
    ];
    for (i, (f, want)) in turns.into_iter().enumerate() {
        let mut m = minting(OP);
        f(&mut m);
        assert_eq!(said(&m, OP), want, "victim: a buyer whose price goes to the company for a minting that can never be fired: {i}");
    }
    assert_eq!(said(&Minting { expiry: UNTIL - 6 * HOUR + 1, ..minting(ETH) }, ETH), [Unfit::Until, Unfit::Subscription]);
    let names = signers();
    let of = Subscribed { deal: deal(), to: at(BUYER), seats: n(3), signers: &names, until: UNTIL, paying: false };
    let whole = u128::from(u64::MAX);
    assert_eq!((unfit(&minting(OP), &book(OP), &of, whole - 3), unfit(&minting(OP), &book(OP), &of, whole - 2)), (vec![], vec![Unfit::Seats]));
}

#[test]
fn the_minting_of_the_standards_own_run_reads_whole_and_does_not_pass_this_ruler() {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tools/samples");
    let p = check(&std::fs::read(root.join("files/subscription-issue.json")).expect("the sample")).expect("a proposal");
    let world = read(&std::fs::read(root.join("chain.json")).expect("the sample")).expect("JSON");
    let who = |k: &str| -> At { world.get("world").and_then(|w| w.get(k)).and_then(In::as_str).and_then(decode).and_then(|b| b.try_into().ok()).expect("an address") };
    let act = p.said.act();
    let note = Note::as_written(&act.calls[0], &who("book")).expect("the one way");
    assert_eq!(note.signers, [who("S1"), who("S2")]);
    let sig = read(&std::fs::read(root.join("files/receipt-signer1.json")).expect("the sample")).expect("JSON");
    assert_eq!(sig.get("deal").and_then(In::as_str).and_then(scalar32), Some(note.deal));
    let e = act.issue[0];
    let m = Minting { said: Proposed { id: 0, state: State::Sign, is_final: true, deadline: 0 }, expiry: note.last(), calls: act.calls.clone(), issue: act.issue.clone(), share: act.share };
    let of = |until| Subscribed { deal: note.deal, to: e.holder, seats: e.seats, signers: &note.signers, until, paying: true };
    assert_eq!(unfit(&m, &who("book"), &of(note.last() + 6 * HOUR), 20), []);
    assert_eq!(unfit(&m, &who("book"), &of(note.last()), 20), [Unfit::Until, Unfit::Subscription]);
}
