use std::ffi::OsString;
use std::path::Path;
use std::process::Command;

fn corpus(name: &str) -> OsString {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../base/chelek-conformance/proposal-corpus/docs").join(name).into_os_string()
}

fn run(args: &[OsString]) -> (Option<i32>, Vec<u8>) {
    let out = Command::new(env!("CARGO_BIN_EXE_chp")).args(args).output().expect("chp starts");
    (out.status.code(), out.stdout)
}

#[test]
fn the_command_writes_one_answer_with_no_line_end_and_a_refusal_is_an_answer() {
    let spend = std::fs::read_dir(corpus("")).expect("the corpus").flatten().find(|e| e.file_name().to_string_lossy().ends_with("_ok_spend.json")).expect("ok_spend").path().into_os_string();
    let want = br#"{"contribution":false,"digest":"0x69e3907883b458c08466f364d92b08c465c1599103decb4e9a6f491166d8e45b","gated":false,"ok":true,"priced":false,"proposalHash":"0x303951b9d7507a7d80da00f57f9877f842c9cc35af20d95ab6baf7040123af23","structural":false}"#;
    assert_eq!(run(&["check".into(), spend]), (Some(0), want.to_vec()));
    let at = std::env::temp_dir().join(format!("chelek-chp-{}.json", std::process::id()));
    std::fs::write(&at, b"[]").expect("a file");
    let said = run(&["check".into(), at.clone().into_os_string()]);
    let _ = std::fs::remove_file(&at);
    assert_eq!(said, (Some(0), br#"{"ok":false,"token":"E_PROPOSAL"}"#.to_vec()));
}

#[test]
fn what_cannot_be_read_or_is_not_the_command_exits_two_and_says_nothing() {
    let here = OsString::from(env!("CARGO_MANIFEST_DIR"));
    for args in [vec![], vec!["check".into()], vec!["check".into(), here.clone()], vec!["check".into(), corpus("no-such.json")], vec!["check".into(), here.clone(), here], vec!["walk".into(), corpus("no-such.json")]] {
        assert_eq!(run(&args), (Some(2), Vec::new()), "{args:?}");
    }
    let big = std::env::temp_dir().join(format!("chelek-chp-big-{}", std::process::id()));
    std::fs::File::create(&big).and_then(|f| f.set_len(16 * 1024 * 1024 + 1)).expect("a file past the bound");
    let said = run(&["check".into(), big.clone().into_os_string()]);
    let _ = std::fs::remove_file(&big);
    assert_eq!(said, (Some(2), Vec::new()));
}

#[cfg(unix)]
#[test]
fn an_argument_that_is_no_text_is_misuse_and_never_a_crash() {
    use std::os::unix::ffi::OsStringExt;
    let bad = OsString::from_vec(vec![0xff, 0xfe]);
    for args in [vec![bad.clone()], vec![bad.clone(), corpus("")], vec!["check".into(), bad]] {
        assert_eq!(run(&args), (Some(2), Vec::new()), "{args:?}");
    }
}
