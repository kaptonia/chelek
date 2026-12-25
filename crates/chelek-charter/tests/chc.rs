use std::ffi::OsString;
use std::path::Path;
use std::process::Command;

fn corpus(name: &str) -> OsString {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../base/chelek-conformance/charter-corpus/docs").join(name).into_os_string()
}

fn run(args: &[OsString]) -> (Option<i32>, Vec<u8>) {
    let out = Command::new(env!("CARGO_BIN_EXE_chc")).args(args).output().expect("chc starts");
    (out.status.code(), out.stdout)
}

#[test]
fn the_command_writes_one_answer_with_no_line_end_and_a_refusal_is_an_answer() {
    let office = corpus("d001_ok_office_hours.json");
    let (code, out) = run(&["bound".into(), office.clone()]);
    assert_eq!((code, out), (Some(0), br#"{"bound":"241200","ok":true}"#.to_vec()));
    let (code, out) = run(&["walk".into(), office, "0".into(), "1".into()]);
    assert_eq!((code, out), (Some(0), br#"{"ok":false,"token":"E_WALK_WINDOW"}"#.to_vec()));
}

#[test]
fn what_cannot_be_read_or_is_not_a_command_exits_two_and_says_nothing() {
    let here = OsString::from(env!("CARGO_MANIFEST_DIR"));
    let office = corpus("d001_ok_office_hours.json");
    for args in [vec![], vec!["check".into()], vec!["check".into(), here], vec!["check".into(), corpus("no-such.json")], vec!["bound".into(), office.clone(), "0".into()], vec!["check".into(), office.clone(), "x".into()]] {
        assert_eq!(run(&args), (Some(2), Vec::new()), "{args:?}");
    }
    let big = std::env::temp_dir().join(format!("chelek-chc-big-{}", std::process::id()));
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
    let office = corpus("d001_ok_office_hours.json");
    for args in [vec![bad.clone()], vec![bad.clone(), office.clone()], vec!["check".into(), bad.clone()], vec!["walk".into(), office.clone(), bad.clone()], vec!["bound".into(), office.clone(), bad.clone()], vec!["address".into(), office, bad.clone(), bad.clone(), bad]] {
        assert_eq!(run(&args), (Some(2), Vec::new()), "{args:?}");
    }
}
