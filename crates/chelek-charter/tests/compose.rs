use chelek_charter::{check, compose, Draft, Fault, Holder, Minutes, Schedule, Token};

fn draft(holders: &[(u8, u64)]) -> Draft {
    Draft {
        chain: 10,
        schedule: Schedule::over(10_800, 480, &Minutes::of(540..1_080)).expect("a schedule"),
        holders: holders.iter().map(|(a, seats)| Holder { holder: [*a; 20], seats: *seats }).collect(),
        predecessor: None,
        statement: "合川贸易\n\n创立于 2026-12-22 14:05:33 UTC+8".into(),
    }
}

#[test]
fn a_charter_written_from_values_is_one_the_law_takes_and_reads_back_the_same() {
    for predecessor in [None, Some([7; 20])] {
        let said = Draft { predecessor, ..draft(&[(1, 10), (2, 6)]) };
        let (bytes, charter) = compose(&said).expect("a charter");
        assert_eq!((&charter.said, charter.seats), (&said, 16));
        assert_eq!(check(&bytes), Ok(charter));
        assert!(!bytes.ends_with(b"\n") && bytes.starts_with(b"{\"chain\":10,\"holders\":[{"));
    }
}

#[test]
fn values_no_charter_can_hold_are_refused_by_their_own_name() {
    let own = |t: Token| -> Fault { t.into() };
    for (said, want) in [
        (draft(&[]), own(Token::Seats)),
        (draft(&[(1, 0)]), own(Token::Seats)),
        (draft(&[(1, 5), (2, 0)]), Fault::at(Token::HolderSeats, 1)),
        (draft(&[(0, 5)]), Fault::at(Token::HolderAddress, 0)),
        (draft(&[(1, 5), (2, 1), (1, 5)]), Fault::at(Token::DupHolder, 2)),
        (draft(&[(1, u64::MAX), (2, 1)]), own(Token::Seats)),
        (Draft { predecessor: Some([0; 20]), ..draft(&[(1, 5)]) }, own(Token::Predecessor)),
    ] {
        assert_eq!(compose(&said).map(|_| ()), Err(want), "{said:?}");
    }
    for past in [Draft { chain: 1 << 53, ..draft(&[(1, 5)]) }, draft(&[(1, 1 << 53)])] {
        assert_eq!(compose(&past).map(|_| ()), Err(own(Token::Canon(chelek::tokens::CanonToken::Number))), "victim: founders whose file no other program reads");
    }
}

#[test]
fn a_charter_founded_twice_differs_by_its_last_line_and_by_its_order() {
    let one = compose(&draft(&[(1, 5), (2, 5)])).expect("a charter").1.founding();
    let swapped = compose(&draft(&[(2, 5), (1, 5)])).expect("a charter").1.founding();
    let later = compose(&Draft { statement: "later".into(), ..draft(&[(1, 5), (2, 5)]) }).expect("a charter").1.founding();
    assert!(one != swapped && one != later);
}
