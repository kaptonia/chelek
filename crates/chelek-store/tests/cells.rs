use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use chelek_seal::envelope::Doc;
use chelek_seal::keybox::{hold_master, local_key, LocalKey};
use chelek_store::cells;
use chelek_store::fault::Fault;
use chelek_store::seam;
use chelek_store::settings::TokenRow;

const AT: &str = "CHELEK_CELLS_AT";
const MINE: &str = "CHELEK_CELLS_MINE";
const TIMES: u8 = 40;

fn key() -> LocalKey {
    hold_master(&[5; 32]);
    local_key().expect("held")
}

fn machine(tag: &str) -> PathBuf {
    let d = std::env::temp_dir().join(format!("chelek-cells-test-{tag}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).expect("scratch");
    d
}

fn row(label: &str, decimals: u8) -> TokenRow {
    TokenRow { chain: 1, address: format!("0x{}", "ab".repeat(20)), label: label.into(), decimals: Some(decimals), source: "chain".into() }
}

fn write_mine(at: &Path, mine: &str) {
    let k = key();
    for n in 1..=TIMES {
        cells::change_global(at, &k, |g| {
            let rows = g.tokens.get_or_insert_with(Vec::new);
            rows.retain(|r| r.label != mine);
            rows.push(row(mine, n));
            Ok(())
        })
        .expect("changed");
    }
}

#[test]
fn one_of_the_two_writers() {
    if let (Some(at), Ok(mine)) = (std::env::var_os(AT), std::env::var(MINE)) {
        write_mine(Path::new(&at), &mine);
    }
}

#[test]
fn two_processes_each_changing_its_own_cell_both_keep_it() {
    let at = machine("two");
    let start = |mine: &str| {
        let mut c = Command::new(std::env::current_exe().expect("this test"));
        c.args(["one_of_the_two_writers", "--exact"]).env(AT, &at).env(MINE, mine).stdout(Stdio::null());
        chelek_os::spawn(&mut c).expect("started")
    };
    let both = [start("window"), start("command line")];
    for mut c in both {
        assert!(c.wait().expect("ended").success());
    }
    let mut kept: Vec<(String, Option<u8>)> = cells::global(&at, &key()).expect("reads").tokens.expect("rows").into_iter().map(|r| (r.label, r.decimals)).collect();
    kept.sort();
    assert_eq!(kept, [("command line".into(), Some(TIMES)), ("window".into(), Some(TIMES))], "victim: one who adds a coin in the window while a command adds another, and finds one of them gone");
    let _ = std::fs::remove_dir_all(&at);
}

#[test]
fn a_file_that_does_not_open_is_refused_and_left_as_it_was() {
    let at = machine("unread");
    let k = key();
    cells::change_global(&at, &k, |g| {
        g.export_dir = "/x".into();
        Ok(())
    })
    .expect("made");
    let file = at.join(seam::F_SETTINGS);
    let whole = std::fs::read(&file).expect("on disk");
    assert!(!String::from_utf8_lossy(&whole).contains("exportDir"), "sealed: no member is readable on disk");
    for bad in [b"{}".to_vec(), whole[..whole.len() - 1].to_vec(), Vec::new()] {
        std::fs::write(&file, &bad).expect("laid");
        assert!(matches!(cells::change_global(&at, &k, |_| Ok(())), Err(Fault::Sealed(_))), "victim: one whose settings a fault damaged, overwritten with empty ones at the next change");
        assert_eq!(std::fs::read(&file).expect("kept"), bad);
    }
    std::fs::write(&file, &whole).expect("laid");
    let said = cells::change(&at, Doc::GlobalSettings, seam::F_SETTINGS, &k, |_| Err::<(Vec<u8>, ()), _>(Fault::Form("no".into())));
    assert!(said.is_err() && std::fs::read(&file).expect("kept") == whole, "a change refused writes nothing");
    assert!(matches!(cells::change(&at, Doc::Company, "x", &k, |_| Ok((Vec::new(), ()))), Err(Fault::Kind(_))), "an identity's own record is not the machine's");
    let _ = std::fs::remove_dir_all(&at);
}
