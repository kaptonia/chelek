use std::path::{Path, PathBuf};
use std::process::Command;

use chelek_store::record::Kind;
use chelek_vault::onboard::{first, Landing};
use chelek_vault::vault::Source;
use chelek_vault::{records, store};

const PIN: &str = "48261537";
const NOW: u64 = 1_700_000_000;

fn cks(pass: &Path, args: &[&str]) -> (Option<i32>, String) {
    let o = Command::new(env!("CARGO_BIN_EXE_cks")).args(args).arg("--passcode-file").arg(pass).env("HOME", std::env::temp_dir()).output().expect("started");
    (o.status.code(), String::from_utf8_lossy(&o.stdout).to_string())
}

fn scratch() -> (PathBuf, PathBuf, String) {
    let dir = std::env::temp_dir().join(format!("chelek-bundle-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(dir.join("data")).expect("scratch");
    let pass = dir.join("pass");
    std::fs::write(&pass, format!("{PIN}\n")).expect("the passcode of the bench");
    #[cfg(unix)]
    std::fs::set_permissions(&pass, std::os::unix::fs::PermissionsExt::from_mode(0o600)).expect("its owner's alone");
    let data = dir.join("data").display().to_string();
    (dir, pass, data)
}

#[test]
fn a_record_changed_any_number_of_times_goes_into_a_bundle_and_comes_out_and_a_refused_one_leaves_nothing() {
    let (dir, pass, data) = scratch();
    records::bind(&data).expect("bound");
    let me = first(&data, "one", Source::Fresh, PIN, &Landing::FACTORY, &[], NOW).expect("the first").address;
    chelek_vault::keybox::unlock(PIN).expect("opens");
    let st = store::open_write(&data, &me, "test", NOW).expect("the writer");
    let long = "x".repeat(64);
    let steps: [(&str, &[(&str, &str)]); 9] = [
        ("none", &[("one", "1a"), ("two", "2a")]),
        ("once", &[("one", "1a"), ("two", "2a")]),
        ("once", &[("one", "1b")]),
        ("twice", &[("one", "1a"), ("two", "2a")]),
        ("twice", &[("one", "1b")]),
        ("twice", &[("two", "2b")]),
        ("back", &[("one", "1a"), ("two", "2a")]),
        ("back", &[("one", "1b")]),
        ("back", &[("one", "1c")]),
    ];
    for (n, (id, parts)) in steps.iter().enumerate() {
        st.put(Kind::Draft, id, &[], &parts.iter().map(|(n, b)| (n.to_string(), b.as_bytes().to_vec())).collect::<Vec<_>>(), NOW + n as u64).expect("written");
    }
    for text in ["a", "b"] {
        st.put(Kind::Draft, "long", &[], &[(long.clone(), text.as_bytes().to_vec())], NOW).expect("written");
    }
    let folder = records::record_dir(&me, Kind::Draft.home(), "twice").expect("its folder");
    assert!(folder.join("one~.draft").is_file() && folder.join("two~.draft").is_file(), "both lie under their other name");
    drop(st);

    let bundle = dir.join("all.bundle").display().to_string();
    let export = || cks(&pass, &["export", "--data", &data, "--writer", "test", "--now", "1700000100", "--out", &bundle]);
    let stray = Path::new(&data).join("a b.txt");
    std::fs::write(&stray, b"someone's").expect("laid");
    for before in [None, Some(b"an older bundle")] {
        if let Some(b) = before {
            std::fs::write(&bundle, b).expect("laid");
        }
        let (code, said) = export();
        assert!(code == Some(1) && said.contains("E_STORE_ARCHIVE") && said.contains("a b.txt"), "{said}");
        assert_eq!(std::fs::read(&bundle).ok().as_deref(), before.map(|b| &b[..]), "victim: one told no, who takes away the bundle left there and can open it nowhere");
    }
    std::fs::remove_file(&stray).expect("taken away");

    let (code, said) = export();
    assert_eq!(code, Some(0), "victim: one who changed a draft once and can take their data nowhere: {said}");
    let there = dir.join("there").display().to_string();
    let import = Command::new(env!("CARGO_BIN_EXE_cks")).args(["import", "--data", &there, "--bundle", &bundle]).env("HOME", std::env::temp_dir()).output().expect("started");
    assert!(import.status.success(), "{}", String::from_utf8_lossy(&import.stdout));
    for (id, part, text) in [("none", "one", "1a"), ("none", "two", "2a"), ("once", "one", "1b"), ("once", "two", "2a"), ("twice", "one", "1b"), ("twice", "two", "2b"), ("back", "one", "1c"), ("back", "two", "2a"), ("long", long.as_str(), "b")] {
        let got = dir.join(format!("{id}-{part}"));
        let (code, said) = cks(&pass, &["part", "--data", &there, "--address", &me, "--box", "proposals", "--id", id, "--name", part, "--out", &got.display().to_string()]);
        assert_eq!(code, Some(0), "{id} {part}: {said}");
        assert_eq!(std::fs::read(&got).expect("read"), text.as_bytes(), "{id} {part}");
    }
    let _ = std::fs::remove_dir_all(&dir);
}
