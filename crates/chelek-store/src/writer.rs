use std::path::{Path, PathBuf};
use std::sync::Mutex;

pub use chelek_seal::pen::{Grip, Holder, NoPen, Pen};

use crate::atomic;
use crate::fault::{Fault, R};

pub struct Home {
    root: PathBuf,
}

impl Home {
    pub fn of(data: &str) -> Home {
        let t = data.trim_end_matches('/');
        Home { root: PathBuf::from(if t.is_empty() { data } else { t }) }
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    pub fn dir(&self, s: Slot) -> PathBuf {
        match s {
            Slot::Settings => self.root.clone(),
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Slot {
    Settings,
}

pub fn put_at(dir: &Path, name: &str, bytes: &[u8]) -> R<()> {
    atomic::write_atomic(&dir.join(name).to_string_lossy(), bytes)
}

pub fn same_place(a: &Path, b: &Path) -> bool {
    chelek_os::same_folder(a, b)
}

pub fn fill_random(buf: &mut [u8]) -> R<()> {
    chelek_os::fill_random(buf).map_err(|e| crate::fault::classify(&e, chelek_os::ENTROPY_SOURCE))
}

pub mod hexfmt {
    pub fn encode(bytes: &[u8]) -> String {
        let mut s = String::with_capacity(2 + 2 * bytes.len());
        s.push_str("0x");
        for b in bytes {
            s.push_str(&format!("{b:02x}"));
        }
        s
    }
}

pub(crate) const NO_HOLDER: &str = "(锁档上没写是谁)";

pub(crate) fn other_machine_said(at: &str) -> String {
    format!("{at} 记的是另一台机器")
}

pub fn lock_now(file: &std::fs::File) -> bool {
    chelek_os::lock_now(file)
}


pub fn lock_wait(file: &std::fs::File) -> bool {
    chelek_os::lock_wait(file)
}

static MACHINE: Mutex<Option<PathBuf>> = Mutex::new(None);

pub fn machine_at(dir: Option<PathBuf>) {
    *MACHINE.lock().unwrap_or_else(|e| e.into_inner()) = dir;
}

pub fn machine_dir() -> R<PathBuf> {
    let d = match MACHINE.lock().unwrap_or_else(|e| e.into_inner()).clone() {
        Some(d) => d,
        None => dir_of_data(chelek_os::data_dir().ok())?,
    };
    clear_empty_claim(&d);
    Ok(d)
}

fn clear_empty_claim(dir: &std::path::Path) {
    let at = dir.join(crate::lock::MACHINE_FILE);
    if std::fs::symlink_metadata(&at).is_ok_and(|m| m.is_file() && m.len() == 0) {
        let _ = std::fs::remove_file(&at);
    }
}

fn dir_of_data(folder: Option<PathBuf>) -> R<PathBuf> {
    let folder = folder.ok_or_else(|| Fault::Machine("本机标没处放:系统没给出家目录".into()))?;
    match chelek_os::machine::of(&folder) {
        Ok((dir, _)) => Ok(dir),
        Err(chelek_os::machine::Unread::NoHome) => Err(Fault::Machine("本机标没处放:系统没给出家目录".into())),
        Err(chelek_os::machine::Unread::NotAbsolute(p)) => Err(Fault::Machine(format!("本机数据夹要写成完整的路径:{}={}", chelek_os::DATA_VAR, p.display()))),
        Err(chelek_os::machine::Unread::PointerShape(at)) => Err(Fault::Machine(format!("本机目录的指针不是一行路径:{}", at.display()))),
        Err(chelek_os::machine::Unread::Pointer(at, e)) => Err(Fault::Machine(format!("本机目录的指针读不出:{}:{e}", at.display()))),
    }
}

pub fn take(home: &Path, who: &str, now: u64) -> R<Pen> {
    Ok(Pen::take(home, &machine_dir()?, named(who)?, now)?)
}

pub fn take_over(home: &Path, who: &str, now: u64) -> R<Pen> {
    Ok(Pen::take_over(home, &machine_dir()?, named(who)?, now)?)
}

fn named(who: &str) -> R<&str> {
    if who.trim().is_empty() { Err(Fault::Name("写者标记不许空:单写者纪律要认得出是谁写的".into())) } else { Ok(who) }
}

pub fn home_of(path: &Path) -> Option<PathBuf> {
    path.ancestors().find(|a| a.file_name().is_some_and(|n| n == chelek_seal::envelope::SEATS[0]) && a.parent().and_then(Path::file_name).is_some_and(|n| chelek_seal::names::is_home_name(&n.to_string_lossy()))).map(Path::to_path_buf)
}

pub fn gate(home: &Path) -> R<()> {
    let Some(pen) = chelek_seal::pen::held_here(home) else {
        return Err(match chelek_seal::pen::look(home)? {
            Some(holder) => Fault::Locked { holder },
            None => Fault::Locked { holder: Holder { who: NO_PEN.into(), ..Holder::default() } },
        });
    };
    Ok(pen.still()?)
}

pub const NO_PEN: &str = "(这里没有取写者凭据)";

pub fn machine_gate(machine: &Path) -> R<()> {
    Ok(chelek_seal::pen::machine_writes(machine)?)
}

pub fn look(home: &Path) -> R<Option<Holder>> {
    Ok(chelek_seal::pen::look(home)?)
}

pub fn unwritten_by_others(home: &Path) -> R<()> {
    match chelek_seal::pen::look(home)? {
        Some(holder) => Err(Fault::Locked { holder }),
        None => Ok(()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    static TURN: Mutex<()> = Mutex::new(());

    fn home(tag: &str) -> (std::sync::MutexGuard<'static, ()>, PathBuf) {
        let g = TURN.lock().unwrap_or_else(|e| e.into_inner());
        let d = std::env::temp_dir().join(format!("chelek-lock-test-{tag}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        machine_at(Some(d.join("machine")));
        let at = d.join("machine").join("ab".repeat(20)).join("person");
        std::fs::create_dir_all(&at).expect("scratch");
        (g, at)
    }

    #[cfg(unix)]
    #[test]
    fn a_lock_let_go_while_children_start_is_taken_again_as_a_writer() {
        let (_t, d) = home("children");
        let stop = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
        let starters: Vec<_> = (0..4)
            .map(|_| {
                let stop = stop.clone();
                let me = std::env::current_exe().expect("this test binary");
                std::thread::spawn(move || {
                    let mut n = 0usize;
                    while !stop.load(std::sync::atomic::Ordering::SeqCst) {
                        if let Ok(mut c) = chelek_os::spawn(std::process::Command::new(&me).arg("--list").stdin(std::process::Stdio::null()).stdout(std::process::Stdio::null())) {
                            let _ = c.wait();
                            n += 1;
                        }
                    }
                    n
                })
            })
            .collect();
        let refused = (0..1000).filter(|_| take(&d, "w", 1).is_err()).count();
        stop.store(true, std::sync::atomic::Ordering::SeqCst);
        let started: usize = starters.into_iter().map(|h| h.join().expect("a starter")).sum();
        assert!(started > 0, "children were started meanwhile");
        assert_eq!(refused, 0, "never a reader of its own home");
    }

    #[test]
    fn a_stale_lock_file_decides_nothing_and_a_write_needs_the_pen() {
        let (_t, d) = home("stale");
        std::fs::create_dir_all(d.join("settings")).expect("laid");
        std::fs::write(d.join("settings/.lock"), format!("{{\"pid\":1,\"since\":1,\"v\":\"{}\",\"writer\":\"gone\"}}", crate::seam::V_LOCK)).expect("a stale lock file");
        assert_eq!(gate(&d), Err(Fault::Locked { holder: Holder { who: NO_PEN.into(), ..Holder::default() } }), "nobody writes there, and neither does one who took nothing");
        let pen = take(&d, "w", 9).expect("the writer writes");
        gate(&d).expect("held here");
        assert_eq!(home_of(&d.join("store/companies/x/record.company")), Some(d.clone()));
        assert_eq!(home_of(&d.parent().expect("above").join("settings.json")), None, "a machine file is in no identity's home");
        assert_eq!(take(&d, " ", 9).err().map(|f| f.name()), Some("E_STORE_NAME"));
        drop(pen);
        assert!(gate(&d).is_err());
    }

    #[test]
    fn another_machines_mark_on_the_data_root_bars_the_machine_files() {
        let (_t, d) = home("root");
        let machine = machine_dir().expect("the machine's");
        machine_gate(&machine).expect("this machine's own");
        let other = "0123456789abcdef0123456789abcdef";
        std::fs::write(machine.join(crate::lock::MARK_FILE), format!("{other}\n")).expect("another machine's mark");
        let e = machine_gate(&machine).expect_err("barred");
        assert_eq!(e.name(), "E_STORE_OTHER_MACHINE");
        assert!(e.detail().contains(other), "{}", e.detail());
        take(&d, "w", 9).expect("the identity's own home bears its own mark");
        chelek_seal::pen::machine_taken_over(&machine).expect("taken over");
        machine_gate(&machine).expect("written here now");
    }

    #[test]
    fn no_home_is_nowhere_to_keep_the_mark() {
        assert_eq!(dir_of_data(None).err().expect("refused").name(), "E_STORE_MACHINE");
    }
}
