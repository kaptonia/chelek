use std::path::{Path, PathBuf};

use chelek_file::bundle::{gather, Given, Original};
use chelek_file::export::{folder, Body, NotWritten};
use chelek_file::kind::{self, hash, kind_of, read, Broken, Doc, Kind};
use chelek_file::link::{company, NotTaken as NoLink, Pointed};
use chelek_file::receipt::{self, take, NotTaken, Signed};
use chelek_literals::constants::FILE_MAX;
use chelek_literals::names::{self, company_link};
use chelek_literals::standard::CURRENT;
use chelek_literals::u256::U256;
use chelek_proposal::{Call, Draft};
use chelek_rules::receipt::DealName;

fn samples() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tools/samples")
}

fn folder_of(rel: &str) -> Vec<(String, Vec<u8>)> {
    let mut paths: Vec<PathBuf> = std::fs::read_dir(samples().join(rel)).expect("the samples").map(|e| e.expect("an entry").path()).filter(|p| p.is_file()).collect();
    paths.sort();
    paths.iter().map(|p| (p.file_name().expect("a name").to_string_lossy().to_string(), std::fs::read(p).expect("its bytes"))).collect()
}

fn files(f: &[(String, Vec<u8>)]) -> Vec<Given<'_>> {
    f.iter().map(|(name, bytes)| Given { name, bytes }).collect()
}

fn draft(chain: u64) -> Draft {
    Draft { chain, calls: vec![Call { to: [7; 20], value: U256::ZERO, data: vec![1, 2, 3, 4] }], note: "说明".into(), ..Draft::default() }
}

fn made(d: &Draft) -> Vec<u8> {
    chelek_proposal::compose(d).expect("a proposal").0
}

fn body(b: &[u8]) -> Body<'_> {
    Body { hash: hash(b), bytes: b }
}

#[test]
fn a_folder_of_each_other_product_is_read_with_every_original_it_names() {
    for (rel, act, originals) in [("venues/eravon/eravon-init-7c32c35f48db0d00", "init", 3), ("venues/eravon/eravon-claimDelivery-7c32c35f48db0d00", "claimDelivery", 2), ("venues/eravon/eravon-revoke-p1790000885-v1", "revoke", 1)] {
        let f = folder_of(rel);
        let g = gather(&files(&f));
        assert_eq!((g.proposals.len(), g.unused.len(), g.broken.len()), (1, 0, 0), "{rel}: {g:?}");
        let p = &g.proposals[0];
        assert_eq!(p.proposal.said.tags[1], act);
        assert!(p.originals.len() == originals && p.originals.iter().all(|o| matches!(o, Original::Here(_))), "{rel}: {:?}", p.originals);
    }
    let f = folder_of("venues/eravon");
    let g = gather(&files(&f));
    assert_eq!((g.proposals.len(), g.unused.len()), (2, 0), "two proposals over one shared original");
    assert_eq!(g.proposals[0].originals, g.proposals[1].originals);
    let f = folder_of("venues/galeed");
    let g = gather(&files(&f));
    assert_eq!((g.proposals.len(), g.unused.len(), g.broken.len()), (5, 0, 0), "victim: one whose files are named by their hashes and nothing is recognized: {g:?}");
    assert!(g.proposals.iter().flat_map(|p| &p.originals).all(|o| matches!(o, Original::Here(_))));
}

#[test]
fn an_original_is_known_by_its_hash_and_one_of_the_same_name_with_other_bytes_is_said_to_be_changed() {
    let mut d = draft(10);
    d.attach("采购合同.pdf", b"the contract").expect("a name");
    d.attach("e\u{301}t.txt", b"summer").expect("a name");
    d.attach("gone.txt", b"not brought").expect("a name");
    let bytes = made(&d);
    let given = [Given { name: "whatever.json", bytes: &bytes }, Given { name: "renamed.bin", bytes: b"summer" }, Given { name: "采购合同.pdf", bytes: b"the contract, edited" }, Given { name: "holiday.jpg", bytes: b"photo" }];
    let g = gather(&given);
    assert_eq!(g.proposals[0].originals, [Original::Changed(2), Original::Here(1), Original::Missing], "victim: one whose edited contract goes on chain under the hash of the first one");
    assert_eq!(g.unused, [3]);
    let composed = [Given { name: "p", bytes: &bytes }, Given { name: "\u{e9}t.txt", bytes: b"other" }];
    assert_eq!(gather(&composed).proposals[0].originals[1], Original::Changed(1), "one name however it is composed");
}

#[test]
fn an_earlier_proposal_attached_as_evidence_is_an_original_and_not_a_second_proposal() {
    let old = made(&draft(10));
    let mut d = Draft { note: "依据见附件".into(), ..draft(10) };
    d.attach("旧提案.json", &old).expect("a name");
    let new = made(&d);
    let g = gather(&[Given { name: "旧提案.json", bytes: &old }, Given { name: "proposal.json", bytes: &new }, Given { name: "copy.json", bytes: &new }]);
    assert_eq!((g.proposals.len(), g.proposals[0].file, g.proposals[0].originals.clone()), (1, 1, vec![Original::Here(0)]), "victim: one who sends out last year's proposal again because it lay in the folder");
    assert_eq!((g.repeats, g.unused.len()), (vec![(2, 1)], 0));
}

#[test]
fn a_damaged_document_is_said_as_its_kind_and_what_is_wrong_and_anything_else_is_not_ours() {
    let whole = made(&draft(10));
    let text = String::from_utf8(whole.clone()).expect("text");
    assert!(matches!(read(&whole), Some((Kind::Proposal, Ok(Doc::Proposal(_))))));
    for (bad, token) in [
        (format!("  {text}"), None),
        (text.replace("\"chain\":10", "\"chain\": 10"), None),
        (text.replace("\"chain\":10", "\"chain\":\"ten\""), Some("E_PROPOSAL_CHAIN")),
        (text[..text.len() - 1].to_string(), None),
    ] {
        match read(bad.as_bytes()) {
            Some((Kind::Proposal, Err(Broken::Law { token: said, .. }))) => assert!(token.is_none_or(|t| t == said), "{bad}: {said}"),
            other => panic!("victim: one whose half-copied proposal is listed as an unknown file: {bad}: {other:?}"),
        }
    }
    let large = format!("{{{}{}", " ".repeat(usize::try_from(FILE_MAX).expect("a size")), &text[1..]);
    assert!(matches!(read(large.as_bytes()), Some((Kind::Proposal, Err(Broken::TooLarge(_))))));
    let quoted = made(&Draft { note: format!("见 {{\"v\":\"{}\"}}", Kind::Charter.form()), ..draft(10) });
    assert_eq!(kind_of(&quoted), Some(Kind::Proposal), "what a note quotes is not what the file is");
    assert_eq!(kind_of(&quoted[..quoted.len() - 1]), Some(Kind::Proposal), "nor when the file is cut short");
    for other in [&b"%PDF-1.7"[..], b"", b"[{\"v\":\"chelek.proposal/1\"}]", b"{\"v\":\"chelek.proposal/2\"}", b"{\"a\":{\"v\":\"chelek.proposal/1\"}}", b"{}", b"\"chelek.proposal/1\""] {
        assert_eq!(kind_of(other), None, "{}", String::from_utf8_lossy(other));
    }
}

#[test]
fn a_charter_is_answered_with_its_fields_its_hash_and_the_companys_address() {
    use chelek_charter::{compose, Holder, Minutes, Schedule};
    let schedule = Schedule::over(3_600, 480, &Minutes::of(0..10_080)).expect("a schedule");
    let holders = vec![Holder { holder: [1; 20], seats: 60 }, Holder { holder: [2; 20], seats: 40 }];
    let (bytes, c) = compose(&chelek_charter::Draft { chain: 10, schedule, holders, predecessor: None, statement: "林昭有限公司".into() }).expect("a charter");
    let g = gather(&[Given { name: "章程-林昭有限公司-OP.json", bytes: &bytes }]);
    let (_, got) = &g.charters[0];
    assert_eq!((got.hash, got.seats, got.said.statement.as_str()), (hash(&bytes), 100, "林昭有限公司"));
    let at = kind::charter(got, CURRENT);
    assert_eq!(at, c.addresses(&CURRENT.into()));
    assert_ne!(at.company, at.wallet);
}

fn other_half(sig: &[u8; 65]) -> [u8; 65] {
    let order = chelek::hexfmt::decode("0xfffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141").expect("the order");
    let mut out = *sig;
    let mut borrow = 0i16;
    for i in (0..32).rev() {
        let x = i16::from(order[i]) - i16::from(sig[32 + i]) - borrow;
        borrow = i16::from(x < 0);
        out[32 + i] = u8::try_from(x.rem_euclid(256)).expect("a byte");
    }
    out[64] = 55 - sig[64];
    out
}

#[test]
fn a_receipt_file_is_taken_only_for_its_deal_its_signer_and_an_empty_place() {
    let one = std::fs::read(samples().join("files/receipt-signer1.json")).expect("the sample");
    let two = std::fs::read(samples().join("files/receipt-signer2.json")).expect("the sample");
    let (a, b) = (receipt::read(&one).expect("reads"), receipt::read(&two).expect("reads"));
    assert_eq!(a.deal, b.deal);
    let list = [a.signer, b.signer];
    let (place, r) = take(&two, &a.deal, &list, &[None, None]).expect("the second signer's");
    assert_eq!((place, r), (1, b.receipt));
    assert_eq!(receipt::write(&a), one, "written as it was read");
    assert_eq!(take(&two, &DealName([9; 32]), &list, &[]).unwrap_err(), NotTaken::OtherDeal(b.deal), "victim: one whose signature for another sale is counted for this one");
    assert_eq!(take(&two, &a.deal, &[a.signer], &[None]).unwrap_err(), NotTaken::NotListed(b.signer));
    assert_eq!(take(&two, &a.deal, &list, &[None, Some(r)]).unwrap_err(), NotTaken::Held(1));
    let lent = receipt::write(&Signed { signer: b.signer, ..a });
    assert_eq!(take(&lent, &a.deal, &list, &[None, None]).unwrap_err(), NotTaken::OtherSigner { said: b.signer, signed: Some(a.signer) }, "victim: one who believes the second signature is in, and whose transfer the chain refuses");
    let with = |sig: &[u8]| String::from_utf8(one.clone()).expect("text").replace(&chelek::hexfmt::encode(&a.receipt.0), &chelek::hexfmt::encode(sig)).into_bytes();
    let mut old = a.receipt.0;
    old[64] -= 27;
    let (_, r) = take(&with(&old), &a.deal, &list, &[]).expect("a wallet that writes 0 and 1");
    assert_eq!(receipt::write(&Signed { receipt: r, ..a }), one, "written out again in the one form");
    let odd_v = [&a.receipt.0[..64], &[29]].concat();
    let fifth = String::from_utf8(one.clone()).expect("text").replace("{\"deal\"", "{\"also\":1,\"deal\"").into_bytes();
    for (bad, what) in [(with(&other_half(&a.receipt.0)), "sig"), (with(&a.receipt.0[..64]), "sig"), (with(&odd_v), "sig"), ([b" ", &one[..]].concat(), "canon"), (fifth, "members")] {
        assert_eq!(take(&bad, &a.deal, &list, &[]).unwrap_err(), NotTaken::Form(what), "{}", String::from_utf8_lossy(&bad));
    }
}

#[test]
fn a_company_link_is_read_whole_or_not_at_all_and_only_says_where() {
    let at = [0x1a; 20];
    let good = company_link(10, &at, Some(160_000_000));
    let want = Pointed { chain: 10, company: at, founded_at: Some(160_000_000) };
    assert_eq!(company(&good), Ok(want));
    let hex = chelek::hexfmt::encode(&at);
    for same in [format!("  {good}\r\n"), good.replace("chelek://company", "CHELEK://Company"), good.replace(&hex[2..], &hex[2..].to_uppercase()), format!("{good}&from=qr"), good.replace("?b=", "?x=1&b=")] {
        assert_eq!(company(&same), Ok(want), "{same}");
    }
    assert_eq!(company(&company_link(1, &at, None)), Ok(Pointed { chain: 1, company: at, founded_at: None }));
    let top = (1u64 << 53) - 1;
    assert!(company(&format!("chelek://company/{top}/{hex}?b={top}")).is_ok());
    let to = format!("chelek://company/10/{hex}");
    for bad in [
        format!("{good}#x"),
        format!("{to}/"),
        format!("{to}/2"),
        format!("chelek://company/010/{hex}"),
        format!("chelek://company//{hex}"),
        format!("chelek://company/{}/{hex}", top + 1),
        format!("{to}?b="),
        format!("{to}?b"),
        format!("{to}?b=1&b=1"),
        format!("{to}?b={}", top + 1),
        format!("{to}?b=-1"),
        format!("{to}?b=01"),
        format!("chelek://company/10/{}", &hex[..41]),
        format!("{to}?n=%41"),
        format!("{to}?n=公司"),
        format!("{to}?n={}", "x".repeat(256)),
        format!("\u{3000}{good}"),
        "chelek://company".into(),
        "chelek://".into(),
        "chelek:company/10".into(),
        hex.clone(),
        String::new(),
    ] {
        assert_eq!(company(&bad), Err(NoLink::Broken), "victim: one whose cut-off link opens another company: {bad}");
    }
    for (other, name) in [("https://example.org/a%20b#c", "https"), ("ethereum:0x11@10", "ethereum"), ("Eravon://open?e=1", "eravon"), ("chelek://launch?e=1", "chelek")] {
        assert_eq!(company(other), Err(NoLink::Other(name.into())), "{other}");
    }
}

#[test]
fn a_folder_written_out_comes_back_byte_for_byte_and_never_with_two_names_alike() {
    let mut d = draft(10);
    let originals: [(&str, &[u8]); 10] = [("proposal.json", b"a"), ("Proposal.JSON", b"b"), ("合同 .pdf", b"c"), ("合同-.pdf", b"d"), ("../../etc/passwd", b"e"), ("desktop.ini", b"f"), ("con.txt", b"g"), ("e\u{301}.txt", b"h"), ("E\u{301}.txt", b"i"), ("..", b"j")];
    for (n, b) in originals {
        d.attach(n, b).expect("a name");
    }
    d.attach(&format!("{}.pdf", "长".repeat(200)), b"k").expect("a name");
    let (one, two) = (made(&d), made(&Draft { chain: 8453, ..d.clone() }));
    let held: Vec<&[u8]> = originals.iter().map(|(_, b)| *b).chain([&b"k"[..]]).collect();
    let f = folder("提案-采购 / 第二季度", &[body(&two), body(&one)], &held).expect("written");
    assert_eq!(f.name, format!("提案-采购-第二季度-{}", &chelek::hexfmt::encode(&hash(&one))[2..10]), "the hash of the lowest chain's");
    assert_eq!((f.files[0].0.as_str(), f.files[1].0.as_str(), f.missing.len()), ("proposal-10.json", "proposal-8453.json", 0));
    let named: Vec<&str> = f.files.iter().map(|(n, _)| n.as_str()).collect();
    let mut low: Vec<String> = named.iter().map(|n| names::encode(names::Kind::Attachment, &n.to_lowercase()).expect("a name")).collect();
    low.sort();
    low.dedup();
    assert_eq!(low.len(), named.len(), "victim: one on a disk that takes A and a for one name, with one file lying over another: {named:?}");
    for n in &named {
        assert!(n.len() <= 255 && !n.contains(['/', '\\', ':']) && !n.starts_with("..") && !n.eq_ignore_ascii_case("desktop.ini"), "{n}");
    }
    assert!(named.iter().any(|n| n.starts_with('长') && n.ends_with(".pdf")));
    let back = gather(&files(&f.files));
    assert_eq!((back.proposals.len(), back.unused.len(), back.broken.len()), (2, 0, 0), "{back:?}");
    assert!(back.proposals.iter().all(|p| p.originals.iter().all(|o| matches!(o, Original::Here(_)))));
    let again: Vec<&[u8]> = f.files.iter().skip(2).map(|(_, b)| b.as_slice()).collect();
    assert_eq!(folder("提案-采购 / 第二季度", &[body(&one), body(&two)], &again).expect("again"), f);
    let single = folder("Proposal-x", &[body(&one)], &held).expect("one chain");
    assert_eq!((single.files[0].0.as_str(), single.files[1].0.as_str()), ("proposal.json", "proposal-2.json"));
}

#[test]
fn nothing_is_written_when_the_bytes_are_not_the_ones_on_chain() {
    let one = made(&draft(10));
    let said = Body { hash: [3; 32], bytes: &one };
    assert_eq!(folder("t", &[said], &[]).unwrap_err(), NotWritten::Mismatch { said: [3; 32], is: hash(&one) }, "victim: one who hands on a file that is not what the holders voted for");
    assert_eq!(folder("t", &[], &[]).unwrap_err(), NotWritten::NoBody);
    assert_eq!(folder("t", &[body(&one), body(&one)], &[]).unwrap_err(), NotWritten::TwoOnOneChain(10));
    assert!(matches!(folder("t", &[body(b"{}")], &[]).unwrap_err(), NotWritten::Law(_)));
    let mut d = draft(10);
    d.attach("a.txt", b"held nowhere").expect("a name");
    let p = made(&d);
    assert_eq!(folder("t", &[body(&p)], &[]).expect("the body alone").missing.len(), 1);
}
