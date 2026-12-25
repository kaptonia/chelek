use std::path::Path;

use chelek_seal::envelope::{self as env, Doc, Expect, Ident, Owner};
use chelek_seal::keybox::LocalKey;

use crate::atomic;
use crate::fault::{Fault, R};
use crate::writer::Holder;
use crate::seam;
use crate::settings::Global;

pub const LOCK: &str = "cells.lock";

pub fn read(machine: &Path, doc: Doc, name: &str, key: &LocalKey) -> R<Option<Vec<u8>>> {
    let at = seam::under(&machine.to_string_lossy(), name);
    let bytes = match atomic::read_file(&at) {
        Ok(b) => b,
        Err(Fault::Missing(_)) => return Ok(None),
        Err(e) => return Err(e),
    };
    let ex = Expect { owner: Some(Owner::Machine), doc, rel: Some(name.to_string()) };
    Ok(Some(env::open_with(key, &ex, &bytes, &at, None)?))
}

thread_local! {
    static HELD: std::cell::RefCell<Vec<(std::path::PathBuf, usize)>> = const { std::cell::RefCell::new(Vec::new()) };
}

pub struct Turn {
    dir: std::path::PathBuf,
    _held: Option<chelek_os::LockFile>,
}

impl Drop for Turn {
    fn drop(&mut self) {
        HELD.with_borrow_mut(|h| {
            if let Some(i) = h.iter().position(|(d, _)| *d == self.dir) {
                h[i].1 -= 1;
                if h[i].1 == 0 {
                    h.remove(i);
                }
            }
        });
    }
}

pub fn turn(machine: &Path) -> R<Turn> {
    let dir = machine.to_path_buf();
    let mine = HELD.with_borrow_mut(|h| h.iter_mut().find(|(d, _)| *d == dir).map(|(_, n)| *n += 1).is_some());
    if mine {
        return Ok(Turn { dir, _held: None });
    }
    let at = machine.to_string_lossy();
    atomic::mkdirs(&at)?;
    let held = atomic::open_lock(&seam::under(&at, LOCK))?;
    if !chelek_os::lock_wait(held.file()) {
        return Err(Fault::Locked { holder: Holder { who: "(机器夹的锁等不到)".into(), ..Holder::default() } });
    }
    HELD.with_borrow_mut(|h| h.push((dir.clone(), 1)));
    let turn = Turn { dir, _held: Some(held) };
    crate::writer::machine_gate(machine)?;
    Ok(turn)
}

pub fn change<T>(machine: &Path, doc: Doc, name: &str, key: &LocalKey, edit: impl FnOnce(Option<Vec<u8>>) -> R<(Vec<u8>, T)>) -> R<T> {
    if !doc.in_machine() {
        return Err(Fault::Kind(format!("{} 不是全机的一档,不在机器夹里改", doc.tag())));
    }
    let dir = machine.to_string_lossy();
    let _turn = turn(machine)?;
    let was = read(machine, doc, name, key);
    let was = was?;
    let (plain, out) = edit(was)?;
    let id = Ident { owner: Owner::Machine, doc, logical: name.to_string() };
    atomic::write_atomic(&seam::under(&dir, name), &env::seal_checked(key, &id, &plain)?)?;
    Ok(out)
}

pub fn global(machine: &Path, key: &LocalKey) -> R<Global> {
    read(machine, Doc::GlobalSettings, seam::F_SETTINGS, key)?.map_or_else(|| Ok(Global::default()), |b| Global::open(&b))
}

pub fn change_global(machine: &Path, key: &LocalKey, edit: impl FnOnce(&mut Global) -> R<()>) -> R<Global> {
    change(machine, Doc::GlobalSettings, seam::F_SETTINGS, key, |now| {
        let mut g = now.map_or_else(|| Ok(Global::default()), |b| Global::open(&b))?;
        edit(&mut g)?;
        Ok((g.seal(), g))
    })
}
