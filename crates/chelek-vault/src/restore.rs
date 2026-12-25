use chelek_store::exports::{self, What};

use crate::session::{need_open, Session};
use crate::vault;
use crate::vfault::{Fault, R};
use crate::{keyfile, seam};

fn asked(s: &Session, passcode: &str) -> R<String> {
    need_open(s)?;
    let data = s.data().to_string();
    vault::check(&data, passcode)?;
    Ok(data)
}

pub fn show_words(s: &Session, passcode: &str, address: &str) -> R<String> {
    vault::open_phrase(&asked(s, passcode)?, address)
}

pub fn show_key(s: &Session, passcode: &str, address: &str) -> R<String> {
    let mut key = Some(held(&asked(s, passcode)?, address)?);
    crate::key::reveal_once(&mut key).ok_or_else(|| Fault::NoIdentity(address.to_string()))
}

pub fn key_file(s: &Session, passcode: &str, address: &str, file_passcode: &str, again: &str) -> R<(String, Vec<u8>)> {
    crate::rules::file_passcode(file_passcode, again).map_err(Fault::Rule)?;
    keyfile::need_password(file_passcode)?;
    let key = held(&asked(s, passcode)?, address)?;
    Ok((seam::keyfile_name(address), keyfile::write(&key, file_passcode)?))
}

pub fn key_file_to(s: &Session, passcode: &str, address: &str, file_passcode: &str, again: &str, path: &str) -> R<()> {
    let (_, bytes) = key_file(s, passcode, address, file_passcode, again)?;
    new_file(path, &bytes)?;
    keyfile::landed(path, address)?;
    let (row, seat) = crate::records::seat_of(address)?;
    if row.current(seat).is_some_and(|a| a.hex().eq_ignore_ascii_case(address)) {
        crate::register::change(|reg| crate::identity::mark(reg, &row.id, false, true, Some(path)))?;
    }
    Ok(())
}

pub fn words_to(s: &Session, passcode: &str, address: &str, path: &str, now: u64) -> R<()> {
    let mut text = show_words(s, passcode, address)?;
    text.push('\n');
    let done = written_out(path, text.as_bytes(), What::Words, now);
    chelek_os::wipe_string(&mut text);
    done
}

pub fn fresh_words_to(phrase: &str, path: &str, now: u64) -> R<()> {
    written_out(path, format!("{phrase}\n").as_bytes(), What::Words, now)
}

fn written_out(path: &str, bytes: &[u8], what: What, now: u64) -> R<()> {
    unwritten(path)?;
    let machine = crate::home::machine_dir()?;
    let key = crate::keybox::local_key()?;
    let row = [(path.to_string(), what, chelek::hexfmt::encode(&chelek::cryptox::sha256(bytes)))];
    exports::note_all(&machine, &key, &row, now)?;
    let done = new_file(path, bytes);
    if done.is_err() {
        let _ = exports::forget(&machine, &key, &row);
    }
    done
}

fn unwritten(path: &str) -> R<()> {
    if std::fs::symlink_metadata(path).is_ok() {
        return Err(Fault::from(crate::fault::Fault::known(crate::fault::Known::VExists, path.to_string())));
    }
    Ok(())
}

fn new_file(path: &str, bytes: &[u8]) -> R<()> {
    let at = std::path::Path::new(path);
    unwritten(path)?;
    if let Some(d) = at.parent() {
        chelek_store::atomic::mkdirs(&d.to_string_lossy())?;
    }
    Ok(chelek_store::atomic::write_atomic(path, bytes)?)
}

fn held(data: &str, address: &str) -> R<crate::key::Secret> {
    crate::records::bind(data)?;
    let (row, seat) = crate::records::seat_of(address)?;
    let want = crate::key::Address::parse(address).ok_or_else(|| Fault::NoIdentity(address.to_string()))?;
    if row.away(seat) && row.current(seat) == Some(want) {
        return Err(crate::sign::away());
    }
    crate::key::load_at(&crate::places::key_slot(&want))?.ok_or_else(|| Fault::from(crate::fault::Fault::known(crate::fault::Known::KeyNotStored, address.to_string())))
}

pub fn first_from_backup(data: &str, file: &str, password: &str, passcode: &str) -> R<crate::backup::Restored> {
    chelek_store::atomic::mkdirs(data)?;
    crate::records::bind(data)?;
    if vault::exists(data) && crate::keybox::state()? != crate::keybox::State::Absent {
        return Err(Fault::Exists(format!("{data} 里已经有一本密钥库了;要用备份换掉它,从锁屏或设置里恢复")));
    }
    crate::keybox::set_pin(passcode)?;
    let done = crate::backup::restore(std::path::Path::new(file), password, crate::backup::From::FirstRun);
    if done.is_err() {
        crate::keybox::reset_empty()?;
    }
    vault::lock_now();
    Ok(done?)
}

pub fn from_backup(s: &mut Session, passcode: &str, file: &str, password: &str) -> R<crate::backup::Restored> {
    let data = asked(s, passcode)?;
    for row in crate::register::read()?.unwrap_or_default().rows {
        if crate::accounts::rotating(&row)? {
            return Err(crate::accounts::half_changed());
        }
    }
    let done = crate::backup::restore(std::path::Path::new(file), password, crate::backup::From::Settings(passcode))?;
    vault::lock_now();
    crate::tokens::forget(&data);
    crate::local::forget_labels();
    s.unlock(passcode)?;
    Ok(done)
}

pub fn from_backup_locked(data: &str, file: &str, password: &str, passcode: &str, again: &str) -> R<crate::backup::Restored> {
    crate::rules::twice(passcode, again).map_err(Fault::Rule)?;
    crate::records::bind(data)?;
    let done = crate::backup::restore(std::path::Path::new(file), password, crate::backup::From::Locked(passcode))?;
    vault::lock_now();
    crate::tokens::forget(data);
    crate::local::forget_labels();
    Ok(done)
}

pub fn file_name(address: &str) -> String {
    seam::keyfile_name(address)
}
