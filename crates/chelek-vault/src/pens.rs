use std::path::Path;

use chelek_store::writer::{self, Grip, Pen};

use crate::fault::{Fault, Known};
use crate::local::Doc;

pub fn fault_of(f: chelek_store::fault::Fault) -> Fault {
    Fault::known(Known::of_str(f.name()).unwrap_or(Known::StoreIo), f.detail())
}

pub fn may_write(at: &Path, doc: Doc) -> Result<(), Fault> {
    same_key()?;
    if doc.in_machine() {
        return writer::machine_gate(&crate::home::machine_dir()?).map_err(fault_of);
    }
    let (home, _) = crate::local::place(at, doc)?;
    writer::gate(&home).map_err(fault_of)
}

pub fn take(home: &Path, who: &str, now: u64) -> Result<Pen, Fault> {
    bind_machine()?;
    crate::records::stands(home.to_path_buf())?;
    let pen = writer::take(home, who, now).map_err(fault_of)?;
    if crate::keybox::local_key().is_ok() {
        crate::local::check_label(home, None, true)?;
    }
    Ok(pen)
}

pub fn take_over(home: &Path, who: &str, now: u64) -> Result<Pen, Fault> {
    bind_machine()?;
    crate::records::stands(home.to_path_buf())?;
    writer::take_over(home, who, now).map_err(fault_of)
}

pub fn grip(home: &Path, who: &str, now: u64, whole: bool) -> Result<Grip, Fault> {
    let pen = take(home, who, now)?;
    Ok(if whole { Grip::whole(pen) } else { Grip::turns(pen, who) })
}

pub fn shelf(address: &str) -> Result<chelek_chain::kept::Shelf, Fault> {
    let home = crate::records::home_of(address)?;
    let label = crate::local::ensure_label(&home)?;
    Ok(chelek_chain::kept::Shelf::of(&home, crate::local::Owner::Home(label.number), crate::keybox::local_key()?))
}

pub fn bind_machine() -> Result<(), Fault> {
    writer::machine_at(Some(crate::home::machine_dir()?));
    Ok(())
}

pub fn every(who: &str, now: u64) -> Result<Vec<Pen>, Fault> {
    bind_machine()?;
    crate::local::homes_all_here()?.iter().map(|(_, h)| writer::take(h, who, now).map_err(fault_of)).collect()
}

pub fn same_key() -> Result<(), Fault> {
    if crate::keybox::still_this_book()? { Ok(()) } else { Err(Fault::known(Known::Locked, crate::places::keybox_file())) }
}

pub fn turn() -> Result<chelek_store::cells::Turn, Fault> {
    chelek_store::cells::turn(&crate::home::machine_dir()?).map_err(fault_of)
}

pub fn machine() -> Result<(), Fault> {
    writer::machine_gate(&crate::home::machine_dir()?).map_err(fault_of)
}

pub fn for_restore() -> Result<Vec<Pen>, Fault> {
    bind_machine()?;
    machine()?;
    crate::local::homes_on_record().iter().filter(|h| h.join(chelek_seal::envelope::SETTINGS_DIR).is_dir()).map(|h| writer::take(h, "backup-restore", now()).map_err(fault_of)).collect()
}

pub fn settle() {
    let staged = |root: &Path| {
        let mut all = Vec::new();
        crate::local::walk(root, "", &mut all);
        all.iter().any(|(_, rel)| crate::local::is_staged(rel))
    };
    let Ok(machine) = crate::home::machine_dir() else { return };
    let homes = crate::local::homes_on_record();
    if !staged(&machine) && !homes.iter().any(|h| staged(h)) {
        return;
    }
    let held: Result<Vec<Pen>, Fault> = homes.iter().filter(|h| h.is_dir()).map(|h| writer::take(h, "settle", now()).map_err(fault_of)).collect();
    if let (Ok(_pens), Ok(_turn)) = (held, turn()) {
        crate::local::after_open();
    }
}

pub fn unwritten(home: &Path) -> Result<(), Fault> {
    writer::unwritten_by_others(home).map_err(fault_of)
}

pub fn now() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}
