use std::path::{Path, PathBuf};

use chelek_seal::envelope::{self, Doc, Expect, Ident, Owner};
use chelek_seal::keybox::LocalKey;
use chelek_seal::pen::{Holder, NoPen, Pen};
use chelek_seal::rooms;

use crate::fault::{Fault, R};

pub const DIR: &str = "checked";
pub const LOGS: &str = "logs.json";

pub fn logs_file(part: &str) -> String {
    format!("logs-{part}.json")
}

pub fn logs_part(file: &str) -> Option<&str> {
    file.strip_prefix("logs-")?.strip_suffix(".json")
}

pub fn is_logs(file: &str) -> bool {
    file == LOGS || logs_part(file).is_some_and(|p| !p.is_empty() && p.bytes().all(|b| b.is_ascii_alphanumeric()))
}

pub trait FailSaid {
    fn said(&self) -> String;
    fn locked(&self) -> bool {
        false
    }
}

impl FailSaid for chelek_seal::Trouble {
    fn said(&self) -> String {
        format!("{:?} {}", self.code, self.tail)
    }
    fn locked(&self) -> bool {
        self.code == chelek_seal::Code::Locked
    }
}

pub fn unkept_of<F: FailSaid>(f: &F) -> zikaron_anchor::settled::Unkept {
    if f.locked() { zikaron_anchor::settled::Unkept::Locked } else { zikaron_anchor::settled::Unkept::Said(f.said()) }
}

impl FailSaid for () {
    fn said(&self) -> String {
        String::new()
    }
}

pub trait Room: Send + Sync {
    type Fail: FailSaid;
    fn read(&self, file: &str) -> Option<Vec<u8>>;
    fn put(&self, file: &str, plain: &[u8]) -> Result<(), Self::Fail>;
    fn hold(&self, _file: &str) -> Option<chelek_os::LockFile> {
        None
    }
    fn public(&self) -> bool {
        false
    }
    fn files(&self) -> Vec<String> {
        Vec::new()
    }
    fn remove(&self, file: &str) {
        let _ = file;
    }
}

pub fn files_in(dir: &Path) -> Vec<String> {
    std::fs::read_dir(dir).into_iter().flatten().flatten().filter(|e| e.file_type().is_ok_and(|t| t.is_file())).map(|e| e.file_name().to_string_lossy().into_owned()).collect()
}

pub fn forget_logs_in(dir: &Path) -> std::io::Result<bool> {
    let mut had = false;
    for file in files_in(dir).into_iter().filter(|f| is_logs(f)) {
        match std::fs::remove_file(dir.join(&file)) {
            Ok(()) => had = true,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
            Err(e) => return Err(e),
        }
    }
    Ok(had)
}

pub fn hold_at(dir: &Path, file: &str) -> Option<chelek_os::LockFile> {
    std::fs::create_dir_all(dir).ok()?;
    let l = chelek_os::LockFile::open(chelek_os::owner_only(chelek_os::Options::new().read(true).write(true).create(true)), &dir.join(format!("{file}.lock"))).ok()?;
    chelek_os::lock_wait(l.file()).then_some(l)
}

pub fn rel(file: &str) -> String {
    format!("{DIR}/{file}")
}

pub struct Sealed(pub PathBuf);

impl Room for Sealed {
    type Fail = chelek_seal::Trouble;

    fn read(&self, file: &str) -> Option<Vec<u8>> {
        let raw = std::fs::read(self.0.join(DIR).join(file)).ok()?;
        let key = chelek_seal::keybox::local_key().ok()?;
        let names = chelek_seal::keybox::name_key().ok();
        let ex = Expect { owner: Some(Owner::Machine), doc: Doc::Checked, rel: Some(rel(file)) };
        envelope::open_with(&key, &ex, &raw, &rel(file), names.as_ref()).ok()
    }

    fn put(&self, file: &str, plain: &[u8]) -> Result<(), chelek_seal::Trouble> {
        let key = chelek_seal::keybox::local_key()?;
        let id = Ident { owner: Owner::Machine, doc: Doc::Checked, logical: rel(file) };
        let sealed = envelope::seal_checked(&key, &id, plain)?;
        chelek_seal::land::put_at(&self.0.join(DIR), file, &sealed)
    }

    fn hold(&self, file: &str) -> Option<chelek_os::LockFile> {
        hold_at(&self.0.join(DIR), file)
    }

    fn files(&self) -> Vec<String> {
        files_in(&self.0.join(DIR))
    }

    fn remove(&self, file: &str) {
        let _ = std::fs::remove_file(self.0.join(DIR).join(file));
    }
}

pub const PLAIN_DIR: &str = "cli-read";

pub struct Plain(pub PathBuf);

impl Plain {
    pub fn dir(&self) -> PathBuf {
        self.0.join(PLAIN_DIR)
    }
}

impl Room for Plain {
    type Fail = chelek_seal::Trouble;

    fn read(&self, file: &str) -> Option<Vec<u8>> {
        std::fs::read(self.dir().join(file)).ok()
    }

    fn put(&self, file: &str, plain: &[u8]) -> Result<(), chelek_seal::Trouble> {
        chelek_seal::land::put_at(&self.dir(), file, plain)
    }

    fn hold(&self, file: &str) -> Option<chelek_os::LockFile> {
        hold_at(&self.dir(), file)
    }

    fn public(&self) -> bool {
        true
    }

    fn files(&self) -> Vec<String> {
        files_in(&self.dir())
    }

    fn remove(&self, file: &str) {
        let _ = std::fs::remove_file(self.dir().join(file));
    }
}

impl Sealed {
    pub fn machine(&self) -> &Path {
        &self.0
    }
}

pub struct Logs<R: Room>(pub R);

impl<R: Room> zikaron_anchor::settled::Keep for Logs<R> {
    fn load(&self, part: &str) -> Option<Vec<u8>> {
        self.0.read(&logs_file(part))
    }

    fn save(&self, part: &str, plain: &[u8]) -> Result<(), zikaron_anchor::settled::Unkept> {
        self.0.put(&logs_file(part), plain).map_err(|f| unkept_of(&f))?;
        self.0.remove(LOGS);
        Ok(())
    }

    fn parts(&self) -> Vec<String> {
        self.0.files().iter().filter_map(|f| logs_part(f).map(str::to_string)).collect()
    }

    fn hold(&self) -> Option<Box<dyn std::any::Any>> {
        self.0.hold(LOGS).map(|l| Box::new(l) as Box<dyn std::any::Any>)
    }

    fn public(&self) -> bool {
        self.0.public()
    }
}

pub const SETTLED_FORM: &str = "zikaron.settled-logs/2";
pub const SENT_DIR: &str = "cli-sent";
pub const SENT_INFO: &str = "zikaron cli-sent/1";
pub const SENT_TEMP: &str = ".zks-tmp-";

#[derive(Clone)]
pub struct Shelf {
    home: PathBuf,
    owner: Owner,
    key: std::sync::Arc<LocalKey>,
}

pub const HELD: &str = rooms::SHELF_TURN;

impl Shelf {
    pub fn of(home: &Path, owner: Owner, key: LocalKey) -> Shelf {
        Shelf { home: home.to_path_buf(), owner, key: std::sync::Arc::new(key) }
    }

    pub fn dir(&self) -> PathBuf {
        self.home.join(chelek_seal::envelope::STORE_DIR)
    }

    pub fn home(&self) -> &Path {
        &self.home
    }

    pub fn read(&self, doc: Doc, name: &str) -> R<Option<Vec<u8>>> {
        let bytes = match std::fs::read(self.home.join(rooms::store_rel(name))) {
            Ok(b) => b,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
            Err(e) => return Err(unkept(name, &e.to_string())),
        };
        let ex = Expect { owner: Some(self.owner.clone()), doc, rel: Some(placed(name)) };
        envelope::open_with(&self.key, &ex, &bytes, name, None).map(Some).map_err(|t| unkept(name, &t.said()))
    }

    pub fn change<T>(&self, pen: &Pen, doc: Doc, name: &str, edit: impl FnOnce(Option<Vec<u8>>) -> R<(Vec<u8>, T)>) -> R<T> {
        if !pen.is_for(&self.home) {
            return Err(Fault::Usage("shelf 写者凭据是另一处身份夹的".into()));
        }
        pen.still().map_err(|e| no_pen(&e))?;
        let dir = self.dir();
        std::fs::create_dir_all(&dir).map_err(|e| unkept(name, &e.to_string()))?;
        let at = dir.join(HELD);
        let held = chelek_os::LockFile::open(chelek_os::owner_only(chelek_os::Options::new().read(true).write(true).create(true)), &at).map_err(|e| unkept(HELD, &e.to_string()))?;
        if !chelek_os::lock_wait(held.file()) {
            return Err(unkept(HELD, "the lock was not taken"));
        }
        let (plain, out) = edit(self.read(doc, name)?)?;
        let id = Ident { owner: self.owner.clone(), doc, logical: placed(name) };
        let sealed = envelope::seal_checked(&self.key, &id, &plain).map_err(|t| unkept(name, &t.said()))?;
        chelek_seal::land::put_at(&dir, name, &sealed).map_err(|t| unkept(name, &t.said()))?;
        Ok(out)
    }
}

fn placed(name: &str) -> String {
    rooms::store_rel(name)
}

pub const UNKEPT: &str = "unkept ";

pub fn no_pen(n: &NoPen) -> Fault {
    use crate::said::{PEN_ELSEWHERE, PEN_HELD, PEN_UNREAD};
    Fault::Unread(match n {
        NoPen::Held(Holder { pid, who, .. }) => format!("{PEN_HELD} {} {who}", pid.map_or("-".to_string(), |p| p.to_string())),
        NoPen::OtherMachine(mark) => format!("{PEN_ELSEWHERE} {mark}"),
        NoPen::MarkUnread(t) => format!("{PEN_UNREAD} {}", t.tail),
        NoPen::Io(t) => format!("{UNKEPT}{}", t.tail),
    })
}

fn unkept(name: &str, why: &str) -> Fault {
    Fault::Unread(format!("{UNKEPT}{name}: {why}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_the_chain_reader_writes_on_this_disk_has_the_names_the_register_lists() {
        assert_eq!((SETTLED_FORM, SENT_DIR, SENT_INFO), (zikaron_anchor::settled::FORM, zikaron_send::sent::DIR, zikaron_send::sent::SEAL_INFO));
    }

    #[test]
    fn a_part_the_room_cannot_write_is_said_with_why() {
        struct ReadOnly;
        impl Room for ReadOnly {
            type Fail = chelek_seal::Trouble;
            fn read(&self, _file: &str) -> Option<Vec<u8>> {
                None
            }
            fn put(&self, file: &str, _plain: &[u8]) -> Result<(), chelek_seal::Trouble> {
                Err(chelek_seal::Trouble::io(&std::io::Error::from(std::io::ErrorKind::PermissionDenied), file))
            }
        }
        let said = zikaron_anchor::settled::Keep::save(&Logs(ReadOnly), "notes", b"x").expect_err("not written");
        assert!(matches!(&said, zikaron_anchor::settled::Unkept::Said(w) if !w.is_empty()), "why it was not written: {said:?}");
    }

    #[test]
    fn a_part_not_written_for_the_store_locked_is_told_apart() {
        struct Locked;
        impl Room for Locked {
            type Fail = chelek_seal::Trouble;
            fn read(&self, _file: &str) -> Option<Vec<u8>> {
                None
            }
            fn put(&self, _file: &str, _plain: &[u8]) -> Result<(), chelek_seal::Trouble> {
                Err(chelek_seal::Trouble::new(chelek_seal::Code::Locked, String::new()))
            }
        }
        let got = zikaron_anchor::settled::Keep::save(&Logs(Locked), "notes", b"x");
        assert_eq!(got, Err(zikaron_anchor::settled::Unkept::Locked));
    }
}
