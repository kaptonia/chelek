use chelek_literals::literals::{local, LOCAL_DATA_KINDS};
use chelek_seal::envelope::{self as env, Doc, Expect, Ident, Owner};

const KEY: [u8; 32] = [7; 32];

fn ident(doc: Doc) -> Ident {
    let owner = if doc.in_machine() { Owner::Machine } else { Owner::Home("0123456789abcdef0123456789abcdef".into()) };
    Ident { owner, doc, logical: format!("{doc:?}") }
}

#[test]
fn each_kind_is_sealed_under_its_own_word_and_reads_back_as_itself_only() {
    let house: Vec<Doc> = Doc::ALL.into_iter().filter(|d| d.tag().starts_with("chelek/local/")).collect();
    let mut words: Vec<&str> = house.iter().map(|d| d.tag()).collect();
    words.sort_unstable();
    let mut register = LOCAL_DATA_KINDS.to_vec();
    register.sort_unstable();
    assert_eq!(words, register, "every word of the register is one kind's, none twice");
    for (doc, word) in [
        (Doc::Company, local::COMPANY),
        (Doc::Venture, local::VENTURE),
        (Doc::Draft, local::DRAFT),
        (Doc::Proposal, local::PROPOSAL),
        (Doc::Original, local::ORIGINAL),
        (Doc::Deal, local::DEAL),
        (Doc::Offer, local::OFFER),
        (Doc::Progress, local::PROGRESS),
        (Doc::Label, local::LABEL),
        (Doc::TxReceipt, local::TX_RECEIPT),
        (Doc::NoticeRead, local::NOTICE_READ),
        (Doc::CasePost, local::CASE_POST),
        (Doc::IdentitySettings, local::IDENTITY_SETTINGS),
        (Doc::Reading, local::READING),
        (Doc::ReadFloor, local::READ_FLOOR),
        (Doc::GlobalSettings, local::GLOBAL_SETTINGS),
    ] {
        assert_eq!(doc.tag(), word, "victim: a holder whose machine settings are sealed as a company and refused at the next start");
    }
    for doc in Doc::ALL {
        let id = ident(doc);
        let sealed = env::envelope(&KEY, &id, &[3; env::NONCE], b"{}").expect("sealed");
        assert_eq!(Doc::from_tag(doc.tag()), Some(doc));
        for other in Doc::ALL {
            let ex = Expect { owner: Some(id.owner.clone()), doc: other, rel: Some(id.logical.clone()) };
            let got = env::unseal(&KEY, &ex, &sealed, "t", None);
            if other == doc {
                assert_eq!(got.expect("opens"), b"{}", "{doc:?}");
            } else {
                assert!(got.expect_err("refused").tail.starts_with("other-kind"), "{doc:?} read as {other:?}");
            }
        }
    }
}

#[test]
fn what_the_whole_machine_shares_is_the_machine_s() {
    for (doc, shared) in [(Doc::GlobalSettings, true), (Doc::Label, true), (Doc::IdentitySettings, false), (Doc::Reading, false), (Doc::ReadFloor, false), (Doc::Company, false)] {
        assert_eq!(doc.in_machine(), shared, "{doc:?}");
    }
}
