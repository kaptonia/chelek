use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::Duration;

const AT: &str = "CHELEK_CUT_AT";
const ROUTE: &str = "CHELEK_CUT_ROUTE";
const LEN: usize = 1 << 20;
const FILE: &str = "record.company";

fn scratch(tag: &str) -> PathBuf {
    let d = std::env::temp_dir().join(format!("chelek-cut-test-{tag}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).expect("scratch");
    d
}

fn land(route: &str, dir: &Path, bytes: &[u8]) {
    match route {
        "seal" => chelek_seal::land::put_at(dir, FILE, bytes).expect("landed"),
        _ => chelek_store::atomic::write_atomic(&dir.join(FILE).to_string_lossy(), bytes).expect("landed"),
    }
}

fn whole(dir: &Path) -> bool {
    let b = std::fs::read(dir.join(FILE)).expect("there is always a file");
    b.len() == LEN && b.iter().all(|x| *x == b[0])
}

#[test]
fn the_one_that_is_killed() {
    if let (Some(at), Ok(route)) = (std::env::var_os(AT), std::env::var(ROUTE)) {
        for n in 0u8.. {
            land(&route, Path::new(&at), &vec![n % 7; LEN]);
        }
    }
}

#[test]
fn a_write_cut_short_by_a_kill_leaves_one_whole_file_on_both_routes() {
    for route in ["seal", "store"] {
        let d = scratch(route);
        land(route, &d, &vec![0; LEN]);
        for n in 0..24u64 {
            let mut c = Command::new(std::env::current_exe().expect("this test"));
            c.args(["the_one_that_is_killed", "--exact"]).env(AT, &d).env(ROUTE, route).stdout(Stdio::null());
            let mut c = chelek_os::spawn(&mut c).expect("started");
            std::thread::sleep(Duration::from_millis(20 + n * 3));
            c.kill().expect("killed");
            let _ = c.wait();
            assert!(whole(&d), "{route}: victim: one whose power fails while a charter is written, left with half of it");
        }
        let left: Vec<String> = std::fs::read_dir(&d).expect("dir").map(|e| e.expect("e").file_name().to_string_lossy().into_owned()).filter(|n| n != FILE).collect();
        assert!(left.iter().all(|n| chelek_store::atomic::is_temp(n)), "nothing but temporaries beside it: {left:?}");
        assert_eq!(chelek_store::atomic::sweep(&d.to_string_lossy()).expect("swept"), left.len());
        assert!(whole(&d));
        let _ = std::fs::remove_dir_all(&d);
    }
}

#[test]
fn every_step_of_a_write_leaves_the_old_file_or_the_new_one() {
    let (old, new) = (vec![1u8; LEN], vec![2u8; LEN]);
    let temp = || chelek_store::layout::tmp_file_name("0123456789abcdef");
    type Step = (&'static str, fn(&Path, &str, &[u8]), u8);
    let steps: [Step; 5] = [
        ("the temporary made, empty", |d, t, _| std::fs::write(d.join(t), b"").expect("laid"), 1),
        ("half of it written", |d, t, b| std::fs::write(d.join(t), &b[..b.len() / 2]).expect("laid"), 1),
        ("all of it written and synced", |d, t, b| std::fs::write(d.join(t), b).expect("laid"), 1),
        ("renamed, the folder not yet synced", |d, t, b| {
            std::fs::write(d.join(t), b).expect("laid");
            std::fs::rename(d.join(t), d.join(FILE)).expect("renamed");
        }, 2),
        ("renamed and synced", |d, _, b| land("seal", d, b), 2),
    ];
    for (what, lay, reads) in steps {
        let d = scratch("steps");
        land("seal", &d, &old);
        lay(&d, &temp(), &new);
        let names = chelek_store::atomic::entries(&d.to_string_lossy()).expect("listed");
        assert_eq!(names, [FILE], "{what}: a temporary is no file of the home");
        assert_eq!(std::fs::read(d.join(FILE)).expect("read"), vec![reads; LEN], "{what}");
        for route in ["store", "seal"] {
            land(route, &d, &new);
            assert_eq!(std::fs::read(d.join(FILE)).expect("read"), new, "{what}: written again after it, on {route}");
        }
        let _ = std::fs::remove_dir_all(&d);
    }
}

#[test]
fn a_disk_that_does_not_take_the_bytes_leaves_the_old_file() {
    let d = scratch("full");
    land("store", &d, b"old");
    for route in ["seal", "store"] {
        chelek_os::pretend_sync_fails_at(Some(d.clone()));
        let refused = match route {
            "seal" => chelek_seal::land::put_at(&d, FILE, b"new").is_err(),
            _ => chelek_store::atomic::write_atomic(&d.join(FILE).to_string_lossy(), b"new").is_err(),
        };
        chelek_os::pretend_sync_fails_at(None);
        assert!(refused, "{route}: victim: one told a file is kept when the disk did not take it");
        let now = std::fs::read(d.join(FILE)).expect("read");
        assert!(now == b"old" || now == b"new", "{route}: one of the two, whole");
        land("store", &d, b"old");
    }
    let _ = std::fs::remove_dir_all(&d);
}
