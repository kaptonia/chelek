use chelek_literals::u256::U256;
use chelek_proposal::Call;
use chelek_rules::note::Note;
use chelek_rules::read::At;

const BOOK: At = [0xb0; 20];

fn call(data: Vec<u8>) -> Call {
    Call { to: BOOK, value: U256::ZERO, data }
}

fn word(n: u64) -> [u8; 32] {
    U256::from_u64(n).to_be()
}

fn note() -> Note {
    Note { deal: [7; 32], signers: vec![[1; 20], [2; 20]], until: U256::from_u64(9) }
}

#[test]
fn a_note_is_read_as_the_book_decodes_it_and_written_one_way() {
    let n = note();
    let good = call(n.bytes());
    assert_eq!(good.data[..4], [0x8b, 0xcd, 0x6a, 0x17]);
    assert_eq!(good.data.len(), 4 + 6 * 32);
    assert_eq!(Note::as_the_book_reads(&good, &BOOK), Some(n.clone()));
    assert_eq!(Note::as_written(&good, &BOOK), Some(n.clone()));
    let tail = call([&good.data[..], &[1]].concat());
    assert_eq!((Note::as_the_book_reads(&tail, &BOOK), Note::as_written(&tail, &BOOK)), (Some(n.clone()), None));
    let head = &good.data[..4];
    let list: Vec<u8> = [word(2), [[0; 12].as_slice(), &[1; 20]].concat().try_into().expect("32"), [[0; 12].as_slice(), &[2; 20]].concat().try_into().expect("32")].concat();
    let gap = call([head, &n.deal, &word(0x80), &word(9), &word(77), &list].concat());
    assert_eq!((Note::as_the_book_reads(&gap, &BOOK), Note::as_written(&gap, &BOOK)), (Some(n), None), "a list written elsewhere reads the same and is not the one way");
}

#[test]
fn what_the_book_cannot_decode_is_no_note() {
    let n = note();
    let head = &n.bytes()[..4].to_vec();
    let bad: Vec<(&str, Vec<u8>)> = vec![
        ("no words", head.clone()),
        ("two words", [&head[..], &n.deal, &word(0x60)].concat()),
        ("an offset past the end", [&head[..], &n.deal, &U256::MAX.to_be(), &word(9), &word(1)].concat()),
        ("an offset of 2^64", [&head[..], &n.deal, &U256([0, 1, 0, 0]).to_be(), &word(9), &word(0)].concat()),
        ("an enormous list", [&head[..], &n.deal, &word(0x60), &word(9), &U256::MAX.to_be()].concat()),
        ("a list of 2^59", [&head[..], &n.deal, &word(0x60), &word(9), &word(1 << 59)].concat()),
        ("a list one short", [&head[..], &n.deal, &word(0x60), &word(9), &word(2), &word(1)].concat()),
        ("an address over twenty bytes", [&head[..], &n.deal, &word(0x60), &word(9), &word(1), &[1; 32]].concat()),
    ];
    for (what, data) in bad {
        assert_eq!(Note::as_the_book_reads(&call(data), &BOOK), None, "{what}");
    }
    assert!(!Note::is_on(&Call { to: [1; 20], ..call(n.bytes()) }, &BOOK));
    assert!(!Note::is_on(&call(vec![0x8b, 0xcd, 0x6a]), &BOOK));
}

#[test]
fn the_note_the_standard_took_in_its_own_run_is_read_and_written_back() {
    let chain = std::fs::read(std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tools/samples/chain.json")).expect("the sample");
    let text = String::from_utf8(chain).expect("text");
    let at = text.find("0x8bcd6a17").expect("the note");
    let hex: String = text[at..].chars().take_while(|c| *c != '"').collect();
    let data = chelek::hexfmt::decode(&hex).expect("hex");
    let n = Note::as_written(&call(data.clone()), &BOOK).expect("a note in the one way");
    assert_eq!((n.signers.len(), n.bytes()), (2, data));
}
