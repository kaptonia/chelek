use chelek_literals::standard::{CURRENT, SUCCESSION};
use chelek_literals::u256::U256;
use chelek_proposal::{Act, Call, Minted, Propose};
use chelek_rules::action::{Action, BookAct, CopiesAct, Keep, OwnAct, SuccessionAct, Terms, TokenAct, UpperAct, WalletAct};
use chelek_rules::note::Note;
use chelek_standard::act::{decode, encode, Homes, Known};
use chelek_standard::ask::Addr;
use chelek_standard::sol;

const CO: Addr = [0xc0; 20];
const UP: Addr = [0xc5; 20];
const COIN: Addr = [0x70; 20];
const A: Addr = [0x0a; 20];
const B: Addr = [0x0b; 20];

fn n(x: u64) -> U256 {
    U256::from_u64(x)
}

fn known() -> Known {
    Known { own: Some(Homes::of(&CO, CURRENT)), others: vec![Homes::of(&UP, CURRENT)], tokens: vec![COIN], ..Known::default() }
}

fn upper() -> Vec<UpperAct> {
    let act = Act { calls: vec![Call { to: A, value: n(3), data: vec![1, 2, 3] }, Call { to: B, value: U256::ZERO, data: vec![] }], token: COIN, share: n(4), issue: vec![Minted { holder: A, payer: B, seats: n(5), amount: n(6) }] };
    vec![
        UpperAct::Propose(Box::new(Propose { window: 86_400, act, file_hash: [8; 32] })),
        UpperAct::Affirm { id: n(1) },
        UpperAct::TransferSeats { to: A, seats: n(2) },
        UpperAct::ApproveSeats { operator: A, seats: n(3) },
        UpperAct::BindWallet { funding: A, payout: B },
        UpperAct::TransferSeatsFrom { from: A, to: B, seats: n(4) },
        UpperAct::Object { id: n(5) },
        UpperAct::ObjectUpstream { upper: A, id: n(6), path: vec![A, B] },
        UpperAct::ConsentIssue { id: n(7) },
        UpperAct::Dismiss { manager: A },
        UpperAct::Execute { id: n(8) },
        UpperAct::Finalize { id: n(9) },
        UpperAct::Book { token: COIN },
        UpperAct::Withdraw { token: COIN },
        UpperAct::WithdrawFor { holder: A, token: COIN },
        UpperAct::WithdrawUpTo { holder: A, token: COIN, checkpoints: n(10) },
        UpperAct::Rescue { token: COIN },
        UpperAct::AcceptFunding { holder: A },
        UpperAct::HoldSeats { from: A, seats: n(11) },
        UpperAct::ReleaseSeats { from: A, to: B, seats: n(12) },
    ]
}

fn of_book() -> Vec<BookAct> {
    let bid = |subscribes, terms| BookAct::Bid { subscribes, token: COIN, price: n(1), seats: n(2), payer: A, until: n(3), terms };
    vec![
        bid(false, Terms::Posted(n(4))),
        bid(true, Terms::Posted(n(4))),
        bid(false, Terms::Signers(vec![A, B])),
        bid(true, Terms::Signers(vec![])),
        BookAct::Freeze { deal: [1; 32], to: A, seats: n(1), signers: vec![A], until: n(2) },
        BookAct::Release { freeze: n(1), sigs: vec![vec![7; 65], vec![8; 65]] },
        BookAct::Thaw { freeze: n(1) },
        BookAct::Collect { lock: n(1), sigs: vec![vec![9; 65]] },
        BookAct::Unlock { lock: n(1) },
        BookAct::Withdraw { bid: n(1) },
        BookAct::Mint { proposal: n(1), sigs: vec![] },
        BookAct::Sell { token: COIN, seats: n(5), at_least: n(6), buyers: vec![A, B], bids: vec![n(1), n(2)], to: B },
        BookAct::SellAcross { bid: n(1), seats: n(2), to: A, until: n(3) },
        BookAct::Open,
    ]
}

fn all() -> Vec<Action> {
    let own = [
        OwnAct::SetSchedule { window: n(3_600), offset: n(60), mask: Box::new([[7; 32]; 40]) },
        OwnAct::SetSuccessor { to: A },
        OwnAct::Appoint { who: A, tags: vec!["采购".into(), String::new()] },
        OwnAct::SetRetention(Keep::of(COIN, 10_000, n(9), 60).expect("a rule")),
    ];
    let mut out: Vec<Action> = own.into_iter().map(Action::Own).collect();
    out.extend(upper().into_iter().map(|u| Action::Own(OwnAct::Locked(Box::new(u)))));
    out.extend(upper().into_iter().map(|act| Action::Upper { company: UP, act }));
    out.extend(of_book().into_iter().map(|act| Action::UpperBook { company: UP, act }));
    out.extend([
        Action::Wallet(WalletAct::Pay { token: COIN, to: A, amount: n(1) }),
        Action::Wallet(WalletAct::Allow { token: COIN, spender: A, amount: n(1) }),
        Action::Wallet(WalletAct::Fund { company: UP }),
        Action::Wallet(WalletAct::Sweep { token: COIN }),
        Action::Note(Note { deal: [3; 32], signers: vec![A], until: n(5) }),
        Action::Copies(CopiesAct::Record { chain: U256([5, 1, 0, 0]), copy: A }),
        Action::Copies(CopiesAct::Strike { chain: n(10) }),
        Action::Succession(SuccessionAct::Declare { to: A }),
        Action::Succession(SuccessionAct::Accede { from: A }),
        Action::UpperSweep { company: UP, token: COIN },
        Action::Token { token: COIN, act: TokenAct::Transfer { to: A, amount: n(1) } },
        Action::Token { token: COIN, act: TokenAct::Approve { spender: A, amount: n(1) } },
        Action::Deploy { salt: [6; 32], initcode: vec![0x60, 0x00] },
    ]);
    out
}

#[test]
fn every_act_reads_back_whole_and_one_byte_more_or_less_is_no_act() {
    let k = known();
    for a in all() {
        let c = encode(&a, &k).expect("a call");
        assert_eq!(decode(&c, &k), a);
        if matches!(a, Action::Deploy { .. }) {
            continue;
        }
        let long = Call { data: [&c.data[..], &[0]].concat(), ..c.clone() };
        assert_eq!(decode(&long, &k), Action::Unrecognised, "victim: a holder shown an act that is not all the call carries: {a:?}");
        assert_eq!(decode(&Call { data: c.data[..c.data.len() - 1].to_vec(), ..c.clone() }, &k), Action::Unrecognised);
        assert_eq!(decode(&Call { value: U256::ONE, ..c.clone() }, &k), Action::Unrecognised);
        assert_eq!(decode(&Call { to: [0xee; 20], ..c }, &k), Action::Unrecognised);
    }
}

#[test]
fn one_selector_means_what_the_contract_it_is_sent_to_means_by_it() {
    let (k, own, up) = (known(), Homes::of(&CO, CURRENT), Homes::of(&UP, CURRENT));
    let pay = encode(&Action::Wallet(WalletAct::Pay { token: COIN, to: A, amount: n(1) }), &k).expect("a call");
    for to in [own.organs.ledger, up.organs.ledger, up.organs.wallet, CO, own.organs.book] {
        assert_eq!(decode(&Call { to, ..pay.clone() }, &k), Action::Unrecognised, "victim: one shown a payment out of the company's wallet that is none");
    }
    let sweep = encode(&Action::Wallet(WalletAct::Sweep { token: COIN }), &k).expect("a call");
    assert_eq!(decode(&Call { to: up.organs.wallet, ..sweep }, &k), Action::UpperSweep { company: UP, token: COIN });
    let affirm = encode(&Action::Upper { company: UP, act: UpperAct::Affirm { id: n(1) } }, &k).expect("a call");
    assert_eq!(decode(&Call { to: CO, ..affirm }, &k), Action::Own(OwnAct::Locked(Box::new(UpperAct::Affirm { id: n(1) }))));
    let open = Action::UpperBook { company: UP, act: BookAct::Open };
    assert_eq!(encode(&open, &k).expect("a call").to, CURRENT.book.at);
    assert_eq!(encode(&Action::Succession(SuccessionAct::Declare { to: A }), &k).expect("a call").to, SUCCESSION.at);
    let note = encode(&Action::Note(Note { deal: [3; 32], signers: vec![], until: n(5) }), &k).expect("a call");
    assert_eq!(note.to, own.organs.book);
    assert_eq!(decode(&Call { to: up.organs.book, ..note }, &k), Action::Unrecognised, "a note is read by the company's own book");
}

#[test]
fn a_retention_the_company_refuses_is_read_as_no_act() {
    let k = known();
    let good = encode(&Action::Own(OwnAct::SetRetention(Keep::of(COIN, 10_000, n(9), 60).expect("a rule"))), &k).expect("a call");
    let mut over = good.clone();
    over.data[4 + 32 + 30..4 + 64].copy_from_slice(&10_001u16.to_be_bytes());
    let mut idle = good.clone();
    idle.data[4 + 96..4 + 128].fill(0);
    let mut wide = good;
    wide.data[4 + 32 + 28] = 1;
    for c in [over, idle, wide] {
        assert_eq!(decode(&c, &k), Action::Unrecognised);
    }
}

#[test]
fn every_write_of_the_six_has_its_act_but_those_no_one_ever_sends() {
    let k = known();
    let (own, up) = (Homes::of(&CO, CURRENT), Homes::of(&UP, CURRENT));
    let made: Vec<(Addr, [u8; 4])> = all().iter().map(|a| encode(a, &k).expect("a call")).map(|c| (c.to, c.data[..4].try_into().expect("a selector"))).collect();
    let homes = |house: &str| match house {
        "company" => vec![CO, UP],
        "wallet" => vec![own.organs.wallet, up.organs.wallet],
        "ledger" => vec![own.organs.ledger, up.organs.ledger],
        "book" => vec![own.organs.book, up.organs.book, CURRENT.book.at],
        "copies" => vec![CURRENT.copies.at],
        _ => vec![SUCCESSION.at],
    };
    let never: Vec<(&str, &str)> = sol::FUNS.iter().filter(|(h, f, writes)| *writes && !homes(h).iter().any(|at| made.contains(&(*at, f.selector())))).map(|(h, f, _)| (*h, f.name)).collect();
    assert_eq!(never, [("company", "found"), ("wallet", "init"), ("wallet", "pull"), ("ledger", "init"), ("ledger", "pay"), ("book", "init")], "the first is sent by the founding alone, the others by the company's own code");
}
