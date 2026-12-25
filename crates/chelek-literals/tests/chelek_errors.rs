use chelek_literals::contract::{self, DECLARED};

#[test]
fn the_sixty_two_names_the_contracts_refuse_by_are_read_from_their_sources() {
    assert_eq!(DECLARED, [("chelek:Chelek", 37), ("chelek:ChelekBook", 21), ("chelek:ChelekCopies", 4), ("chelek:ChelekLedger", 4), ("chelek:ChelekWallet", 7)], "victim: a holder whose refused transaction says no reason");
    assert_eq!(contract::names().len(), 62);
    assert_eq!(contract::all().len(), 62, "one name has one shape on every contract that carries it");
}

#[test]
fn a_refusal_that_wraps_another_keeps_its_shape() {
    let shape = contract::selector_of(contract::CALL_FAILED).and_then(|s| contract::sig_of(&s));
    assert_eq!(shape, Some("CallFailed(uint256,bytes)"), "victim: one shown the outer refusal of a call and never the reason inside it");
}
