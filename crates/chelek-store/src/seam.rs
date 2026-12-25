use chelek_seal::names::{Logical, NameKey};

use crate::fault::{Fault, R};
use crate::record::Kind;

pub const V_SETTINGS: &str = "chelek.store.settings/3";
pub const V_IDENTITY_SETTINGS: &str = "chelek.store.identity-settings/2";
pub const V_READING: &str = "chelek.store.reading/3";
pub const V_READINGS: &str = "chelek.store.readings/1";
pub const V_RECORD: &str = "chelek.store.record/1";
pub const V_ARCHIVE: &str = "chelek.store.archive/1";
pub const V_LOCK: &str = chelek_seal::pen::LOCK_FORM;

pub const V_MIRROR: &str = "chelek.store.mirror/1";
pub const V_READ_FLOOR: &str = chelek_literals::literals::READ_FLOOR_FORM;
pub const V_LABELS: &str = chelek_literals::literals::LABELS_FORM;
pub const V_EXPORTS: &str = "chelek.store.exports/1";

pub const F_VAULT: &str = "vault.json";
pub const F_SETTINGS: &str = "settings.json";
pub const D_IDENTITIES: &str = "identities";
pub const F_IDENTITY: &str = "identity.json";
pub const F_FLOOR: &str = chelek_seal::rooms::FLOOR;
pub const F_SENDS: &str = chelek_seal::rooms::SENDS;
pub const F_LABELS: &str = "labels.json";
pub const F_EXPORTS: &str = "exports.json";
pub const F_READING: &str = "reading.json";
pub const F_LOCK: &str = ".lock";
pub const F_WRITER_MARK: &str = ".writer-mark";
pub const F_MACHINE_MARK: &str = "chelek-machine-mark";

pub const F_MIRROR: &str = ".mirror";
pub const F_RECORD: &str = "record.json";
pub const D_PARTS: &str = "parts";
pub const D_STORE: &str = "store";
pub const D_TRACE: &str = "trace";
pub const F_TRACE: &str = "shell-trace.json";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Box_ {
    Companies,
    Proposals,
    Originals,
    Trades,
    Cases,
}

impl Box_ {
    pub const ALL: [Box_; 5] = [Box_::Companies, Box_::Proposals, Box_::Originals, Box_::Trades, Box_::Cases];

    pub const fn dir(self) -> &'static str {
        match self {
            Box_::Companies => "companies",
            Box_::Proposals => "proposals",
            Box_::Originals => "originals",
            Box_::Trades => "trades",
            Box_::Cases => "cases",
        }
    }

    pub fn from_dir(s: &str) -> Option<Box_> {
        Box_::ALL.into_iter().find(|b| b.dir() == s)
    }
}

pub fn address_ok(a: &str) -> bool {
    a.len() == 42
        && a.starts_with("0x")
        && a[2..].bytes().all(|c| c.is_ascii_hexdigit())
}

pub fn name_ok(s: &str) -> bool {
    !s.is_empty()
        && s.len() <= 64
        && !s.starts_with('.')
        && s.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'-' || c == b'_' || c == b'.')
}

pub fn need_name(what: &str, s: &str) -> R<()> {
    if name_ok(s) { Ok(()) } else { Err(Fault::Name(format!("{what} 的形不合:{s:?}"))) }
}

pub fn need_address(a: &str) -> R<()> {
    if address_ok(a) {
        Ok(())
    } else {
        Err(Fault::Name(format!("身份地址要 0x 加四十位十六进制,给的是 {a:?}")))
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NameKind {
    Identity,
    Box(Box_),
    Staging,
}

impl NameKind {
    pub const ALL: [NameKind; 7] = [
        NameKind::Identity,
        NameKind::Box(Box_::Companies),
        NameKind::Box(Box_::Proposals),
        NameKind::Box(Box_::Originals),
        NameKind::Box(Box_::Trades),
        NameKind::Box(Box_::Cases),
        NameKind::Staging,
    ];

    pub fn tag(self) -> &'static str {
        use chelek_literals::literals::name;
        match self {
            NameKind::Identity => name::IDENTITY,
            NameKind::Box(Box_::Companies) => name::COMPANIES,
            NameKind::Box(Box_::Proposals) => name::PROPOSALS,
            NameKind::Box(Box_::Originals) => name::ORIGINALS,
            NameKind::Box(Box_::Trades) => name::TRADES,
            NameKind::Box(Box_::Cases) => name::CASES,
            NameKind::Staging => name::STAGING,
        }
    }

    pub fn of_tag(t: &str) -> Option<NameKind> {
        NameKind::ALL.into_iter().find(|k| k.tag() == t)
    }
}

pub fn home_name(names: &NameKey, identity: &str) -> String {
    names.name(Logical::Home(identity))
}

pub fn record_name(names: &NameKey, b: Box_, id: &str) -> String {
    names.name(match b {
        Box_::Companies => Logical::Companies(id),
        Box_::Proposals => Logical::Proposals(id),
        Box_::Originals => Logical::Originals(id),
        Box_::Trades => Logical::Trades(id),
        Box_::Cases => Logical::Cases(id),
    })
}

pub fn record_dir(store: &str, names: &NameKey, b: Box_, id: &str) -> R<String> {
    need_name("记录号", id)?;
    Ok(join(&join(store, b.dir()), &record_name(names, b, id)))
}

pub fn record_file(k: Kind) -> String {
    format!("record.{}", k.on_disk())
}

pub fn part_file(name: &str, k: Kind) -> R<String> {
    need_name("零件名", name)?;
    if name.split(|c: char| !c.is_ascii_hexdigit()).any(|run| run.len() >= ADDRESS_HEX) {
        return Err(Fault::Name(format!("零件名里有一个地址或哈希,它会写在盘上:{name:?}")));
    }
    Ok(format!("{name}.{}", k.on_disk()))
}

const OTHER: char = '~';

pub fn other_file(name: &str, k: Kind) -> R<String> {
    part_file(name, k).map(|_| format!("{name}{OTHER}.{}", k.on_disk()))
}

pub fn laid_name(s: &str) -> bool {
    name_ok(s) || Kind::ALL.into_iter().any(|k| is_part_file(s, k))
}

fn is_part_file(file: &str, k: Kind) -> bool {
    let Some(stem) = file.strip_suffix(k.on_disk()).and_then(|r| r.strip_suffix('.')) else { return false };
    let name = stem.strip_suffix(OTHER).unwrap_or(stem);
    [part_file(name, k), other_file(name, k)].iter().flatten().any(|f| f == file)
}

const ADDRESS_HEX: usize = 40;

pub const TOKEN_HEX: usize = 64;

pub fn token_ok(s: &str) -> bool {
    s.len() == TOKEN_HEX && s.bytes().all(|c| c.is_ascii_digit() || (b'a'..=b'f').contains(&c))
}

fn join(base: &str, seg: &str) -> String {
    std::path::Path::new(base).join(seg).to_string_lossy().into_owned()
}

pub fn under(data: &str, rel: &str) -> String {
    join(data, rel)
}
pub fn settings_path(data: &str) -> String {
    join(data, F_SETTINGS)
}
pub fn mirror_path(data: &str) -> String {
    join(data, F_MIRROR)
}
pub fn lock_path(data: &str) -> String {
    join(data, F_LOCK)
}
pub fn writer_mark_path(data: &str) -> String {
    join(data, F_WRITER_MARK)
}
pub fn trace_dir(data: &str) -> String {
    join(data, D_TRACE)
}
pub fn trace_path(data: &str) -> String {
    join(&trace_dir(data), F_TRACE)
}

pub fn temp_path(target: &str, hint: &str) -> R<String> {
    chelek_literals::durable::temp_beside(std::path::Path::new(target), hint).map(|p| p.to_string_lossy().into_owned()).map_err(|e| Fault::Io(e.to_string()))
}

pub fn is_temp(name: &str) -> bool {
    crate::atomic::is_temp(name)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn paths_are_assembled_in_one_place_only() {
        assert_eq!(std::path::Path::new(&settings_path("/d")), std::path::Path::new("/d/settings.json"));
        assert_eq!(std::path::Path::new(&lock_path("/d")), std::path::Path::new("/d/.lock"));
        assert_eq!(std::path::Path::new(&trace_path("/d")), std::path::Path::new("/d/trace/shell-trace.json"));
    }

    #[test]
    fn the_name_kinds_are_the_register_s_and_tokens_have_one_shape() {
        assert_eq!(NameKind::ALL.map(NameKind::tag), chelek_literals::literals::NAME_KINDS);
        for b in Box_::ALL {
            assert_eq!(NameKind::Box(b).tag().rsplit('/').next(), Some(b.dir()), "victim: a holder whose trades are filed under the name of another box");
        }
        assert!(token_ok(&"a".repeat(64)));
        assert!(!token_ok(&"A".repeat(64)));
        assert!(!token_ok(&"a".repeat(63)));
    }

    #[test]
    fn no_name_on_disk_tells_an_address_or_a_hash() {
        let names = NameKey::new(std::array::from_fn(|i| i as u8));
        let (address, hash) = ("ab".repeat(20), "cd".repeat(32));
        for b in Box_::ALL {
            for id in [format!("1-{address}"), hash.clone()] {
                let at = record_dir("/s", &names, b, &id).unwrap();
                let last = at.rsplit('/').next().unwrap();
                assert!(at.starts_with(&format!("/s/{}/", b.dir())) && token_ok(last), "{at}");
                assert!(!at.contains(&address) && !at.contains(&hash), "victim: a holder whose disk, taken while locked, tells which companies they are in: {at}");
            }
        }
        let home = home_name(&names, &format!("0x{address}"));
        assert!(home.len() == 40 && !home.contains(&address));
        assert_ne!(record_name(&names, Box_::Companies, "x"), record_name(&names, Box_::Trades, "x"), "one number in two boxes is two names");
        assert_eq!(record_file(Kind::Company), "record.company");
        assert_eq!(part_file("charter-31337.json", Kind::Company).unwrap(), "charter-31337.json.company");
        assert_eq!(other_file("body", Kind::Draft).unwrap(), "body~.draft");
        assert!(!name_ok("body~"), "no part can be named as another's other file");
        for bad in [format!("charter-{address}"), hash, "../x".into(), String::new()] {
            assert!(matches!(other_file(&bad, Kind::Company), Err(Fault::Name(_))), "{bad}");
            assert!(matches!(part_file(&bad, Kind::Company), Err(Fault::Name(_))), "{bad}");
        }
    }

    #[test]
    fn every_name_the_store_gives_a_file_is_one_it_takes_back_and_no_name_a_holder_gives_is_an_other_file() {
        let long = "x".repeat(64);
        for k in Kind::ALL {
            assert!(laid_name(&record_file(k)), "{k:?}");
            for part in ["body", "charter-10", "terms.md", "whole", long.as_str()] {
                for file in [part_file(part, k).expect("named"), other_file(part, k).expect("named")] {
                    assert!(laid_name(&file), "victim: a holder whose data cannot be taken anywhere once a draft has been changed: {file}");
                }
            }
        }
        for not in ["body~", "~.draft", "body~~.draft", "a/b~.draft", "..~.draft", "body~.json", "body~draft", "~", &format!("{long}x.draft"), &format!("{long}x~.draft")] {
            assert!(!laid_name(not), "{not}");
        }
        for part in ["body~", "body~.draft"] {
            assert!(matches!(part_file(part, Kind::Draft), Err(Fault::Name(_))), "{part}");
        }
    }

    #[test]
    fn the_five_boxes_are_a_closed_set() {
        assert_eq!(Box_::ALL.map(Box_::dir), ["companies", "proposals", "originals", "trades", "cases"]);
        assert_eq!(Box_::from_dir("companies"), Some(Box_::Companies));
        assert_eq!(Box_::from_dir("vault.json"), None);
        assert_eq!(Box_::from_dir("Companies"), None);
    }

    #[test]
    fn the_name_gate_rejects_every_way_out_of_the_directory() {
        assert!(name_ok("p-1"));
        assert!(name_ok("terms.md"));
        assert!(!name_ok(""));
        assert!(!name_ok("."));
        assert!(!name_ok(".."));
        assert!(!name_ok(".hidden"));
        assert!(!name_ok("a/b"));
        assert!(!name_ok("../etc"));
        assert!(!name_ok(&"x".repeat(65)));
        assert!(name_ok(&"x".repeat(64)));
    }

    #[test]
    fn the_address_gate_takes_forty_hex_digits_and_nothing_else() {
        assert!(address_ok("0x00000000000000000000000000000000000000aB"));
        assert!(!address_ok("0x00"));
        assert!(!address_ok("00000000000000000000000000000000000000aB"));
        assert!(!address_ok("0x00000000000000000000000000000000000000ag"));
    }

    #[test]
    fn the_temp_file_sits_in_the_same_directory_as_its_target() {
        let t = temp_path("/d/x/record.json", "record.json").expect("entropy");
        let at = std::path::Path::new(&t);
        assert!(at.parent() == Some(std::path::Path::new("/d/x")) && at.file_name().is_some_and(|n| n.to_string_lossy().starts_with(crate::layout::TMP_PREFIX)), "{t}");
        assert!(is_temp(&t[5..]));
        assert!(!is_temp("record.json"));
    }
}
