use std::cell::RefCell;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, Weak};

use chelek::json::{self, Value};

use crate::envelope::SETTINGS_DIR;
use crate::trouble::Trouble;
use crate::writer::{self, Mark, Took};

pub const LOCK_FORM: &str = "chelek.store.lock/1";

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Holder {
    pub pid: Option<u32>,
    pub who: String,
    pub since: Option<u64>,
}

impl Holder {
    fn of(text: &str) -> Holder {
        let v = json::parse(text.trim().as_bytes()).ok().filter(|v| v.member("v").and_then(|x| x.as_str()) == Some(LOCK_FORM));
        let n = |k: &str| match v.as_ref().and_then(|v| v.member(k)) {
            Some(Value::Int(n)) => Some(*n),
            _ => None,
        };
        match &v {
            Some(v) => Holder { pid: n("pid").and_then(|p| u32::try_from(p).ok()), who: v.member("writer").and_then(|x| x.as_str()).unwrap_or_default().to_string(), since: n("since") },
            None => Holder { pid: text.trim().strip_prefix("pid ").and_then(|p| p.parse().ok()), ..Holder::default() },
        }
    }

    fn words(who: &str, now: u64) -> Vec<u8> {
        json::canon_bytes(&Value::Obj(vec![
            ("pid".into(), Value::Int(u64::from(std::process::id()))),
            ("since".into(), Value::Int(now)),
            ("v".into(), Value::Str(LOCK_FORM.into())),
            ("writer".into(), Value::Str(who.to_string())),
        ]))
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum NoPen {
    Held(Holder),
    OtherMachine(String),
    MarkUnread(Trouble),
    Io(Trouble),
}

impl From<Trouble> for NoPen {
    fn from(t: Trouble) -> NoPen {
        NoPen::Io(t)
    }
}

struct Inner {
    home: PathBuf,
    machine: PathBuf,
    held: chelek_os::LockFile,
    barred: Mutex<Option<NoPen>>,
}

#[derive(Clone)]
pub struct Pen(Arc<Inner>);

static HELD: Mutex<Vec<(PathBuf, Weak<Inner>)>> = Mutex::new(Vec::new());

fn place(home: &Path) -> PathBuf {
    std::fs::canonicalize(home).unwrap_or_else(|_| home.to_path_buf())
}

fn room(home: &Path) -> PathBuf {
    home.join(SETTINGS_DIR)
}

fn alive(all: &[(PathBuf, Weak<Inner>)], home: &Path) -> Option<Pen> {
    let p = place(home);
    all.iter().find(|(k, _)| *k == p).and_then(|(_, w)| w.upgrade()).map(Pen)
}

pub fn held_here(home: &Path) -> Option<Pen> {
    alive(&HELD.lock().unwrap_or_else(|e| e.into_inner()), home)
}

fn marked(room: &Path, machine: &Path) -> Result<(), NoPen> {
    match writer::mark_read(room) {
        Mark::Machine(m) if m == writer::this_machine(machine)? => Ok(()),
        Mark::Machine(m) => Err(NoPen::OtherMachine(m)),
        Mark::None => Ok(writer::write_mark(room, machine)?),
        Mark::Unread(t) => Err(NoPen::MarkUnread(t)),
    }
}

pub fn machine_writes(machine: &Path) -> Result<(), NoPen> {
    marked(machine, machine)
}

pub fn machine_taken_over(machine: &Path) -> Result<(), NoPen> {
    Ok(writer::write_mark(machine, machine)?)
}

impl Pen {
    pub fn take(home: &Path, machine: &Path, who: &str, now: u64) -> Result<Pen, NoPen> {
        Pen::asked(home, machine, who, now, false)
    }

    pub fn take_over(home: &Path, machine: &Path, who: &str, now: u64) -> Result<Pen, NoPen> {
        Pen::asked(home, machine, who, now, true)
    }

    fn asked(home: &Path, machine: &Path, who: &str, now: u64, over: bool) -> Result<Pen, NoPen> {
        let mut all = HELD.lock().unwrap_or_else(|e| e.into_inner());
        let room = room(home);
        if let Some(pen) = alive(&all, home) {
            if over {
                writer::write_mark(&room, machine)?;
                *pen.0.barred.lock().unwrap_or_else(|e| e.into_inner()) = None;
            }
            pen.still()?;
            return Ok(pen);
        }
        if !room.is_dir() {
            std::fs::create_dir(&room).or_else(|e| if room.is_dir() { Ok(()) } else { Err(e) }).map_err(|e| Trouble::io(&e, &room.display().to_string()))?;
        }
        let writer::Taken { held, took } = writer::take(&room, machine)?;
        match took {
            Took::Writer => {}
            Took::Busy { holder } => return Err(NoPen::Held(Holder::of(&holder))),
            Took::OtherMachine | Took::Unread(_) if over => writer::write_mark(&room, machine)?,
            Took::OtherMachine | Took::Unread(_) => {
                return Err(marked(&room, machine).err().unwrap_or_else(|| NoPen::OtherMachine(String::new())));
            }
        }
        say_on(held.file(), &Holder::words(who, now));
        sweep(home);
        let inner = Arc::new(Inner { home: place(home), machine: machine.to_path_buf(), held, barred: Mutex::new(None) });
        all.retain(|(_, w)| w.strong_count() > 0);
        all.push((inner.home.clone(), Arc::downgrade(&inner)));
        Ok(Pen(inner))
    }

    pub fn home(&self) -> &Path {
        &self.0.home
    }

    pub fn is_for(&self, home: &Path) -> bool {
        self.0.home == place(home)
    }

    pub fn still(&self) -> Result<(), NoPen> {
        let mut barred = self.0.barred.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(b) = barred.as_ref() {
            return Err(b.clone());
        }
        marked(&room(&self.0.home), &self.0.machine).inspect_err(|e| *barred = Some(e.clone()))
    }
}

impl std::fmt::Debug for Pen {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Pen").field("home", &self.0.home).field("held", &self.0.held.file()).finish()
    }
}

fn say_on(mut f: &std::fs::File, bytes: &[u8]) {
    use std::io::{Seek, Write};
    let _ = f.set_len(0).and_then(|()| f.rewind()).and_then(|()| f.write_all(bytes)).and_then(|()| f.flush());
}

fn sweep(dir: &Path) {
    let Ok(list) = std::fs::read_dir(dir) else { return };
    for e in list.flatten() {
        match e.file_type() {
            Ok(k) if k.is_dir() => sweep(&e.path()),
            Ok(k) if k.is_file() && chelek_glue::layout::tmp_shaped(&e.file_name().to_string_lossy()) => {
                let _ = std::fs::remove_file(e.path());
            }
            _ => {}
        }
    }
}

pub fn look(home: &Path) -> Result<Option<Holder>, Trouble> {
    if held_here(home).is_some() {
        return Ok(None);
    }
    let at = writer::lock_path(&room(home));
    let file = match chelek_os::LockFile::open(chelek_os::Options::new().read(true), &at) {
        Ok(f) => f,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound || e.kind() == std::io::ErrorKind::NotADirectory => return Ok(None),
        Err(e) => return Err(Trouble::io(&e, &at.display().to_string())),
    };
    if chelek_os::lock_now(file.file()) {
        return Ok(None);
    }
    Ok(Some(Holder::of(&std::fs::read_to_string(&at).unwrap_or_default())))
}

pub fn mark_of(home: &Path, machine: &Path) -> Result<(), NoPen> {
    match writer::mark_read(&room(home)) {
        Mark::None => Ok(()),
        Mark::Machine(m) if m == writer::this_machine(machine)? => Ok(()),
        Mark::Machine(m) => Err(NoPen::OtherMachine(m)),
        Mark::Unread(t) => Err(NoPen::MarkUnread(t)),
    }
}

pub struct Grip {
    pen: RefCell<Option<Pen>>,
    home: PathBuf,
    machine: PathBuf,
    who: String,
    keeps: bool,
}

impl Grip {
    pub fn whole(pen: Pen) -> Grip {
        Grip::of(pen, String::new(), true)
    }

    pub fn turns(pen: Pen, who: &str) -> Grip {
        Grip::of(pen, who.to_string(), false)
    }

    fn of(pen: Pen, who: String, keeps: bool) -> Grip {
        let (home, machine) = (pen.0.home.clone(), pen.0.machine.clone());
        Grip { pen: RefCell::new(Some(pen)), home, machine, who, keeps }
    }

    pub fn rest(&self) {
        if !self.keeps {
            *self.pen.borrow_mut() = None;
        }
    }

    pub fn pen(&self, now: u64) -> Result<Pen, NoPen> {
        let mut at = self.pen.borrow_mut();
        let pen = match at.take() {
            Some(p) => p,
            None => Pen::take(&self.home, &self.machine, &self.who, now)?,
        };
        *at = Some(pen.clone());
        pen.still()?;
        Ok(pen)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dirs(name: &str) -> (PathBuf, PathBuf) {
        let d = std::env::temp_dir().join(format!("chelek-seal-pen-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(d.join("machine")).expect("machine");
        for h in ["home", "other"] {
            std::fs::create_dir_all(d.join(h)).expect("the identity's folder");
        }
        (d.join("home"), d.join("machine"))
    }

    #[test]
    fn two_identities_of_one_machine_are_written_at_once_and_one_identity_by_one() {
        let (home, machine) = dirs("one");
        let other = home.with_file_name("other");
        let a = Pen::take(&home, &machine, "window", 7).expect("the first writer");
        let b = Pen::take(&other, &machine, "window", 7).expect("victim: one with two windows on two identities, the second told the first is writing");
        assert!(a.is_for(&home) && !a.is_for(&other) && b.is_for(&other));
        let again = Pen::take(&home, &machine, "window", 8).expect("the same process again");
        drop(a);
        assert!(held_here(&home).is_some(), "still held by the one that took it again");
        let text = std::fs::read_to_string(writer::lock_path(&room(&home))).expect("the lock file");
        assert_eq!(Holder::of(&text), Holder { pid: Some(std::process::id()), who: "window".into(), since: Some(7) });
        drop(again);
        assert!(held_here(&home).is_none());
    }

    #[test]
    fn a_lock_held_elsewhere_says_which_process_and_its_name() {
        let (home, machine) = dirs("busy");
        drop(Pen::take(&home, &machine, "window", 7).expect("laid"));
        let at = writer::lock_path(&room(&home));
        let other = chelek_os::LockFile::open(chelek_os::Options::new().read(true).write(true), &at).expect("another descriptor");
        assert!(chelek_os::lock_now(other.file()));
        say_on(other.file(), &Holder::words("command line", 9));
        let want = Holder { pid: Some(std::process::id()), who: "command line".into(), since: Some(9) };
        assert_eq!(Pen::take(&home, &machine, "window", 10).err(), Some(NoPen::Held(want.clone())), "victim: one told the data is in use and not by what");
        assert_eq!(look(&home).expect("looked"), Some(want));
        say_on(other.file(), b"pid 41");
        assert_eq!(look(&home).expect("looked"), Some(Holder { pid: Some(41), ..Holder::default() }), "a lock just taken, its words not yet written");
        drop(other);
        assert_eq!(look(&home).expect("looked"), None);
        assert_eq!(look(&home.with_file_name("never")).expect("looked"), None);
    }

    #[test]
    fn a_home_taken_over_elsewhere_is_read_only_from_the_next_write_on() {
        let (home, machine) = dirs("still");
        let pen = Pen::take(&home, &machine, "window", 7).expect("taken");
        pen.still().expect("this machine's");
        let other = "ab".repeat(16);
        std::fs::write(writer::mark_path(&room(&home)), format!("{other}\n")).expect("another machine takes over");
        assert_eq!(pen.still(), Err(NoPen::OtherMachine(other.clone())), "victim: one whose window writes on after another device took the data over");
        std::fs::write(writer::mark_path(&room(&home)), format!("{}\n", writer::this_machine(&machine).expect("me"))).expect("laid back");
        assert_eq!(pen.still(), Err(NoPen::OtherMachine(other)), "read-only stays until the person takes it over here");
        let over = Pen::take_over(&home, &machine, "window", 9).expect("taken over by the person");
        over.still().expect("written here again");
    }

    #[test]
    fn another_machines_mark_and_one_that_does_not_read_bar_and_are_taken_over_by_hand() {
        let (home, machine) = dirs("mark");
        std::fs::create_dir_all(room(&home)).expect("laid");
        for (text, other) in [(format!("{}\n", "cd".repeat(16)), true), ("not a mark".into(), false)] {
            std::fs::write(writer::mark_path(&room(&home)), &text).expect("laid");
            let no = Pen::take(&home, &machine, "window", 7).expect_err("barred");
            assert_eq!(matches!(no, NoPen::OtherMachine(_)), other, "{no:?}");
            assert_eq!(matches!(no, NoPen::MarkUnread(_)), !other, "{no:?}");
            assert_eq!(std::fs::read_to_string(writer::mark_path(&room(&home))).expect("mark"), text, "left as it is");
            assert_eq!(mark_of(&home, &machine), Err(no));
            drop(Pen::take_over(&home, &machine, "window", 8).expect("taken over"));
            Pen::take(&home, &machine, "window", 9).expect("written here now");
        }
    }

    #[test]
    fn a_new_writer_clears_the_halves_left_in_its_own_home_and_no_other() {
        let (home, machine) = dirs("sweep");
        let other = home.with_file_name("other");
        let mut left = Vec::new();
        for h in [&home, &other] {
            let deep = h.join("store").join("companies").join("ab");
            std::fs::create_dir_all(&deep).expect("laid");
            let half = deep.join(crate::land::tmp_name().expect("a name"));
            std::fs::write(&half, b"half").expect("laid");
            std::fs::write(deep.join("record.company"), b"whole").expect("laid");
            left.push((half, deep.join("record.company")));
        }
        let _pen = Pen::take(&home, &machine, "window", 7).expect("taken");
        assert!(!left[0].0.exists() && left[0].1.exists());
        assert!(left[1].0.exists(), "victim: one whose other window was half way through a write there");
    }

    #[test]
    fn a_turn_is_let_go_while_waiting_and_taken_again_to_write() {
        let (home, machine) = dirs("turns");
        let grip = Grip::turns(Pen::take(&home, &machine, "command line", 7).expect("taken"), "command line");
        grip.rest();
        assert!(held_here(&home).is_none(), "victim: one whose other window is read-only for the whole wait of a transaction");
        let at = writer::lock_path(&room(&home));
        let other = chelek_os::LockFile::open(chelek_os::Options::new().read(true).write(true), &at).expect("another descriptor");
        assert!(chelek_os::lock_now(other.file()));
        assert!(matches!(grip.pen(8), Err(NoPen::Held(_))));
        drop(other);
        grip.pen(9).expect("free again");
        assert!(held_here(&home).is_some());
        let whole = Grip::whole(grip.pen(9).expect("the pen"));
        drop(grip);
        whole.rest();
        assert!(held_here(&home).is_some(), "a window keeps it");
    }
}
