use crate::enrol::{self, Landed};
use crate::fault::{Fault as F, Known};
use crate::identity::{Kind, Registry, Row};
use crate::key::Address;
use crate::keybox;
use crate::office::ChainSays;
use crate::places::{key_slot, seed_next_slot, seed_slot};
use crate::records;
use crate::roles::Role;
use crate::session::{need_open, Session};
use crate::vault::{self, Brought, Identity, Source, Vault};
use crate::vfault::{Fault, R};

const SEAT: Role = Role::Person;

pub fn primary(v: &Vault) -> Option<&Identity> {
    v.identities.iter().find(|i| i.primary)
}

pub fn active(data: &str) -> R<Option<String>> {
    records::bind(data)?;
    Ok(crate::register::now_row_listed()?.and_then(|(row, _)| row.current(SEAT)).map(|a| a.hex()))
}

pub fn switch(data: &str, address: &str) -> R<String> {
    let v = vault::read(data)?;
    let want = find(&v, address)?;
    let id = want.id.clone();
    let (row, _) = records::seat_of(address)?;
    if let Some(h) = row.home(SEAT) {
        crate::pens::unwritten(&h)?;
    }
    crate::register::change(|reg| crate::identity::switch(reg, &id, SEAT))?;
    Ok(want.address.clone())
}

pub fn find<'a>(v: &'a Vault, address: &str) -> R<&'a Identity> {
    v.identities.iter().find(|i| i.address.eq_ignore_ascii_case(address)).ok_or_else(|| Fault::NoIdentity(format!("身份表上没有 {address}")))
}

pub fn rename(s: &Session, address: &str, label: &str) -> R<()> {
    let v = s.vault()?;
    let id = find(&v, address)?.id.clone();
    crate::register::change(|reg| crate::identity::rename(reg, &id, label.trim()))?;
    Ok(())
}

pub struct Added {
    pub address: String,
    pub id: String,
    pub phrase: Option<String>,
    pub landed: Landed,
}

pub fn add(s: &Session, label: &str, named: bool, source: Source<'_>, says: &[ChainSays]) -> R<Added> {
    brought_in(s, label, named, source, says, false)
}

fn brought_in(s: &Session, label: &str, named: bool, source: Source<'_>, says: &[ChainSays], anew: bool) -> R<Added> {
    need_open(s)?;
    records::bind(s.data())?;
    let made_here = matches!(source, Source::Fresh);
    let brought = vault::brought(source)?;
    let (row, landed) = file(&brought, label, named, says, anew)?;
    let phrase = if made_here { brought.phrase() } else { None };
    Ok(Added { address: row.current(SEAT).map(|a| a.hex()).unwrap_or_default(), id: row.id, phrase, landed })
}

pub(crate) fn file(b: &Brought, label: &str, named: bool, says: &[ChainSays], anew: bool) -> R<(Row, Landed)> {
    let label = label.trim().to_string();
    let (row, landed) = crate::register::change(|reg| {
        let typed = if named { label.as_str() } else { "" };
        let (row, landed) = match b {
            Brought::Words { fresh, made_here } => enrol::words(reg, fresh, !made_here, typed, says, anew)?,
            Brought::Key { key, from_file } => enrol::key(reg, key, *from_file, typed, says)?,
        };
        if label.is_empty() || matches!(landed.done, enrol::Done::Twin(_)) || (!named && landed.done == enrol::Done::Updated) {
            return Ok((row, landed));
        }
        if named {
            return Ok((crate::identity::rename(reg, &row.id, &label)?, landed));
        }
        let at = reg.rows.iter_mut().find(|r| r.id == row.id).ok_or_else(|| F::known(Known::NoIdentity, row.id.clone()))?;
        at.label = label.clone();
        Ok((at.clone(), landed))
    })?;
    Ok((row, landed))
}

pub fn check(data: &str, address: &str, says: &[ChainSays]) -> R<(Row, Landed)> {
    records::bind(data)?;
    let (row, _) = records::seat_of(address)?;
    Ok(crate::register::change(|reg| enrol::check(reg, &row.id, says))?)
}

pub fn remove(s: &Session, address: &str) -> R<Option<String>> {
    let v = s.vault()?;
    let id = find(&v, address)?.id.clone();
    let (row, _) = records::seat_of(address)?;
    if rotating(&row)? {
        return Err(half_changed());
    }
    crate::register::change(|reg| crate::identity::delete(reg, &id, false))?;
    active(s.data())
}

pub fn set_primary(s: &mut Session, address: &str, passcode: &str) -> R<()> {
    let v = s.vault()?;
    let id = find(&v, address)?.id.clone();
    vault::check(s.data(), passcode)?;
    crate::rekey::set_primary(&id, passcode)?;
    s.opened()
}

pub fn new_primary(s: &mut Session, label: &str, named: bool, phrase: Option<&str>, passcode: &str, says: &[ChainSays]) -> R<Added> {
    vault::check(s.data(), passcode)?;
    let was = crate::register::read()?.and_then(|r| r.current.clone());
    let added = brought_in(s, label, named, phrase.map_or(Source::Fresh, Source::Words), says, true)?;
    let id = added.id.clone();
    if let Err(e) = crate::rekey::set_primary(&id, passcode) {
        let undone = crate::register::change(|reg| {
            crate::identity::delete(reg, &id, true)?;
            if let Some(c) = was.clone().filter(|c| reg.find(&c.0).is_some()) {
                reg.current = Some(c);
            }
            Ok(())
        });
        let e: Fault = e.into();
        return Err(match undone {
            Ok(_) => e,
            Err(u) => Fault::Vault(format!("{}:{};新身份没撤回:{}", e.name(), e.detail(), u.raw())),
        });
    }
    s.opened()?;
    Ok(added)
}

pub fn who(data: &str) -> R<String> {
    if let Some(a) = active(data)? {
        return Ok(a);
    }
    let v = vault::read(data)?;
    primary(&v).or_else(|| v.identities.first()).map(|i| i.address.clone()).ok_or_else(|| Fault::NoIdentity("本机还没有身份".into()))
}

pub fn rows(v: &Vault, active: Option<&str>) -> Vec<chelek_literals::json::Out> {
    use chelek_literals::json::Out;
    v.identities
        .iter()
        .map(|i| {
            let mut m = vec![
                ("address", Out::S(i.address.clone())),
                ("createdAt", Out::S(i.created.clone())),
                ("current", Out::B(active.is_some_and(|a| a.eq_ignore_ascii_case(&i.address)))),
                ("kind", Out::S(i.kind.word().to_string())),
                ("label", Out::S(i.label.clone())),
                ("primary", Out::B(i.primary)),
                ("root", Out::S(i.root.clone())),
                ("former", Out::A(i.former.iter().cloned().map(Out::S).collect())),
                ("away", Out::B(i.away)),
                ("unchecked", Out::B(i.unchecked)),
            ];
            if let Some(g) = i.derived {
                m.push(("generation", Out::N(u64::from(g))));
            }
            Out::O(m)
        })
        .collect()
}

pub fn derived(s: &Session, address: &str, generation: u32) -> R<(String, String)> {
    need_open(s)?;
    let path = crate::derive::path_of(generation)?;
    let mut phrase = vault::open_phrase(s.data(), address)?;
    let e = crate::words::entropy(&phrase);
    chelek_os::wipe_string(&mut phrase);
    let mut e = e?;
    let key = crate::derive::at(&e, &path);
    chelek_os::wipe(&mut e);
    let a = key?.address().ok_or_else(|| Fault::Vault("派生不出地址".into()))?;
    Ok((a.hex(), path))
}

pub fn next_key(s: &Session, address: &str, used: &[Address]) -> R<(String, u32)> {
    need_open(s)?;
    let id = in_office(s.data(), address)?.id;
    Ok(crate::register::change(|reg| {
        let row = listed(reg, &id)?;
        let o = row.office(SEAT).ok_or_else(|| F::known(Known::NoIdentity, id.clone()))?;
        let e = seed(&row)?;
        if let Some(n) = o.next.map(Address) {
            return generation_of(&e, n).map(|g| (n.hex(), g)).ok_or_else(under_way);
        }
        let mut g = o.derived.unwrap_or(0) + 1;
        let (a, k) = loop {
            let k = crate::key::derived(&e.0, g)?;
            match k.address() {
                Some(a) if !reg.rows.iter().any(|r| r.knows(a)) && !used.contains(&a) => break (a, k),
                _ => g += 1,
            }
        };
        crate::key::install_at(&key_slot(&a), &k)?;
        crate::identity::set_next(reg, &id, SEAT, Some(a))?;
        Ok((a.hex(), g))
    })?)
}

pub fn next_words(s: &Session, address: &str) -> R<(String, String)> {
    need_open(s)?;
    let id = in_office(s.data(), address)?.id;
    let pending = seed_next_slot(&id);
    Ok(crate::register::change(|reg| {
        let next = listed(reg, &id)?.office(SEAT).and_then(|o| o.next).map(Address);
        if let Some(n) = next {
            let e = held_words(&pending)?.filter(|e| first_of(e).ok().flatten() == Some(n)).ok_or_else(under_way)?;
            return Ok((n.hex(), crate::cryptx::phrase_of(&e.0)));
        }
        let f = crate::identity::fresh()?;
        let k = crate::key::derived(f.entropy(), 0)?;
        let a = k.address().ok_or_else(|| F::known(Known::KeyMalformed, pending.clone()))?;
        crate::key::install_at(&key_slot(&a), &k)?;
        keybox::put(&pending, f.entropy())?;
        crate::identity::set_next(reg, &id, SEAT, Some(a))?;
        Ok((a.hex(), crate::cryptx::phrase_of(f.entropy())))
    })?)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Cut {
    Sealed,
    Listed,
}

pub fn hand_over(data: &str, address: &str) -> R<Row> {
    hand_over_with(data, address, &mut |_| Ok(()))
}

pub fn hand_over_with(data: &str, address: &str, step: &mut dyn FnMut(Cut) -> Result<(), F>) -> R<Row> {
    records::bind(data)?;
    let id = records::seat_of(address)?.0.id;
    crate::register::change(|reg| {
        let row = listed(reg, &id)?;
        let next = row.office(SEAT).and_then(|o| o.next).map(Address).ok_or_else(|| F::known(Known::NoIdentity, format!("{id} 没有待接任的钥")))?;
        let words = match held_words(&seed_next_slot(&id))? {
            Some(e) if first_of(&e)? == Some(next) => Some(e),
            _ => None,
        };
        let derived = if words.is_some() { Some(0) } else { generation_of(&seed(&row)?, next) };
        let mut to = reg.clone();
        if words.is_some() {
            let at = to.rows.iter_mut().find(|r| r.id == id).ok_or_else(|| F::known(Known::NoIdentity, id.clone()))?;
            at.person_office = at.office(SEAT);
            at.keys.kind = Kind::Words;
        }
        let row = crate::identity::take_office(&mut to, &id, SEAT, derived)?;
        enrol::seal_as(&row, words.as_ref().map(|w| &w.0))?;
        step(Cut::Sealed)?;
        *reg = to;
        Ok(())
    })?;
    step(Cut::Listed)?;
    Ok(crate::register::change(|reg| settled(reg, &id))?)
}

pub fn settle_all() -> R<()> {
    let left = |reg: &Registry| -> Result<Vec<String>, F> {
        let mut out = Vec::new();
        for r in reg.rows.iter().filter(|r| r.office(SEAT).is_some_and(|o| o.next.is_none())) {
            if keybox::present(&seed_next_slot(&r.id))? {
                out.push(r.id.clone());
            }
        }
        Ok(out)
    };
    if left(&crate::register::read()?.unwrap_or_default())?.is_empty() {
        return Ok(());
    }
    crate::register::change_listed(|reg| {
        for id in left(reg)? {
            settled(reg, &id)?;
        }
        Ok(())
    })?;
    Ok(())
}

fn settled(reg: &mut Registry, id: &str) -> Result<Row, F> {
    let pending = seed_next_slot(id);
    let row = listed(reg, id)?;
    let Some(e) = held_words(&pending)? else {
        enrol::seal(&row)?;
        return Ok(row);
    };
    let ours = first_of(&e)? == row.current(SEAT);
    if ours {
        keybox::put(&seed_slot(id), &e.0)?;
        enrol::seal(&row)?;
        if let Some(at) = reg.rows.iter_mut().find(|r| r.id == id) {
            at.backed_words = false;
        }
    }
    keybox::drop_item(&pending)?;
    listed(reg, id)
}

fn listed(reg: &Registry, id: &str) -> Result<Row, F> {
    reg.find(id).cloned().ok_or_else(|| F::known(Known::NoIdentity, id.to_string()))
}

fn first_of(e: &Words) -> Result<Option<Address>, F> {
    Ok(crate::key::derived(&e.0, 0)?.address())
}

fn generation_of(e: &Words, key: Address) -> Option<u32> {
    (0..=crate::family::GENERATION_LAST).find(|g| crate::key::derived(&e.0, *g).ok().and_then(|k| k.address()) == Some(key))
}

fn under_way() -> F {
    F::known(Known::VPrecheck, "rotation · 换钥尚未完成".to_string())
}

pub fn half_changed() -> Fault {
    Fault::from(under_way())
}

pub fn rotating(row: &Row) -> R<bool> {
    Ok(row.office(SEAT).is_some_and(|o| o.next.is_some()) || keybox::present(&seed_next_slot(&row.id))?)
}

struct Words([u8; crate::family::ENTROPY_BYTES]);

impl Drop for Words {
    fn drop(&mut self) {
        chelek_os::wipe(&mut self.0);
    }
}

fn held_words(slot: &str) -> Result<Option<Words>, F> {
    let Some(mut raw) = keybox::get(slot)? else { return Ok(None) };
    let got = <[u8; crate::family::ENTROPY_BYTES]>::try_from(raw.as_slice());
    chelek_os::wipe(&mut raw);
    got.map(|e| Some(Words(e))).map_err(|_| F::known(Known::KeyMalformed, slot.to_string()))
}

fn seed(row: &Row) -> Result<Words, F> {
    if row.kind() != Kind::Words {
        return Err(F::known(Known::NoWords, row.id.clone()));
    }
    held_words(&seed_slot(&row.id))?.ok_or_else(|| F::known(Known::KeychainMissing, seed_slot(&row.id)))
}

fn in_office(data: &str, key: &str) -> R<Row> {
    records::bind(data)?;
    let (row, seat) = records::seat_of(key)?;
    if row.away(seat) {
        return Err(crate::sign::away());
    }
    if !row.current(seat).is_some_and(|a| a.hex().eq_ignore_ascii_case(key)) {
        return Err(Fault::NoIdentity(format!("{key} 不是现行钥")));
    }
    Ok(row)
}
