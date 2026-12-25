use std::ffi::{OsStr, OsString};
use std::path::{Path, PathBuf};

use chelek::json::{canon_bytes, Value};
use chelek_charter::answer::{answer, Misuse};
use chelek_charter::token::Token;
use chelek_literals::json::{read, In};

fn conformance() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../base/chelek-conformance")
}

fn manifest() -> In {
    read(&std::fs::read(conformance().join("charter-corpus/manifest.json")).expect("the corpus")).expect("a JSON manifest")
}

fn value(v: &In) -> Value {
    match v {
        In::Null => Value::Null,
        In::Bool(b) => Value::Bool(*b),
        In::Int(n) => Value::Int(u64::try_from(*n).expect("an int")),
        In::Str(s) => Value::Str(s.clone()),
        In::Arr(a) => Value::Arr(a.iter().map(value).collect()),
        In::Obj(m) => Value::Obj(m.iter().map(|(k, v)| (k.clone(), value(v))).collect()),
    }
}

fn texts<'a>(case: &'a In, key: &str) -> Option<Vec<&'a str>> {
    case.get(key).and_then(In::as_arr).map(|a| a.iter().filter_map(In::as_str).collect())
}

#[test]
fn every_case_of_the_corpus_gets_the_criterions_answer_byte_for_byte() {
    let root = conformance().join("charter-corpus");
    let read = |p: &OsStr| -> Option<Vec<u8>> { std::fs::read(root.join(p)).ok() };
    let manifest = manifest();
    let cases = manifest.get("cases").and_then(In::as_arr).expect("cases");
    let mut apart: Vec<String> = Vec::new();
    let (mut answered, mut misused) = (0, 0);
    for case in cases {
        let slug = case.get("slug").and_then(In::as_str).expect("a slug");
        let argv: Vec<OsString> = match texts(case, "argv") {
            Some(whole) => whole,
            None => case.get("cmd").and_then(In::as_str).into_iter().chain(texts(case, "args").expect("args")).collect(),
        }
        .into_iter()
        .map(OsString::from)
        .collect();
        let said = answer(&argv, &read);
        let same = match case.get("predicted").expect("a prediction") {
            In::Null => {
                misused += 1;
                said.is_err()
            }
            want => {
                answered += 1;
                said.as_deref() == Ok(&canon_bytes(&value(want))[..])
            }
        };
        if !same {
            apart.push(format!("{slug}: {argv:?} says {:?}", said.map(|b| String::from_utf8_lossy(&b).into_owned())));
        }
    }
    assert!(apart.is_empty(), "{} of {} cases apart; victim: two founders whose programs give one charter two companies:\n{}", apart.len(), cases.len(), apart.join("\n"));
    assert_eq!((cases.len(), answered, misused), (537, 468, 69), "every case was asked");
}

#[test]
fn the_tokens_are_the_laws_vocabulary_and_none_beside_it() {
    let manifest = manifest();
    let mut want: Vec<&str> = texts(&manifest, "vocabularies").expect("the vocabularies").into_iter().filter_map(|w| w.strip_prefix("token:")).collect();
    let mut have: Vec<&str> = Token::OWN.iter().map(|t| t.name()).chain(chelek::tokens::CanonToken::ALL.iter().map(|t| t.as_str())).collect();
    want.sort_unstable();
    have.sort_unstable();
    assert_eq!((have.len(), have), (31, want));
}

#[test]
fn what_is_not_in_the_commands_form_is_misuse_whatever_the_charter_says() {
    let any = |_: &OsStr| -> Option<Vec<u8>> { Some(b"not a charter".to_vec()) };
    let none = |_: &OsStr| -> Option<Vec<u8>> { None };
    let ask = |words: &[&str]| answer(&words.iter().map(OsString::from).collect::<Vec<_>>(), &any);
    for (words, why) in [
        (&["walk", "c", ""][..], Misuse::Argument("the second")),
        (&["walk", "c", "01"], Misuse::Argument("the second")),
        (&["walk", "c", "+1"], Misuse::Argument("the second")),
        (&["walk", "c", "9007199254740992"], Misuse::Argument("the second")),
        (&["walk", "c", "99999999999999999999999999999999999999999999"], Misuse::Argument("the second")),
        (&["walk", "c", "1", " 1"], Misuse::Argument("the window")),
        (&["bound", "c", "0"], Misuse::Argument("the window")),
        (&["address", "c", "0xFD7a30a6e27b91e3d40e1d8bb720a84e1ddd1f76", "0x292b0e78b1cdb4de8255b8697b3f707729e84eeb", "0x5b372b04f569a3af547adcbdfe1c75a42947ed70"], Misuse::Argument("the logic")),
        (&["check"], Misuse::Count),
        (&["walk", "c", "1", "2", "3"], Misuse::Count),
        (&["Check", "c"], Misuse::Command),
    ] {
        assert_eq!(ask(words), Err(why), "{words:?}");
    }
    assert_eq!(ask(&["walk", "c", "0", "0"]), Ok(br#"{"ok":false,"token":"E_JSON"}"#.to_vec()), "a window of nothing is the law's to refuse");
    assert_eq!(answer(&["check".into(), "gone".into()], &none), Err(Misuse::Unreadable));
    assert_eq!(answer(&[], &any), Err(Misuse::NoCommand));
}
