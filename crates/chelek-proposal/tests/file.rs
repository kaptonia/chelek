use chelek::seam::sha256;
use chelek_literals::law::STRUCTURAL;
use chelek_literals::names::Refused;
use chelek_literals::u256::U256;
use chelek_proposal::act::selector;
use chelek_proposal::{against, check, compose, Act, Call, Draft, Fault, Minted, Recorded, Stands, Token};

fn spend(note: &str) -> Draft {
    Draft { chain: 10, calls: vec![Call { to: [0x11; 20], value: U256::ZERO, data: vec![1, 2, 3, 4] }], note: note.into(), ..Draft::default() }
}

#[test]
fn a_file_stands_to_the_chains_record_in_one_of_five_ways() {
    let (bytes, p) = compose(&spend("付给供货方")).expect("a file");
    let on = Recorded { file_hash: p.hash, digest: p.digest() };
    assert_eq!(against(None, &on), Stands::NoFile);
    assert_eq!(against(Some(b"{}"), &on), Stands::AnotherFile, "another file is not kept");
    let broken = b"{}";
    assert_eq!(against(Some(broken), &Recorded { file_hash: sha256(broken), ..on }), Stands::Invalid(Token::Missing.into()));
    let (_, other) = compose(&Draft { calls: vec![Call { to: [0x22; 20], value: U256::ZERO, data: vec![1, 2, 3, 4] }], ..spend("付给供货方") }).expect("a file");
    assert_eq!(against(Some(&bytes), &Recorded { digest: other.digest(), ..on }), Stands::AnotherAct, "victim: a holder who reads the words of a lawful file and votes on another act");
    let elsewhere = compose(&Draft { chain: 1, ..spend("付给供货方") }).expect("a file").1;
    assert_eq!(against(Some(&bytes), &Recorded { digest: elsewhere.digest(), ..on }), Stands::AnotherAct, "a file for another chain");
    assert_eq!(against(Some(&bytes), &on), Stands::Matches(Box::new(p)));
    assert!(on.names_a_file() && !Recorded { file_hash: [0; 32], ..on }.names_a_file());
}

#[test]
fn what_a_draft_says_beside_the_act_moves_the_file_and_not_the_act() {
    let one = compose(&spend("a")).expect("a file").1;
    let mut d = spend("b");
    d.department("采购").expect("a name");
    d.department(" 采购 ").expect("the same department");
    d.attach("验收单.pdf", b"scan").expect("a name");
    d.attach("again.pdf", b"scan").expect("the same bytes once");
    let two = compose(&d).expect("a file").1;
    assert_eq!((two.said.tags.len(), two.said.documents.len()), (1, 1), "victim: a proposer whose file is refused because one attachment was picked twice");
    assert_eq!((two.said.tags[0].as_str(), two.said.documents[0].name.as_str()), ("%E9%87%87%E8%B4%AD", "%E9%AA%8C%E6%94%B6%E5%8D%95.pdf"));
    assert_ne!(one.hash, two.hash);
    assert_eq!(one.digest(), two.digest());
    d.within(7_200, 3_600);
    let longer = compose(&d).expect("a file").1;
    assert_ne!(longer.digest(), two.digest());
    assert_eq!(longer.said.act().key(10), two.said.act().key(10), "a longer window is the same matter");
    d.within(3_600, 3_600);
    assert_eq!(compose(&d).expect("a file").1.digest(), two.digest(), "the shortest window is not written: one act, one digest");
    assert_eq!(d.department(chelek_literals::literals::VENUE_TAGS[0]), Err(Refused::Reserved));
    assert_eq!(d.attach("a\u{202e}b", b"x"), Err(Refused::Unseen));
}

#[test]
fn a_draft_the_law_refuses_names_its_place() {
    let empty = Draft { chain: 1, ..Draft::default() };
    assert_eq!(compose(&empty).map(|_| ()), Err(Token::Empty.into()));
    let issue = |seats| Draft { token: Some([1; 20]), share: Some(U256::ZERO), issue: Some(vec![chelek_proposal::Issue { holder: [2; 20], payer: [2; 20], seats, amount: U256::ZERO }]), ..empty.clone() };
    assert!(compose(&issue(1)).is_ok());
    assert_eq!(compose(&issue(0)).map(|_| ()), Err(Fault::at(Token::IssueSeats, 0)));
    assert_eq!(compose(&Draft { token: None, share: None, ..issue(1) }).map(|_| ()), Err(Token::IssueToken.into()), "an issue that pulls nothing still names a token");
    assert_eq!(compose(&issue(1 << 53)).map(|_| ()).map_err(|f| f.token.name()), Err("E_NUMBER"));
    assert_eq!(compose(&Draft { chain: 1 << 53, ..spend("") }).map(|_| ()).map_err(|f| f.token.name()), Err("E_NUMBER"));
}

#[test]
fn the_structural_voice_reads_the_first_four_bytes_of_any_call_and_nothing_else() {
    let act = |data: Vec<Vec<u8>>| Act { calls: data.into_iter().map(|data| Call { to: [9; 20], value: U256::ZERO, data }).collect(), token: [0; 20], share: U256::ZERO, issue: Vec::new() };
    for s in STRUCTURAL {
        let four = selector(s);
        assert!(act(vec![four.to_vec()]).structural(), "{s}");
        assert!(act(vec![vec![0; 68], [&four[..], &[0; 3]].concat()]).structural(), "victim: a holder whose silence passes a second matter hidden behind a payment: {s}");
        assert!(!act(vec![four[..3].to_vec()]).structural());
        assert!(!act(vec![[&[0][..], &four].concat()]).structural());
    }
    assert!(!act(vec![selector("pay(address,address,uint256)").to_vec()]).structural());
}

#[test]
fn seats_past_the_files_bound_still_give_the_contracts_digest() {
    let wide = |seats| Act { calls: Vec::new(), token: [1; 20], share: U256::ZERO, issue: vec![Minted { holder: [2; 20], payer: [2; 20], seats, amount: U256::ZERO }] };
    let folded = U256([1, 1, 0, 0]);
    assert_ne!(wide(folded).digest(1, 0), wide(U256::ONE).digest(1, 0), "victim: a holder shown one seat where the contract stored 2^64 + 1");
    assert!(!wide(U256::MAX).gated() && wide(U256::MAX).structural());
}

#[test]
fn a_file_read_back_is_the_file() {
    let mut d = spend("\t中\n");
    d.original("abi", "a b.json", b"[]").expect("a name");
    let (bytes, p) = compose(&d).expect("a file");
    assert_eq!(check(&bytes), Ok(p));
    assert_eq!(d.documents[0].kind, "abi");
}
