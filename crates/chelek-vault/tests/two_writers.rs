use std::io::{BufRead, BufReader};
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};

use chelek_vault::accounts;
use chelek_vault::onboard::{first, Landing};
use chelek_vault::session::Session;
use chelek_vault::vault::Source;

const PIN: &str = "48261537";
const NOW: u64 = 1_700_000_000;

struct Bench {
    data: String,
    pass: PathBuf,
}

impl Bench {
    fn cks(&self, verb: &str, more: &[&str]) -> Command {
        let mut c = Command::new(env!("CARGO_BIN_EXE_cks"));
        c.arg(verb).args(["--data", &self.data, "--passcode-file", &self.pass.display().to_string()]).args(more).env("HOME", std::env::temp_dir());
        c
    }

    fn says(&self, verb: &str, more: &[&str]) -> (Option<i32>, String) {
        let o = self.cks(verb, more).output().expect("started");
        (o.status.code(), String::from_utf8_lossy(&o.stdout).to_string())
    }

    fn put(&self, who: &str, id: &str) -> (Option<i32>, String) {
        self.says("put", &["--writer", "command line", "--now", "1700000001", "--address", who, "--kind", "draft", "--id", id])
    }

    fn holds(&self, who: &str) -> Child {
        let mut c = self.cks("hold", &["--writer", "window", "--now", "1700000001", "--address", who]).stdin(Stdio::piped()).stderr(Stdio::piped()).stdout(Stdio::null()).spawn().expect("started");
        let mut line = String::new();
        BufReader::new(c.stderr.take().expect("piped")).read_line(&mut line).expect("it says it holds");
        assert!(line.contains("\"held\":true"), "{line}");
        c
    }
}

#[test]
fn two_real_processes_never_write_one_identity_at_once_and_each_says_who_does() {
    let dir = std::env::temp_dir().join(format!("chelek-two-writers-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(dir.join("data")).expect("scratch");
    let b = Bench { data: dir.join("data").display().to_string(), pass: dir.join("pass") };
    std::fs::write(&b.pass, format!("{PIN}\n")).expect("the passcode of the bench");
    #[cfg(unix)]
    std::fs::set_permissions(&b.pass, std::os::unix::fs::PermissionsExt::from_mode(0o600)).expect("its owner's alone");
    chelek_vault::records::bind(&b.data).expect("bound");
    let me = first(&b.data, "one", Source::Fresh, PIN, &Landing::FACTORY, &[], NOW).expect("the first").address;
    let mut s = Session::locked(&b.data);
    s.unlock(PIN).expect("opens");
    let other = accounts::add(&s, "two", true, Source::Fresh, &[]).expect("the second").address;
    let backup = chelek_vault::backup::export(&dir.join("backup"), "backup-pass", NOW).expect("a backup").path;

    let plain = Command::new(env!("CARGO_BIN_EXE_cks")).args(["settings-get", "--data", &b.data, "--passcode", PIN]).output().expect("started");
    assert_eq!(plain.status.code(), Some(2), "victim: one whose passcode every program on the computer reads off the process list");
    let mut held = b.holds(&me);
    let pid = held.id().to_string();
    let (code, said) = b.put(&me, "a");
    assert!(code == Some(4) && said.contains("E_STORE_LOCKED") && said.contains("window") && said.contains(&pid), "victim: one with a window and a command line on one identity, each writing over the other: {code:?} {said}");
    let (code, said) = b.put(&other, "b");
    assert_eq!(code, Some(0), "victim: one with two identities open in two windows, the second told the first is writing: {said}");
    let (code, said) = b.says("settings-put", &["--writer", "command line", "--now", "1700000001", "--ready"]);
    assert_eq!(code, Some(0), "this computer's settings are changed one cell at a time under the machine's lock: {said}");
    let (_, said) = b.says("lock-status", &["--address", &me]);
    assert!(said.contains("\"held\":true") && said.contains(&pid) && said.contains("window"), "{said}");
    assert_eq!(accounts::switch(&b.data, &me).unwrap_err().name(), "E_STORE_LOCKED", "not switched to while it is written elsewhere");
    assert_eq!(accounts::who(&b.data).expect("still"), other);
    let no = chelek_vault::restore::from_backup(&mut s, PIN, &backup.display().to_string(), "backup-pass").map(|_| ()).unwrap_err();
    assert_eq!(no.name(), "E_STORE_LOCKED", "victim: one whose data is replaced under a window that goes on writing: {no:?}");
    assert_eq!(accounts::set_primary(&mut s, &other, PIN).unwrap_err().name(), "E_STORE_LOCKED", "nor sealed anew");
    held.kill().expect("killed");
    let _ = held.wait();
    assert_eq!(b.put(&me, "a").0, Some(0), "a writer that died holds nothing");
    accounts::switch(&b.data, &me).expect("switched now");

    let home = chelek_vault::records::home_of(&me).expect("its home");
    let mark = home.join("settings").join(chelek_seal::writer::MARK_FILE);
    let own = std::fs::read(&mark).expect("this computer's mark");
    std::fs::write(&mark, format!("{}\n", "ab".repeat(16))).expect("written by another device");
    let (code, said) = b.put(&me, "c");
    assert!(code == Some(1) && said.contains("E_STORE_OTHER_MACHINE"), "{said}");
    assert_eq!(b.says("get", &["--address", &me, "--box", "proposals", "--id", "a"]).0, Some(0), "read all the same");
    assert_eq!(b.says("take-over", &["--address", &me, "--writer", "command line", "--now", "1700000002"]).0, Some(0));
    assert_eq!(std::fs::read(&mark).expect("the mark"), own);
    assert_eq!(b.put(&me, "c").0, Some(0));

    let root = std::path::Path::new(&b.data).join(chelek_seal::writer::MARK_FILE);
    std::fs::write(&root, format!("{}\n", "cd".repeat(16))).expect("the whole folder is another device's");
    let (code, said) = b.says("settings-put", &["--writer", "command line", "--now", "1700000003"]);
    assert!(code == Some(1) && said.contains("E_STORE_OTHER_MACHINE"), "{said}");
    let _ = std::fs::remove_dir_all(&dir);
}
