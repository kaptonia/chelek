use crate::fault::{Fault, Known};
use crate::identity::{self, Fresh, Keys, Kind, Office, Registry, Row};
use crate::key::{Address, Secret};
use crate::keybox::{self};
use crate::office::{judge, ChainSays, Found, InHand, Judged, Listed, Seen};
use crate::places::{key_slot, seed_slot};
use crate::roles::Role;

const SEAT: Role = Role::Person;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Done {
    Added,
    Updated,
    Same,
    Twin(String),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Landed {
    pub done: Done,
    pub judged: Judged,
}

struct Brought {
    keys: Vec<(Address, Option<u32>, Secret)>,
    words: Option<Entropy>,
}

struct Entropy([u8; crate::family::ENTROPY_BYTES]);

impl Drop for Entropy {
    fn drop(&mut self) {
        chelek_os::wipe(&mut self.0);
    }
}

fn malformed() -> Fault {
    Fault::known(Known::KeyMalformed, crate::lang::both_of(|| crate::lang::t(crate::lang::Key::Tail013).to_string()))
}

fn derived(e: &Entropy, g: u32) -> Result<(Address, Option<u32>, Secret), Fault> {
    let s = crate::key::derived(&e.0, g)?;
    Ok((s.address().ok_or_else(malformed)?, Some(g), s))
}

fn ladder(e: &Entropy, says: &[ChainSays], whole: bool) -> Result<Vec<(Address, Option<u32>, Secret)>, Fault> {
    let mut out = vec![derived(e, 0)?];
    let first = out[0].0;
    let moved = says.iter().any(|c| matches!(c.seen, Seen::Both { current, .. } if current != first));
    if moved || whole {
        for g in 1..=crate::family::GENERATION_LAST {
            out.push(derived(e, g)?);
        }
    }
    Ok(out)
}

fn entropy_of(id: &str) -> Result<Option<Entropy>, Fault> {
    let Some(mut raw) = keybox::get(&seed_slot(id))? else { return Ok(None) };
    let got = <[u8; crate::family::ENTROPY_BYTES]>::try_from(raw.as_slice());
    chelek_os::wipe(&mut raw);
    got.map(|e| Some(Entropy(e))).map_err(|_| Fault::known(Known::KeyMalformed, seed_slot(id)))
}

fn known(row: &Row) -> Vec<Address> {
    let o = row.office(SEAT);
    let mut out = vec![row.keys.addr];
    for a in o.iter().flat_map(|o| o.former.iter().copied().chain([o.current])).map(Address) {
        if !out.contains(&a) {
            out.push(a);
        }
    }
    out
}

fn in_order(had: &Row, b: &Brought) -> Result<Vec<InHand>, Fault> {
    let Some(o) = had.office(SEAT) else { return Ok(Vec::new()) };
    let now = Address(o.current);
    let older = known(had);
    let gen_of = |a: Address| b.keys.iter().find(|(k, _, _)| *k == a).and_then(|(_, g, _)| *g);
    let own_words = if b.words.is_some() || had.kind() != Kind::Words { None } else { entropy_of(&had.id)? };
    let own_gen = |a: Address| -> Result<Option<u32>, Fault> {
        let Some(e) = &own_words else { return Ok(None) };
        for g in 0..=crate::family::GENERATION_LAST {
            if derived(e, g)?.0 == a {
                return Ok(Some(g));
            }
        }
        Ok(None)
    };
    let current_in_words = gen_of(now).filter(|_| b.words.is_some());
    let superseded = b.words.is_some() && current_in_words.is_none() && b.keys.iter().any(|(k, _, _)| older.contains(k));
    let mut ranked: Vec<((u8, u8, usize), InHand)> = Vec::new();
    for (i, key) in older.iter().copied().enumerate() {
        let brought = b.keys.iter().any(|(k, _, _)| *k == key);
        let derived = gen_of(key).or(if key == now { o.derived } else { None });
        let rank = match gen_of(key) {
            _ if key == now => (1, 0, 0),
            _ if key == had.keys.addr => (0, 0, 0),
            Some(g) if superseded => (0, 1, g as usize),
            Some(g) => (0, 3, g as usize),
            None => (0, 2, i),
        };
        ranked.push((rank, InHand { key, derived, here: brought || keybox::present(&key_slot(&key))? }));
    }
    for (key, g, _) in b.keys.iter().filter(|(k, _, _)| !older.contains(k)) {
        let at = g.map_or(0, |g| g as usize);
        let rank = match (current_in_words, *g) {
            (Some(c), Some(g)) if g < c => (0, 3, at),
            _ if superseded => (0, 1, at),
            (None, None) => match (own_gen(*key)?, o.derived) {
                (Some(g), Some(c)) if g > c => (2, 0, g as usize),
                (Some(g), Some(_)) => (0, 3, g as usize),
                (Some(g), None) => (0, 1, g as usize),
                _ => (2, 1, 0),
            },
            _ => (2, 0, at),
        };
        ranked.push((rank, InHand { key: *key, derived: *g, here: true }));
    }
    ranked.sort_by_key(|(r, _)| *r);
    Ok(ranked.into_iter().map(|(_, h)| h).collect())
}

fn judged_of(asked: Address, had: &Row, b: &Brought, says: &[ChainSays]) -> Result<Judged, Fault> {
    let own = known(had);
    let current = had.current(SEAT).unwrap_or(had.keys.addr);
    Ok(judge(asked, Some(Listed { root: had.keys.addr, current, own: &own }), &in_order(had, b)?, says))
}

fn changing(row: &Row) -> bool {
    row.office(SEAT).is_some_and(|o| o.next.is_some())
}

fn joins(had: Option<&Row>, b: &Brought, f: &Found) -> Vec<Address> {
    let named = |a: Address| a == f.current || f.behind.iter().any(|(_, k)| *k == a);
    let ours = b.keys.iter().any(|(a, g, _)| *a == f.current && (g.is_some() || b.words.is_none()));
    let last = b.keys.iter().filter(|(a, _, _)| named(*a) || had.is_some_and(|r| r.knows(*a))).filter_map(|(_, g, _)| *g).max();
    let first = b.keys.first().map(|(a, _, _)| *a);
    let counts = |a: Address, g: Option<u32>| match (g, last) {
        _ if Some(a) == first || a == f.root || named(a) || had.is_some_and(|r| r.knows(a)) => true,
        _ if ours => used(f, g),
        (Some(g), Some(last)) => g <= last,
        _ => false,
    };
    b.keys.iter().filter(|(a, g, _)| counts(*a, *g)).map(|(a, _, _)| *a).collect()
}

fn twin_of(reg: &Registry, had: &Row, keys: &[Address]) -> Option<String> {
    reg.rows.iter().filter(|r| r.id != had.id).find(|r| keys.iter().any(|a| r.knows(*a))).map(|r| r.id.clone())
}

fn twinned(reg: &mut Registry, had: &Row, b: &Brought, judged: &Judged) -> Result<Option<(Row, Done)>, Fault> {
    let mut keys = known(had);
    match judged {
        Judged::Found(f) if !changing(had) => {
            keys.extend([f.root, f.current]);
            keys.extend(joins(Some(had), b, f));
        }
        _ => keys.extend(b.keys.first().map(|(a, _, _)| *a)),
    }
    let Some(other) = twin_of(reg, had, &keys) else { return Ok(None) };
    let row = identity::set_unchecked(reg, &had.id, SEAT, true)?;
    Ok(Some((row, Done::Twin(other))))
}

pub fn words(reg: &mut Registry, f: &Fresh, brought_in: bool, label: &str, says: &[ChainSays], anew: bool) -> Result<(Row, Landed), Fault> {
    let e = Entropy(*f.entropy());
    let keys = ladder(&e, says, reg.rows.iter().any(|r| r.away(SEAT)))?;
    let b = Brought { keys, words: Some(e) };
    if let Some(had) = anew.then(|| here_already(reg, &b, says)).transpose()?.flatten() {
        return Err(Fault::known(Known::VExists, had.id));
    }
    land(reg, b, label, says, brought_in, false)
}

pub fn key(reg: &mut Registry, s: &Secret, backed_file: bool, label: &str, says: &[ChainSays]) -> Result<(Row, Landed), Fault> {
    let a = s.address().ok_or_else(malformed)?;
    land(reg, Brought { keys: vec![(a, None, s.again())], words: None }, label, says, false, backed_file)
}

fn row_of(reg: &Registry, b: &Brought, first: Address, judged: &Judged) -> Option<Row> {
    let by = |a: Address| reg.rows.iter().find(|r| r.knows(a)).cloned();
    by(first).or_else(|| match judged {
        Judged::Found(f) => by(f.root).or_else(|| by(f.current)).or_else(|| joins(None, b, f).into_iter().find_map(by)),
        _ => None,
    })
}

fn judged_afresh(b: &Brought, says: &[ChainSays]) -> Result<(Address, Judged), Fault> {
    let first = b.keys.first().map(|(a, _, _)| *a).ok_or_else(malformed)?;
    let fresh: Vec<InHand> = b.keys.iter().map(|(a, g, _)| InHand { key: *a, derived: *g, here: true }).collect();
    Ok((first, judge(first, None, &fresh, says)))
}

fn here_already(reg: &Registry, b: &Brought, says: &[ChainSays]) -> Result<Option<Row>, Fault> {
    let (first, judged) = judged_afresh(b, says)?;
    Ok(row_of(reg, b, first, &judged))
}

fn land(reg: &mut Registry, b: Brought, label: &str, says: &[ChainSays], words: bool, file: bool) -> Result<(Row, Landed), Fault> {
    let (first, judged) = judged_afresh(&b, says)?;
    let Some(had) = row_of(reg, &b, first, &judged) else {
        identity::name_free(reg, label, None)?;
        let made_here = b.words.is_some() && !words;
        let row = added(reg, b, first, &judged, words, file, made_here)?;
        return Ok((row, Landed { done: Done::Added, judged }));
    };
    let judged = judged_of(first, &had, &b, says)?;
    if let Some((row, done)) = twinned(reg, &had, &b, &judged)? {
        return Ok((row, Landed { done, judged }));
    }
    let typed = b.words.as_ref().map(|e| Entropy(e.0));
    let (row, filled) = settled(reg, &had, b, &judged)?;
    if !filled && same_keys(&had, &row) {
        let label = label.trim();
        return Err(if !label.is_empty() && label != had.label { Fault::known(Known::IdentityHereAs, format!("{} · {}", first.hex(), had.label)) } else { Fault::known(Known::IdentityExists, first.hex()) });
    }
    let at = reg.rows.iter_mut().find(|r| r.id == row.id).ok_or_else(|| Fault::known(Known::NoIdentity, row.id.clone()))?;
    at.backed_words |= words && same_words(&row.id, typed.as_ref())?;
    at.backed_file |= file && at.current(SEAT) == Some(first);
    let row = at.clone();
    identity::verify_back(&row)?;
    reg.current = Some((row.id.clone(), SEAT));
    Ok((row, Landed { done: Done::Updated, judged }))
}

fn same_keys(a: &Row, b: &Row) -> bool {
    let bare = |r: &Row| r.office(SEAT).map(|o| Office { unchecked: false, ..o });
    a.keys == b.keys && bare(a) == bare(b)
}

fn install(b: &Brought, keep: impl Fn(Address, Option<u32>) -> bool) -> Result<bool, Fault> {
    let mut filled = false;
    for (a, _, s) in b.keys.iter().filter(|(a, g, _)| keep(*a, *g)) {
        let slot = key_slot(a);
        if !keybox::present(&slot)? {
            crate::key::install_at(&slot, s)?;
            filled = true;
        }
    }
    Ok(filled)
}

fn office_of(f: &Found, held: &[Address]) -> Office {
    let former = held.iter().copied().filter(|k| *k != f.root && *k != f.current).map(|k| k.0).collect();
    Office { derived: f.derived, former, away: f.away, unchecked: !f.unread.is_empty(), ..Office::root(f.current.0, None) }
}

fn used(f: &Found, g: Option<u32>) -> bool {
    match (g, f.derived) {
        (Some(g), Some(now)) => g <= now,
        (Some(g), None) => g == 0,
        (None, _) => true,
    }
}

fn added(reg: &mut Registry, b: Brought, first: Address, judged: &Judged, words: bool, file: bool, made_here: bool) -> Result<Row, Fault> {
    let kind = if b.words.is_some() { Kind::Words } else { Kind::Existing };
    let plain = b.words.is_some().then_some(0);
    let (root, office) = match judged {
        Judged::Found(f) => {
            let held = joins(None, &b, f);
            (f.root, office_of(f, &held))
        }
        Judged::Split { .. } => (first, Office { unchecked: true, ..Office::root(first.0, plain) }),
        Judged::Unchecked { unread } => (first, Office { unchecked: !unread.is_empty() || !made_here, ..Office::root(first.0, plain) }),
    };
    let id = root.hex();
    let keys = Keys { kind, addr: root };
    let row = Row {
        person_home: crate::home::identity_home(&id, SEAT)?.display().to_string(),
        id,
        keys,
        person_office: (office != Office::root(root.0, plain)).then_some(office),
        backed_words: words,
        backed_file: file && !row_away(judged),
        backup_at: identity::NO_BACKUP_AT.to_string(),
        label: identity::NO_LABEL.to_string(),
        created: identity::stamp(),
        network: None,
        unread_network: None,
        last_seat: None,
    };
    if let Some(e) = &b.words {
        keybox::put(&seed_slot(&row.id), &e.0)?;
    }
    install(&b, |a, _| row.knows(a))?;
    seal(&row)?;
    identity::verify_back(&row)?;
    crate::records::lay_seats(&row)?;
    identity::enroll(reg, row)
}

fn row_away(j: &Judged) -> bool {
    matches!(j, Judged::Found(f) if f.away)
}

fn from_register(had: &Row, b: &Brought) -> Option<Found> {
    let o = had.office(SEAT).filter(|o| o.away)?;
    let (current, derived, _) = b.keys.iter().find(|(a, _, _)| a.0 == o.current)?;
    Some(Found { root: had.keys.addr, current: *current, derived: *derived, away: false, behind: Vec::new(), unread: Vec::new() })
}

fn settled(reg: &mut Registry, had: &Row, b: Brought, judged: &Judged) -> Result<(Row, bool), Fault> {
    let id = had.id.as_str();
    let told = match judged {
        _ if changing(had) => None,
        Judged::Found(f) => Some((f.clone(), !f.unread.is_empty())),
        _ => from_register(had, &b).map(|f| (f, had.office(SEAT).is_some_and(|o| o.unchecked))),
    };
    let Some((f, unchecked)) = told else {
        let mut filled = install(&b, |a, _| had.knows(a))?;
        if let (Some(e), Kind::Words, None) = (&b.words, had.kind(), entropy_of(id)?) {
            keybox::put(&seed_slot(id), &e.0)?;
            filled = true;
        }
        if filled {
            seal(had)?;
        }
        return Ok((had.clone(), filled));
    };
    let f = &f;
    let ours = b.keys.iter().any(|(a, g, _)| *a == f.current && (g.is_some() || b.words.is_none()));
    let new_words = match &b.words {
        Some(e) if ours && !same_words(id, Some(e))? => Some(e),
        _ => None,
    };
    let brought = joins(Some(had), &b, f);
    let mut filled = install(&b, |a, _| brought.contains(&a))?;
    if let Some(e) = new_words {
        keybox::put(&seed_slot(id), &e.0)?;
        filled = true;
    }
    let kind = if new_words.is_some() { Kind::Words } else { had.kind() };
    let derived = match (f.away, b.words.is_some() && ours) {
        (true, _) => None,
        (false, true) => f.derived,
        (false, false) => generation_here(id, kind, f.current)?,
    };
    let mut former = brought;
    if had.keys.addr != f.root {
        former.push(had.keys.addr);
    }
    {
        let row = reg.rows.iter_mut().find(|r| r.id == had.id).ok_or_else(|| Fault::known(Known::NoIdentity, id.to_string()))?;
        let office = row.office(SEAT);
        row.keys = Keys { kind, addr: f.root };
        row.person_office = office;
    }
    identity::put_office(reg, id, SEAT, derived, f.current, f.away)?;
    identity::hold_former(reg, id, SEAT, &former)?;
    let row = identity::set_unchecked(reg, id, SEAT, unchecked)?;
    seal(&row)?;
    Ok((row, filled))
}

fn same_words(id: &str, typed: Option<&Entropy>) -> Result<bool, Fault> {
    Ok(match (typed, entropy_of(id)?) {
        (Some(e), Some(was)) => e.0 == was.0,
        _ => false,
    })
}

fn generation_here(id: &str, kind: Kind, key: Address) -> Result<Option<u32>, Fault> {
    if kind != Kind::Words {
        return Ok(None);
    }
    let Some(e) = entropy_of(id)? else { return Ok(None) };
    for g in 0..=crate::family::GENERATION_LAST {
        if derived(&e, g)?.0 == key {
            return Ok(Some(g));
        }
    }
    Ok(None)
}

pub fn check(reg: &mut Registry, id: &str, says: &[ChainSays]) -> Result<(Row, Landed), Fault> {
    let had = reg.find(id).cloned().ok_or_else(|| Fault::known(Known::NoIdentity, id.to_string()))?;
    let entropy = if had.kind() == Kind::Words { entropy_of(id)? } else { None };
    let asked = match &entropy {
        Some(e) => derived(e, 0)?.0,
        None => had.keys.addr,
    };
    let keys = match &entropy {
        Some(e) if says.iter().any(|c| matches!(c.seen, Seen::Both { .. })) => ladder(e, says, false)?,
        _ => Vec::new(),
    };
    let b = Brought { keys, words: entropy };
    let judged = judged_of(asked, &had, &b, says)?;
    if changing(&had) || !matches!(judged, Judged::Found(_)) {
        return Ok((had, Landed { done: Done::Same, judged }));
    }
    if let Some((row, done)) = twinned(reg, &had, &b, &judged)? {
        return Ok((row, Landed { done, judged }));
    }
    let (row, _) = settled(reg, &had, b, &judged)?;
    let done = if row == had { Done::Same } else { Done::Updated };
    Ok((row, Landed { done, judged }))
}

pub fn seal(row: &Row) -> Result<bool, Fault> {
    seal_as(row, None)
}

pub fn seal_as(row: &Row, words: Option<&[u8; crate::family::ENTROPY_BYTES]>) -> Result<bool, Fault> {
    let id = row.id.as_str();
    if keybox::primary()?.is_some_and(|(p, _)| !p.eq_ignore_ascii_case(id)) {
        return Ok(false);
    }
    let now = current_or_newest(row)?;
    match row.kind() {
        Kind::Words => {
            let e = match words {
                Some(w) => Entropy(*w),
                None => entropy_of(id)?.ok_or_else(|| Fault::known(Known::KeychainMissing, seed_slot(id)))?,
            };
            crate::key::seal_words_recovery(id, &e.0, now.as_ref().filter(|(held, _)| *held).map(|(_, s)| s))
        }
        Kind::Existing => match &now {
            Some((_, s)) => crate::key::seal_recovery(id, s),
            None => Err(Fault::known(Known::KeyNotStored, id.to_string())),
        },
    }
}

pub(crate) fn current_or_newest(row: &Row) -> Result<Option<(bool, Secret)>, Fault> {
    let Some(o) = row.office(SEAT) else { return Ok(None) };
    if !o.away {
        let at = Address(o.current);
        if let Some(s) = crate::key::load_at(&key_slot(&at))? {
            return Ok(Some((true, s)));
        }
    }
    for a in o.former.iter().rev().copied().chain([row.keys.addr.0]) {
        if let Some(s) = crate::key::load_at(&key_slot(&Address(a)))? {
            return Ok(Some((false, s)));
        }
    }
    Ok(None)
}
