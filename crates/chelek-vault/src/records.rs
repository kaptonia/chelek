use crate::fault::{Fault, Known};
use crate::local::Doc;
use crate::roles::Role;
use chelek_store::record::Kind;
use chelek_store::seam::Box_;
use std::path::{Path, PathBuf};

pub const GLOBAL_FILE: &str = "settings.json";

pub const EXPORTS_FILE: &str = chelek_store::seam::F_EXPORTS;

pub const RECORD: &str = "record";

pub const SINGLES: [(&str, Doc); 4] = [(chelek_store::seam::F_IDENTITY, Doc::IdentitySettings), (chelek_store::seam::F_READING, Doc::Reading), (chelek_store::seam::F_FLOOR, Doc::ReadFloor), (chelek_store::seam::F_SENDS, Doc::TxReceipt)];

pub const RETIRED: [&str; 0] = [];

pub fn retired(tag: &str) -> bool {
    RETIRED.contains(&tag)
}

fn kind_on_disk(word: &str) -> Option<Kind> {
    Kind::ALL.into_iter().find(|k| k.on_disk() == word)
}

pub fn single_of(d: Doc) -> Option<&'static str> {
    SINGLES.iter().find(|(_, k)| *k == d).map(|(n, _)| *n)
}

pub fn counted(d: Doc) -> bool {
    Kind::ALL.into_iter().any(|k| k.doc() == d) || d == Doc::Label
}

pub fn carried(rel: &str, d: Doc) -> bool {
    match d {
        Doc::Registry | Doc::BackupIndex | Doc::MachineSealed | Doc::Checked | Doc::Reading | Doc::ReadFloor => false,
        Doc::GlobalSettings => rel != EXPORTS_FILE,
        _ => true,
    }
}

pub fn machine_doc(rel: &str) -> Option<Doc> {
    match rel {
        GLOBAL_FILE | EXPORTS_FILE => Some(Doc::GlobalSettings),
        chelek_store::seam::F_LABELS => Some(Doc::Label),
        _ => None,
    }
}

pub fn home_doc(rel: &str) -> Option<Doc> {
    let kind = |b: Box_, file: &str| file.rsplit_once('.').and_then(|(_, w)| kind_on_disk(w)).filter(|k| k.home() == b).map(Kind::doc);
    match rel.split('/').collect::<Vec<_>>().as_slice() {
        [file] => SINGLES.iter().find(|(n, _)| n == file).map(|(_, d)| *d),
        [b, _, file] => Box_::from_dir(b).and_then(|b| kind(b, file)),
        _ => None,
    }
}

pub fn bind(data: &str) -> Result<PathBuf, Fault> {
    let at = PathBuf::from(data);
    crate::places::offer(crate::places::Places { key_account: crate::places::ACCOUNT.to_string(), machine_dir: Some(at.clone()), user_home: None });
    let now = crate::home::machine_dir()?;
    if !chelek_store::writer::same_place(&now, &at) {
        return Err(Fault::known(Known::HomeUnreachable, format!("{data} · {}", now.display())));
    }
    chelek_store::writer::machine_at(Some(now.clone()));
    Ok(now)
}

pub fn seat_of(addr: &str) -> Result<(crate::identity::Row, Role), Fault> {
    let want = crate::key::Address::parse(addr).ok_or_else(|| Fault::known(Known::NoIdentity, addr.to_string()))?;
    let reg = crate::register::read()?.unwrap_or_default();
    row_of_key(&reg, want).ok_or_else(|| Fault::known(Known::NoIdentity, addr.to_string()))
}

pub fn row_of_key(reg: &crate::identity::Registry, want: crate::key::Address) -> Option<(crate::identity::Row, Role)> {
    let by = |names: &dyn Fn(&crate::identity::Row) -> bool| reg.rows.iter().find(|r| names(r)).map(|r| (r.clone(), Role::Person));
    by(&|r| r.current(Role::Person) == Some(want)).or_else(|| by(&|r| r.address(Role::Person) == Some(want))).or_else(|| by(&|r| r.knows(want)))
}

pub fn home_of(addr: &str) -> Result<PathBuf, Fault> {
    let (row, seat) = seat_of(addr)?;
    stands(row.home(seat).ok_or_else(|| Fault::known(Known::SeatUnseated, addr.to_string()))?)
}

pub fn stands(home: PathBuf) -> Result<PathBuf, Fault> {
    if home.join(crate::home::Slot::Settings.as_str()).is_dir() { Ok(home) } else { Err(Fault::known(Known::HomeUnreachable, home.display().to_string())) }
}


pub fn lay_seats(row: &crate::identity::Row) -> Result<(), Fault> {
    for seat in row.seats() {
        if let Some(h) = row.home(seat) {
            crate::home::Home::open_or_create(h)?;
        }
    }
    Ok(())
}

pub fn store_dir(addr: &str) -> Result<PathBuf, Fault> {
    Ok(home_of(addr)?.join(crate::home::Slot::Store.as_str()))
}

pub fn box_dir(addr: &str, b: Box_) -> Result<PathBuf, Fault> {
    Ok(store_dir(addr)?.join(b.dir()))
}

pub fn record_name(b: Box_, id: &str) -> Result<String, Fault> {
    Ok(name_under(&crate::names::key()?, b, id))
}

fn name_under(nk: &crate::names::NameKey, b: Box_, id: &str) -> String {
    chelek_store::seam::record_name(nk, b, id)
}

pub fn rel_under(nk: &crate::names::NameKey, rel: &str, envelope: impl FnOnce(&str) -> Result<Option<Vec<u8>>, Fault>) -> Result<Option<String>, Fault> {
    Ok(in_box(rel, envelope)?.map(|(b, id, file)| chelek_seal::rooms::store_rel(&format!("{}/{}/{file}", b.dir(), name_under(nk, b, &id)))))
}

pub fn logical_under(rel: &str, envelope: impl FnOnce(&str) -> Result<Option<Vec<u8>>, Fault>) -> Result<Option<String>, Fault> {
    Ok(in_box(rel, envelope)?.map(|(b, id, file)| chelek_seal::rooms::store_rel(&format!("{}/{id}/{file}", b.dir()))))
}

fn in_box(rel: &str, envelope: impl FnOnce(&str) -> Result<Option<Vec<u8>>, Fault>) -> Result<Option<(Box_, String, String)>, Fault> {
    let store = crate::home::Slot::Store.as_str();
    let Some(inner) = rel.strip_prefix(store).and_then(|r| r.strip_prefix('/')) else { return Ok(None) };
    let parts: Vec<&str> = inner.split('/').collect();
    let [b, _, file] = parts.as_slice() else { return Ok(None) };
    let Some(b) = Box_::from_dir(b) else { return Ok(None) };
    if home_doc(inner).is_none() {
        return Ok(None);
    }
    let shape = || Fault::known(Known::LocalSeal, rel.to_string());
    let plain = envelope(&envelope_rel(rel).ok_or_else(shape)?)?.ok_or_else(shape)?;
    let id = chelek_store::record::Record::open(&plain).map_err(|e| Fault::known(Known::LocalSeal, format!("{rel} · {}", e.detail())))?.id;
    Ok(Some((b, id, file.to_string())))
}

pub fn envelope_rel(rel: &str) -> Option<String> {
    let (dir, _) = rel.rsplit_once('/')?;
    Some(format!("{dir}/{RECORD}."))
}

pub fn envelope_on_disk<'a>(at: &'a Path, key: &'a crate::keybox::LocalKey) -> impl FnOnce(&str) -> Result<Option<Vec<u8>>, Fault> + 'a {
    move |prefix: &str| {
        let Some(dir) = at.parent() else { return Ok(None) };
        let Ok(list) = std::fs::read_dir(dir) else { return Ok(None) };
        for e in list.flatten() {
            let name = e.file_name().to_string_lossy().to_string();
            let Some(word) = name.strip_prefix(&format!("{RECORD}.")) else { continue };
            let env_rel = format!("{prefix}{word}");
            let Some(doc) = crate::local::home_doc(&env_rel).filter(|_| !crate::local::is_staged(&name)) else { continue };
            let raw = std::fs::read(e.path()).map_err(|x| Fault::known(Known::LocalSeal, format!("{env_rel} · {x}")))?;
            return crate::local::open_with(key, &crate::local::expect_at(&e.path(), doc)?, &raw, &env_rel).map(Some);
        }
        Ok(None)
    }
}

pub fn record_dir(addr: &str, b: Box_, id: &str) -> Result<PathBuf, Fault> {
    Ok(box_dir(addr, b)?.join(record_name(b, id)?))
}

pub fn record_path(addr: &str, b: Box_, id: &str, kind: Kind) -> Result<PathBuf, Fault> {
    Ok(record_dir(addr, b, id)?.join(chelek_store::seam::record_file(kind)))
}

pub fn part_path(addr: &str, b: Box_, id: &str, part: &str, kind: Kind) -> Result<PathBuf, Fault> {
    Ok(record_dir(addr, b, id)?.join(chelek_store::seam::part_file(part, kind).map_err(crate::pens::fault_of)?))
}

pub fn single_path(addr: &str, d: Doc) -> Result<PathBuf, Fault> {
    Ok(store_dir(addr)?.join(single_of(d).unwrap_or_default()))
}

pub fn global_path() -> Result<PathBuf, Fault> {
    Ok(crate::home::machine_dir()?.join(GLOBAL_FILE))
}

pub fn store_fault(f: Fault) -> chelek_store::fault::Fault {
    use chelek_store::fault::Fault as S;
    let said = format!("{}: {}", f.said(), f.tail());
    match f.which() {
        Some(Known::Locked) => S::NoKey(said),
        Some(Known::LocalSeal) => S::Sealed(said),
        Some(Known::StoreLocked) => S::Locked { holder: chelek_store::writer::Holder { who: f.tail().trim_start_matches(chelek_store::fault::READ_ONLY).to_string(), ..Default::default() } },
        Some(Known::StoreOtherMachine) => S::OtherMachine(f.tail().to_string()),
        Some(Known::NoIdentity | Known::SeatUnseated) => S::Missing(said),
        Some(Known::HomeUnreachable) => S::Root(said),
        _ => S::Io(said),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_row_is_known_by_any_of_its_keys() {
        use crate::identity::{Keys, Kind, Registry, Row, NO_BACKUP_AT, NO_CREATED, NO_LABEL};
        use chelek_seal::identities::Office;
        let a = |b: u8| crate::key::Address([b; 20]);
        let row = |root: u8, office: Option<Office>| Row {
            id: a(root).hex(),
            keys: Keys { kind: Kind::Words, addr: a(root) },
            person_office: office,
            person_home: format!("/h/{root}/person"),
            backed_words: true,
            backed_file: false,
            backup_at: NO_BACKUP_AT.to_string(),
            label: NO_LABEL.to_string(),
            created: NO_CREATED.to_string(),
            network: None,
            unread_network: None,
            last_seat: None,
        };
        let moved = Office { derived: Some(2), next: Some([4; 20]), former: vec![[2; 20]], ..Office::root([3; 20], None) };
        let reg = Registry { current: None, rows: vec![row(1, Some(moved)), row(9, None)], left: Vec::new() };
        let of = |b: u8| row_of_key(&reg, a(b)).map(|(r, _)| r.id);
        for key in [1, 2, 3, 4] {
            assert_eq!(of(key), Some(a(1).hex()), "key {key}");
        }
        assert_eq!(of(9), Some(a(9).hex()));
        assert_eq!(of(7), None, "a key of no row");
    }

    #[test]
    fn a_records_place_says_its_kind() {
        assert_eq!(home_doc("companies/abc/record.company"), Some(Doc::Company));
        assert_eq!(home_doc("companies/abc/charter-1.json.company"), Some(Doc::Company));
        assert_eq!(home_doc("proposals/abc/record.proposal"), Some(Doc::Proposal));
        assert_eq!(home_doc("trades/abc/record.company"), None, "a kind outside its own box");
        assert_eq!(home_doc("shelf/abc/record.company"), None);
        assert_eq!(home_doc("companies/abc/record.tmp"), None);
        assert_eq!((machine_doc("settings.json"), machine_doc("labels.json"), machine_doc("other.json")), (Some(Doc::GlobalSettings), Some(Doc::Label), None));
        for k in Kind::ALL {
            assert_eq!(home_doc(&format!("{}/abc/{}", k.home().dir(), chelek_store::seam::record_file(k))), Some(k.doc()));
        }
        for (n, d) in SINGLES {
            assert_eq!((single_of(d), home_doc(n)), (Some(n), Some(d)));
        }
    }
}

pub(crate) fn logical_of(f: &crate::local::Found, bytes: &[u8], key: &crate::keybox::LocalKey) -> Result<String, Fault> {
    match crate::records::logical_under(&f.rel, crate::records::envelope_on_disk(&f.at, key))? {
        Some(l) => Ok(l),
        None => crate::local::logical_rel(f.doc, &f.rel, bytes),
    }
}

pub(crate) fn held_name(whose: &crate::local::Whose, logical: &str) -> String {
    let home = match whose {
        crate::local::Whose::Machine => "machine".to_string(),
        crate::local::Whose::Loose => "loose".to_string(),
        crate::local::Whose::Kept { n } => format!("kept-{n}"),
        crate::local::Whose::Seat { id, seat } | crate::local::Whose::Left { id, seat } => format!("{id}-{}", seat.as_str()),
    };
    format!("{home}|{logical}")
}
