use std::path::{Path, PathBuf};

use crate::fault::{classify, Fault, Known};
use crate::home;
use crate::roles::Role;

const MARKER: &str = chelek_seal::rooms::MOVING;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Cut {
    Copied(usize),
    Whole,
    Listed,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Moved {
    pub from: PathBuf,
    pub to: PathBuf,
    pub files: usize,
}

pub fn move_home(address: &str, to: &str, who: &str, now: u64) -> Result<Moved, Fault> {
    move_home_with(address, to, who, now, &mut |_| Ok(()))
}

pub fn move_home_with(address: &str, to: &str, who: &str, now: u64, step: &mut dyn FnMut(Cut) -> Result<(), Fault>) -> Result<Moved, Fault> {
    let (row, seat) = crate::records::seat_of(address)?;
    let from = row.home(seat).ok_or_else(|| Fault::known(Known::NoHome, address.to_string()))?;
    let to = home::landing(to)?;
    if home::same_place(&from, &to) {
        settled(&row.id, &from, &to)?;
        return Ok(Moved { from: to.clone(), to, files: 0 });
    }
    let taken = crate::register::read()?.unwrap_or_default().rows.iter().any(|r| r.home(Role::Person).is_some_and(|h| home::same_place(&h, &to)));
    let pen = crate::pens::take(&from, who, now)?;
    crate::settings::outside_home(&from, &to)?;
    crate::pens::unwritten(&to)?;
    let ours = crate::local::read_label(&from)?.map(|l| l.number).ok_or_else(|| Fault::known(Known::SettingsShape, from.display().to_string()))?;
    if taken || !free_for(&to, &ours)? {
        return Err(Fault::known(Known::Occupied, to.display().to_string()));
    }
    home::lay(&to)?;
    let at = to.join(MARKER);
    let (dir, name) = split(&at);
    home::put_at(&dir, &name, format!("{ours}\n").as_bytes())?;
    let list = || crate::register::change_listed(|reg| Ok(crate::identity::seat_home_set(reg, &row.id, seat, &to.display().to_string())));
    let mut all = Vec::new();
    crate::local::walk(&from, "", &mut all);
    all.retain(|(_, rel)| !chelek_seal::rooms::is_plumbing(rel));
    let bad = |e: &std::io::Error, p: &Path| classify(e, &p.display().to_string());
    for (n, (src, rel)) in all.iter().enumerate() {
        pen.still().map_err(|e| crate::pens::fault_of(e.into()))?;
        let bytes = std::fs::read(src).map_err(|e| bad(&e, src))?;
        let dst = to.join(rel);
        if std::fs::read(&dst).ok().as_deref() != Some(&bytes) {
            let (dir, name) = split(&dst);
            std::fs::create_dir_all(&dir).map_err(|e| bad(&e, &dir))?;
            home::put_at(&dir, &name, &bytes)?;
        }
        step(Cut::Copied(n + 1))?;
    }
    let mut there = Vec::new();
    crate::local::walk(&to, "", &mut there);
    for (at, _) in there.iter().filter(|(_, rel)| !chelek_seal::rooms::is_plumbing(rel) && !all.iter().any(|(_, r)| r == rel)) {
        std::fs::remove_file(at).map_err(|e| bad(&e, at))?;
    }
    let wrong: Vec<&str> = all.iter().filter(|(src, rel)| std::fs::read(src).ok() != std::fs::read(to.join(rel)).ok() || !to.join(rel).is_file()).map(|(_, rel)| rel.as_str()).collect();
    if !wrong.is_empty() {
        return Err(Fault::known(Known::CopyMismatch, crate::lang::both_of(|| crate::lang::filln(crate::lang::Key::Tail210, &[&wrong.len().to_string(), &wrong.join(" ")]))));
    }
    step(Cut::Whole)?;
    list()?;
    step(Cut::Listed)?;
    settled(&row.id, &from, &to)?;
    Ok(Moved { from, to, files: all.len() })
}

fn settled(id: &str, from: &Path, to: &Path) -> Result<(), Fault> {
    let current = crate::register::read()?.and_then(|r| r.current).is_some_and(|(c, _)| c == id);
    if current && !home::where_is().is_ok_and(|h| home::same_place(&h, to)) {
        home::write_pointer(to)?;
    }
    if !home::same_place(from, to) {
        let gone = |h: &str| home::same_place(Path::new(h), from);
        crate::machine::update(|m| m.homes.retain(|h| !gone(h)))?;
    }
    let _ = std::fs::remove_file(to.join(MARKER));
    Ok(())
}

fn split(at: &Path) -> (PathBuf, String) {
    (at.parent().map(Path::to_path_buf).unwrap_or_default(), at.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default())
}

fn free_for(to: &Path, ours: &str) -> Result<bool, Fault> {
    if !to.exists() {
        return Ok(true);
    }
    if std::fs::read_to_string(to.join(MARKER)).is_ok_and(|t| t.trim() == ours) {
        return Ok(true);
    }
    let mut rest = std::fs::read_dir(to).map_err(|e| classify(&e, &to.display().to_string()))?.filter_map(|e| e.ok()).filter(|e| !home::is_side_file(&e.file_name().to_string_lossy()));
    Ok(rest.next().is_none())
}
