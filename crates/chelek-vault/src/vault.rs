use chelek_store::vault::IdentityKind;

use crate::fault::{Fault as F, Known};
use crate::identity::{Fresh, Kind, Row};
use crate::key::Secret;
use crate::keybox;
use crate::office::ChainSays;
use crate::records;
use crate::roles::Role;
use crate::vfault::{Fault, R};
use crate::{rules, seam};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Identity {
    pub address: String,
    pub kind: IdentityKind,
    pub label: String,
    pub primary: bool,
    pub id: String,
    pub created: String,
    pub root: String,
    pub derived: Option<u32>,
    pub former: Vec<String>,
    pub away: bool,
    pub unchecked: bool,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Vault {
    pub identities: Vec<Identity>,
}

impl Vault {
    pub fn primary(&self) -> R<&Identity> {
        self.identities.iter().find(|i| i.primary).ok_or_else(|| Fault::Vault("密钥库里没有主身份".into()))
    }

    pub fn find(&self, address: &str) -> R<&Identity> {
        self.identities.iter().find(|i| i.address.eq_ignore_ascii_case(address)).ok_or_else(|| Fault::NoIdentity(address.to_string()))
    }
}

pub fn kind_of(row: &Row) -> IdentityKind {
    match row.kind() {
        Kind::Words => IdentityKind::Words,
        Kind::Existing => IdentityKind::Existing,
    }
}

pub fn read(data: &str) -> R<Vault> {
    records::bind(data)?;
    let reg = crate::register::read()?.unwrap_or_default();
    let primary = keybox::primary()?.map(|(id, _)| id);
    let hex = |a: [u8; 20]| crate::key::Address(a).hex();
    let identities = reg
        .rows
        .iter()
        .filter_map(|row| {
            let o = row.office(Role::Person)?;
            Some(Identity {
                address: hex(o.current),
                kind: kind_of(row),
                label: row.label.clone(),
                primary: primary.as_deref().is_some_and(|p| p.eq_ignore_ascii_case(&row.id)),
                id: row.id.clone(),
                created: row.created.clone(),
                root: row.keys.addr.hex(),
                derived: o.derived,
                former: o.former.iter().map(|a| hex(*a)).collect(),
                away: o.away,
                unchecked: o.unchecked,
            })
        })
        .collect();
    Ok(Vault { identities })
}

pub enum Source<'a> {
    Fresh,
    Words(&'a str),
    Key(&'a Secret),
    KeyFile { bytes: &'a [u8], file_passcode: &'a str },
}

pub(crate) enum Brought {
    Words { fresh: Fresh, made_here: bool },
    Key { key: Secret, from_file: bool },
}

pub(crate) fn brought(source: Source<'_>) -> R<Brought> {
    Ok(match source {
        Source::Fresh => Brought::Words { fresh: crate::identity::fresh()?, made_here: true },
        Source::Words(p) => Brought::Words { fresh: crate::identity::from_words(p)?, made_here: false },
        Source::Key(k) => Brought::Key { key: k.again(), from_file: false },
        Source::KeyFile { bytes, file_passcode } => Brought::Key { key: crate::keyfile::accept(bytes, file_passcode)?.key, from_file: true },
    })
}

impl Brought {
    pub(crate) fn address(&self) -> Option<crate::key::Address> {
        match self {
            Brought::Words { fresh, .. } => fresh.address(Role::Person),
            Brought::Key { key, .. } => key.address(),
        }
    }

    pub(crate) fn phrase(&self) -> Option<String> {
        match self {
            Brought::Words { fresh, .. } => Some(fresh.words().iter().map(|w| w.expose().to_string()).collect::<Vec<_>>().join(" ")),
            Brought::Key { .. } => None,
        }
    }
}

pub struct Born {
    pub address: String,
    pub phrase: Option<String>,
    pub sealed_at: (crate::kdf::Params, u64),
    label: String,
    passcode: String,
    brought: Brought,
}

impl Drop for Born {
    fn drop(&mut self) {
        let mut p = std::mem::take(&mut self.passcode).into_bytes();
        chelek_os::wipe(&mut p);
        let mut w = self.phrase.take().unwrap_or_default().into_bytes();
        chelek_os::wipe(&mut w);
    }
}

pub fn create(passcode: &str, label: &str, source: Source<'_>) -> R<Born> {
    let made_here = matches!(source, Source::Fresh);
    let brought = brought(source)?;
    let address = brought.address().map(|a| a.hex()).ok_or_else(|| Fault::Vault("派生不出这一把钥的地址".into()))?;
    let phrase = if made_here { brought.phrase() } else { None };
    Ok(Born { address, phrase, sealed_at: (crate::kdf::params(), 0), label: label.to_string(), passcode: passcode.to_string(), brought })
}

pub struct Written {
    pub row: Row,
    pub landed: crate::enrol::Landed,
    pub aside: Option<Fault>,
}

impl Born {
    pub fn write(&mut self, data: &str, says: &[ChainSays]) -> R<Written> {
        chelek_store::atomic::mkdirs(data)?;
        records::bind(data)?;
        if exists(data) && keybox::state()? != keybox::State::Absent {
            return Err(Fault::Exists(format!("{data} 里已经有一本密钥库了;要用这一份换掉它,先把现有的身份导出备份")));
        }
        let mut aside = None;
        if keybox::pin_trouble(&self.passcode).is_none() {
            let (n, at) = crate::local::set_aside_sealed()?;
            if n > 0 {
                aside = Some(Fault::from(F::known(Known::LocalSetAside, format!("{n} · {}", at.map(|p| p.display().to_string()).unwrap_or_default()))));
            }
        }
        let t = std::time::Instant::now();
        keybox::set_pin(&self.passcode)?;
        let ms = u64::try_from(t.elapsed().as_millis()).unwrap_or(u64::MAX);
        let done = crate::accounts::file(&self.brought, &self.label, false, says, false);
        keybox::lock();
        let (row, landed) = done?;
        self.sealed_at = (crate::kdf::params(), ms);
        Ok(Written { row, landed, aside })
    }
}

pub fn unlock(data: &str, passcode: &str) -> R<()> {
    records::bind(data)?;
    if keybox::state()? == keybox::State::Absent {
        return Err(Fault::from(F::known(Known::KeyboxMissing, String::new())));
    }
    keybox::unlock(passcode)?;
    opened();
    Ok(())
}

fn opened() {
    crate::pens::settle();
    if let Err(e) = crate::accounts::settle_all() {
        crate::local::note_trouble(e.into());
    }
}

pub fn check(data: &str, passcode: &str) -> R<()> {
    records::bind(data)?;
    Ok(keybox::check_pin(passcode)?)
}

pub enum Recovery<'a> {
    Words(&'a str),
    KeyFile { bytes: &'a [u8], file_passcode: &'a str },
    Key(&'a Secret),
}

pub fn recover(data: &str, by: Recovery<'_>, new_passcode: &str, again: &str) -> R<()> {
    records::bind(data)?;
    if keybox::state()? == keybox::State::Absent {
        return Err(Fault::from(F::known(Known::KeyboxMissing, String::new())));
    }
    rules::twice(new_passcode, again).map_err(Fault::Rule)?;
    match by {
        Recovery::Words(p) => crate::identity::recover_with(&crate::identity::from_words(p)?, new_passcode)?,
        Recovery::Key(k) => by_key(k, new_passcode)?,
        Recovery::KeyFile { bytes, file_passcode } => by_key(&crate::keyfile::accept(bytes, file_passcode)?.key, new_passcode)?,
    }
    opened();
    Ok(())
}

fn by_key(k: &Secret, new_passcode: &str) -> R<()> {
    crate::key::recover_with(k, new_passcode).map_err(|e| match e.which() {
        Some(Known::RecoveryNoMatch | Known::RecoveryNotPrimary) => Fault::from(F::known(Known::RecoveryNoMatch, String::new())).other_key(k.address().map(|a| a.hex()).unwrap_or_default()),
        _ => Fault::from(e),
    })
}

pub fn passcode(data: &str, current: &str, next: &str, again: &str) -> R<()> {
    rules::twice(next, again).map_err(Fault::Rule)?;
    records::bind(data)?;
    crate::pens::machine()?;
    keybox::change_pin(current, next)?;
    Ok(())
}

pub fn lock_now() {
    keybox::lock();
}

pub(crate) fn open_phrase(data: &str, address: &str) -> R<String> {
    records::bind(data)?;
    let (row, _) = records::seat_of(address)?;
    let reg = crate::register::read()?.unwrap_or_default();
    Ok(crate::identity::words_of(&reg, &row.id)?.iter().map(|w| w.expose().to_string()).collect::<Vec<_>>().join(" "))
}

pub fn exists(data: &str) -> bool {
    records::bind(data).is_ok_and(|m| m.join(crate::places::keybox_file()).exists())
}

pub fn readable(data: &str) -> R<()> {
    records::bind(data)?;
    keybox::state().map(|_| ()).map_err(Fault::from)
}

pub fn count(data: &str) -> R<usize> {
    records::bind(data)?;
    match read(data) {
        Ok(v) => Ok(v.identities.len()),
        Err(Fault::Locked) => Ok(keybox::slot_count()?),
        Err(e) => Err(e),
    }
}

pub fn wrong_count(data: &str) -> R<u32> {
    records::bind(data)?;
    Ok(u32::try_from(keybox::WRONG_LIMIT.saturating_sub(keybox::tries_left()?)).unwrap_or(u32::MAX))
}

pub fn gate(data: &str) -> R<(&'static str, u32)> {
    records::bind(data)?;
    let max = chelek_literals::constants::PASSCODE_MAX_ATTEMPTS;
    match keybox::state()? {
        keybox::State::Absent => Err(Fault::from(F::known(Known::KeyboxMissing, String::new()))),
        keybox::State::LockedOut => Ok((seam::GATE_DEAD, max)),
        keybox::State::Open => Ok((seam::GATE_OPEN, 0)),
        keybox::State::Locked { .. } => {
            let wrong = wrong_count(data)?;
            Ok((if wrong >= max { seam::GATE_DEAD } else { seam::GATE_LOCKED }, wrong))
        }
    }
}
