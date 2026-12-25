use chelek_store::settings::{Backed, Global};

use crate::fault::{Fault, Known};
use crate::identity::Registry;
use crate::roles::Role;

fn keys_of(reg: &Registry) -> Vec<(String, String)> {
    reg.rows.iter().filter_map(|r| Some((r.id.clone(), r.current(Role::Person)?.hex()))).collect()
}

pub fn note(now: u64) -> Result<(), Fault> {
    let reg = crate::register::read()?.unwrap_or_default();
    let machine = crate::home::machine_dir()?;
    chelek_store::cells::change_global(&machine, &crate::keybox::local_key()?, |g| {
        g.backed = Some(Backed { at: now, keys: keys_of(&reg) });
        Ok(())
    })
    .map(|_| ())
    .map_err(crate::pens::fault_of)
}

pub fn settings_of(packed: Option<&[u8]>, reg: &Registry, created: u64) -> Result<Vec<u8>, Fault> {
    let mut g = packed.map_or_else(|| Ok(Global::default()), Global::open).map_err(|e| Fault::known(Known::BackupShape, e.detail()))?;
    g.backed = Some(Backed { at: created, keys: keys_of(reg) });
    Ok(g.seal())
}

pub fn unbacked() -> Result<Vec<String>, Fault> {
    let reg = crate::register::read()?.unwrap_or_default();
    let machine = crate::home::machine_dir()?;
    let g = chelek_store::cells::global(&machine, &crate::keybox::local_key()?).map_err(crate::pens::fault_of)?;
    Ok(keys_of(&reg)
        .into_iter()
        .filter(|(id, key)| !g.backed.as_ref().is_some_and(|b| b.holds(id, key)) || reg.find(id).and_then(|r| r.office(Role::Person)).is_some_and(|o| o.next.is_some()))
        .map(|(id, _)| id)
        .collect())
}

const MACHINE_OWN: [&str; 8] = [crate::machine::FILE, crate::home::PICKED, crate::home::MOVED_SAID, chelek_seal::writer::MARK_FILE, chelek_seal::writer::MACHINE_FILE, chelek_store::cells::LOCK, "notify.log", ".chelek-desk"];
const MACHINE_ROOMS: [&str; 6] = [crate::local::SET_ASIDE, crate::local::ASIDE_HOMES, crate::backup::KEPT_HOMES, "cli-sent", "updates", crate::home::DEFAULT_HOME];

fn known_here(rel: &str) -> bool {
    let first = rel.split('/').next().unwrap_or(rel);
    let account = [crate::places::keybox_file(), crate::places::keybox_lock_file(), crate::places::credential_file()];
    MACHINE_OWN.contains(&rel)
        || account.iter().any(|a| a == rel)
        || MACHINE_ROOMS.iter().any(|r| first == *r || (*r == crate::local::SET_ASIDE && first.starts_with(r)))
        || crate::names::is_home_name(first)
        || first.starts_with(chelek_os::door::NAME_HEAD)
        || crate::local::machine_doc(rel).is_some()
        || side(rel)
}

fn side(rel: &str) -> bool {
    let name = rel.rsplit('/').next().unwrap_or(rel);
    crate::home::is_side_file(name) || crate::home::is_temp_name(name) || crate::local::is_staged(name) || name.ends_with(".lock")
}

pub fn unknown() -> Result<Vec<String>, Fault> {
    let machine = crate::home::machine_dir()?;
    let mut out = Vec::new();
    let mut all = Vec::new();
    crate::local::walk(&machine, "", &mut all);
    out.extend(all.into_iter().filter(|(_, rel)| !known_here(rel)).map(|(at, _)| at));
    for (whose, home) in crate::local::homes()? {
        if matches!(whose, crate::local::Whose::Left { .. }) {
            continue;
        }
        let mut all = Vec::new();
        crate::local::walk(&home, "", &mut all);
        let mut commits = crate::store::Commits::default();
        out.extend(all.into_iter().filter(|(at, rel)| (crate::local::home_doc(rel).is_none() || !commits.hold(at, rel)) && !chelek_seal::rooms::is_plumbing(rel) && !side(rel)).map(|(at, _)| at));
    }
    out.sort();
    out.dedup();
    Ok(out.into_iter().map(|p| p.display().to_string()).collect())
}
