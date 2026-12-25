use std::path::{Path, PathBuf};

use chelek_store::atomic;
use chelek_store::cells;
use chelek_store::doc;
use chelek_store::fault::{Fault, R};
use chelek_store::mark;
use chelek_store::record::{self, Kind, Record};
use chelek_store::seam::{self, Box_};
use chelek_store::settings::{Global, Identity};
use chelek_store::writer::Pen;

use crate::local::Doc;
use crate::records;

fn sf(f: crate::fault::Fault) -> Fault {
    records::store_fault(f)
}

fn shown(p: &Path) -> String {
    p.display().to_string()
}

pub(crate) fn put_file(path: &Path, d: Doc, plain: &[u8]) -> R<()> {
    chelek_store::mirror::gate(&shown(path))?;
    let dir = path.parent().map(Path::to_path_buf).unwrap_or_default();
    let name = path.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
    crate::local::put(&dir, &name, d, plain).map_err(sf)
}

pub(crate) fn get_file(path: &Path, d: Doc) -> R<Vec<u8>> {
    crate::local::read(path, d).map_err(sf)?.ok_or_else(|| Fault::Missing(shown(path)))
}

fn file_in(dir: &Path, b: Box_, stem: &str) -> R<Option<(PathBuf, Doc)>> {
    let listing = match std::fs::read_dir(dir) {
        Ok(l) => l,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(Fault::Io(format!("{}: {e}", shown(dir)))),
    };
    for e in listing.filter_map(|e| e.ok()) {
        let name = e.file_name().to_string_lossy().to_string();
        if name.rsplit_once('.').is_some_and(|(s, _)| s == stem) {
            if let Some(d) = records::home_doc(&format!("{}/x/{name}", b.dir())) {
                return Ok(Some((e.path(), d)));
            }
        }
    }
    Ok(None)
}

#[derive(Debug)]
pub struct Store {
    data: String,
    addr: String,
    writer: String,
    pen: Option<Pen>,
}

pub fn open_read(data: &str, addr: &str) -> R<Store> {
    mark::mark(mark::FEATURE);
    need_dir(data)?;
    seam::need_address(addr)?;
    records::bind(data).map_err(sf)?;
    records::home_of(addr).map_err(sf)?;
    Ok(Store { data: data.to_string(), addr: addr.to_string(), writer: String::new(), pen: None })
}

pub fn open_write(data: &str, addr: &str, writer: &str, now: u64) -> R<Store> {
    mark::mark(mark::FEATURE);
    doc::need_time(now)?;
    seam::need_address(addr)?;
    atomic::mkdirs(data)?;
    records::bind(data).map_err(sf)?;
    let pen = crate::pens::take(&records::home_of(addr).map_err(sf)?, writer, now).map_err(sf)?;
    Ok(Store { data: data.to_string(), addr: addr.to_string(), writer: writer.to_string(), pen: Some(pen) })
}

fn need_dir(data: &str) -> R<()> {
    match std::fs::metadata(data) {
        Ok(m) if m.is_dir() => Ok(()),
        Ok(_) => Err(Fault::Root(format!("{data} 不是目录"))),
        Err(e) if atomic::absent(&e) => {
            Err(Fault::Root(format!("数据根 {data} 不在盘上")))
        }
        Err(e) => Err(Fault::Io(format!("看 {data}:{e}"))),
    }
}

impl Store {
    pub fn data(&self) -> &str {
        &self.data
    }

    pub fn writer(&self) -> &str {
        &self.writer
    }

    pub fn pen(&self) -> R<&Pen> {
        self.pen.as_ref().ok_or_else(|| Fault::Locked { holder: chelek_store::writer::Holder { who: "(这个把手是只读开的)".into(), ..Default::default() } })
    }

    fn need_write(&self) -> R<()> {
        Ok(self.pen()?.still()?)
    }

    pub fn init_identity(&self, now: u64) -> R<()> {
        self.need_write()?;
        doc::need_time(now)?;
        for b in Box_::ALL {
            atomic::mkdirs(&shown(&records::box_dir(&self.addr, b).map_err(sf)?))?;
        }
        if !records::single_path(&self.addr, Doc::IdentitySettings).map_err(sf)?.exists() {
            write_identity(&self.data, &self.addr, &Identity::default())?;
        }
        Ok(())
    }

    pub fn put(&self, kind: Kind, id: &str, fields: &[(String, String)], parts: &[(String, Vec<u8>)], now: u64) -> R<Record> {
        self.need_write()?;
        seam::need_name("记录号", id)?;
        doc::need_time(now)?;
        let (addr, b) = (self.addr.as_str(), kind.home());
        let old = match self.get(b, id) {
            Ok(old) if old.kind == kind => Some(old),
            Ok(old) => {
                return Err(Fault::Kind(format!("{id} 已在 {} 里,是 {},不是 {}", b.dir(), old.kind.word(), kind.word())));
            }
            Err(Fault::Missing(_)) => None,
            Err(e) => return Err(e),
        };
        let mut rec = Record { id: id.to_string(), kind, created: old.as_ref().map_or(now, |o| o.created), updated: now, writer: self.writer.clone(), fields: fields.to_vec(), parts: Vec::new(), other: Vec::new() };
        for (name, bytes) in parts {
            if name.eq_ignore_ascii_case(records::RECORD) {
                return Err(Fault::Name(format!("零件名是记录头的名:{name:?}")));
            }
            seam::part_file(name, kind)?;
            rec.parts.retain(|(n, _)| n != name);
            rec.other.retain(|n| n != name);
            if old.as_ref().is_some_and(|o| o.parts.iter().any(|(n, _)| n == name) && !o.other.contains(name)) {
                rec.other.push(name.clone());
            }
            rec.parts.push((name.clone(), bytes.len() as u64));
        }
        let dir = records::record_dir(addr, b, id).map_err(sf)?;
        let laid = parts.iter().filter_map(|(n, bytes)| Some((rec.file_of(n)?, bytes))).map(|(f, bytes)| Ok((dir.join(f?), bytes))).collect::<R<Vec<_>>>()?;
        for (n, sz) in old.iter().flat_map(|o| &o.parts) {
            if !rec.parts.iter().any(|(m, _)| m == n) {
                rec.parts.push((n.clone(), *sz));
                rec.other.extend(old.iter().flat_map(|o| &o.other).filter(|m| *m == n).cloned());
            }
        }
        let files = rec.files()?;
        for (i, (at, bytes)) in laid.iter().enumerate() {
            let done = atomic::remove_file(&shown(at));
            if let Err(e) = done.and_then(|_| put_file(at, kind.doc(), bytes)) {
                for (at, _) in laid[..=i].iter() {
                    let _ = atomic::remove_file(&shown(at));
                }
                return Err(e);
            }
        }
        put_file(&records::record_path(addr, b, id, kind).map_err(sf)?, kind.doc(), &rec.seal())?;
        for e in std::fs::read_dir(&dir).into_iter().flatten().flatten() {
            let name = e.file_name().to_string_lossy().to_string();
            if records::home_doc(&format!("{}/x/{name}", b.dir())).is_some() && !files.contains(&name) {
                let _ = atomic::remove_file(&shown(&e.path()));
            }
        }
        Ok(rec)
    }

    pub fn get(&self, b: Box_, id: &str) -> R<Record> {
        seam::need_name("记录号", id)?;
        let dir = records::record_dir(&self.addr, b, id).map_err(sf)?;
        let (path, sealed_as) = file_in(&dir, b, records::RECORD)?.ok_or_else(|| Fault::Missing(shown(&dir)))?;
        let rec = Record::open(&get_file(&path, sealed_as)?)?;
        let path = shown(&path);
        if rec.kind.doc() != sealed_as {
            return Err(Fault::Kind(format!("{path} 封作 {},信封里是 {}", sealed_as.tag(), rec.kind.word())));
        }
        if rec.id != id {
            return Err(Fault::Form(format!("{path} 上写的号是 {},不是 {id}", rec.id)));
        }
        Ok(rec)
    }

    pub fn part(&self, b: Box_, id: &str, name: &str) -> R<Vec<u8>> {
        seam::need_name("记录号", id)?;
        seam::need_name("零件名", name)?;
        let dir = records::record_dir(&self.addr, b, id).map_err(sf)?;
        let gone = || Fault::Missing(format!("{}/{name}", shown(&dir)));
        let mut seen = None;
        loop {
            let rec = self.get(b, id)?;
            match get_file(&dir.join(rec.file_of(name).ok_or_else(gone)??), rec.kind.doc()) {
                Err(Fault::Missing(_)) if seen.as_ref() == Some(&rec) => return Err(gone()),
                Err(Fault::Missing(_)) => seen = Some(rec),
                got => return got,
            }
        }
    }

    pub fn list(&self, b: Box_) -> R<Vec<Record>> {
        let dir = records::box_dir(&self.addr, b).map_err(sf)?;
        let mut out = Vec::new();
        for tok in atomic::strict_entries(&shown(&dir), seam::token_ok)? {
            let at = dir.join(&tok);
            let Some((path, d)) = file_in(&at, b, records::RECORD)? else { continue };
            let rec = Record::open(&get_file(&path, d)?)?;
            if records::record_name(b, &rec.id).map_err(sf)? != tok {
                return Err(Fault::Sealed(format!("swapped · {}: 里住的是 {},目录名不是它的名", shown(&path), rec.id)));
            }
            out.push(self.get(b, &rec.id)?);
        }
        record::newest_first(&mut out);
        Ok(out)
    }

    pub fn delete(&self, kind: Kind, id: &str) -> R<()> {
        self.need_write()?;
        seam::need_name("记录号", id)?;
        let b = kind.home();
        let old = self.get(b, id)?;
        if old.kind != kind {
            return Err(Fault::Kind(format!("{id} 是 {},不是 {}", old.kind.word(), kind.word())));
        }
        let dir = records::record_dir(&self.addr, b, id).map_err(sf)?;
        atomic::retire_dir(&shown(&dir), id)
    }

    pub fn put_whole(&self, kind: Kind, bytes: &[u8], fields: &[(String, String)], now: u64) -> R<String> {
        let id = whole_id(kind, bytes)?;
        self.put(kind, &id, fields, &[(WHOLE.to_string(), bytes.to_vec())], now)?;
        Ok(id)
    }

    pub fn whole(&self, kind: Kind, id: &str) -> R<Vec<u8>> {
        let bytes = self.part(kind.home(), id, WHOLE)?;
        if whole_id(kind, &bytes)? != id {
            return Err(Fault::Sealed(format!("swapped · {} {id}:内容算出来不是这一枚哈希", kind.word())));
        }
        Ok(bytes)
    }

    pub fn put_charter(&self, company: &str, chain: u64, bytes: &[u8], now: u64) -> R<()> {
        let fields = match self.get(Kind::Company.home(), company) {
            Ok(r) => r.fields,
            Err(Fault::Missing(_)) => Vec::new(),
            Err(e) => return Err(e),
        };
        self.put(Kind::Company, company, &fields, &[(charter_part(chain), bytes.to_vec())], now).map(|_| ())
    }

    pub fn charter(&self, company: &str, chain: u64, on_chain: &[u8; 32]) -> R<Vec<u8>> {
        let bytes = self.part(Kind::Company.home(), company, &charter_part(chain))?;
        if chelek::cryptox::sha256(&bytes) != *on_chain {
            return Err(Fault::Sealed(format!("swapped · {company} 在链 {chain} 的章程:内容算出来不是链上那一枚哈希")));
        }
        Ok(bytes)
    }
}

#[derive(Default)]
pub struct Commits(std::collections::HashMap<PathBuf, Option<Vec<String>>>);

impl Commits {
    pub fn hold(&mut self, at: &Path, rel: &str) -> bool {
        let store = crate::home::Slot::Store.as_str();
        let mine = matches!(rel.split('/').collect::<Vec<_>>().as_slice(), [s, _, _, _] if *s == store) && crate::local::home_doc(rel).is_some();
        let (true, Some(dir), Some(name)) = (mine, at.parent(), at.file_name()) else { return true };
        let named = self.0.entry(dir.to_path_buf()).or_insert_with(|| named_by_the_head(at, rel));
        named.as_ref().is_none_or(|all| all.iter().any(|n| name == n.as_str()))
    }
}

fn named_by_the_head(at: &Path, rel: &str) -> Option<Vec<String>> {
    let head = |name: &str| name.strip_prefix(records::RECORD).is_some_and(|r| r.starts_with('.')) && !crate::local::is_staged(name);
    if !std::fs::read_dir(at.parent()?).ok()?.flatten().any(|e| head(&e.file_name().to_string_lossy())) {
        return Some(Vec::new());
    }
    let key = crate::keybox::local_key().ok()?;
    let plain = records::envelope_on_disk(at, &key)(&records::envelope_rel(rel)?).ok()??;
    Record::open(&plain).and_then(|r| r.files()).ok()
}

pub fn charter_part(chain: u64) -> String {
    format!("charter-{chain}")
}

pub const WHOLE: &str = "whole";

pub fn whole_id(kind: Kind, bytes: &[u8]) -> R<String> {
    match kind {
        Kind::Proposal | Kind::Original => Ok(chelek::hexfmt::encode(&chelek::cryptox::sha256(bytes))[2..].to_string()),
        other => Err(Fault::Kind(format!("{} 不按内容哈希存", other.word()))),
    }
}

pub fn identity_table(data: &str) -> R<Vec<String>> {
    records::bind(data).map_err(sf)?;
    let reg = crate::register::read().map_err(sf)?.unwrap_or_default();
    let mut out: Vec<String> = reg.rows.iter().filter_map(|row| row.current(crate::roles::Role::Person)).map(|a| a.hex()).collect();
    out.sort();
    out.dedup();
    Ok(out)
}

fn machine_and_key(data: &str) -> R<(PathBuf, crate::keybox::LocalKey)> {
    let machine = records::bind(data).map_err(sf)?;
    let key = crate::keybox::local_key().map_err(sf)?;
    Ok((machine, key))
}

pub fn read_global(data: &str) -> R<Global> {
    let (machine, key) = machine_and_key(data)?;
    cells::global(&machine, &key)
}

pub fn change_global(data: &str, f: impl FnOnce(&mut Global)) -> R<Global> {
    let (machine, key) = machine_and_key(data)?;
    crate::pens::same_key().map_err(sf)?;
    let g = cells::change_global(&machine, &key, |g| {
        f(g);
        Ok(())
    })?;
    crate::tokens::wrote(data, &g);
    Ok(g)
}

fn to_change<T: Default>(r: R<T>) -> R<T> {
    match r {
        Ok(x) => Ok(x),
        Err(Fault::Missing(_)) => Ok(T::default()),
        Err(e @ Fault::NoKey(_)) => Err(e),
        Err(e) => Err(Fault::Unread(format!("在盘上却读不成,不覆盖:{} {}", e.name(), e.detail()))),
    }
}

pub fn others_on(data: &str) -> bool {
    read_global(data).map_or(true, |g| !g.others_off)
}

pub fn write_identity(data: &str, addr: &str, s: &Identity) -> R<()> {
    seam::need_address(addr)?;
    records::bind(data).map_err(sf)?;
    put_file(&records::single_path(addr, Doc::IdentitySettings).map_err(sf)?, Doc::IdentitySettings, &s.seal())
}

pub fn read_identity(data: &str, addr: &str) -> R<Identity> {
    seam::need_address(addr)?;
    records::bind(data).map_err(sf)?;
    Identity::open(&get_file(&records::single_path(addr, Doc::IdentitySettings).map_err(sf)?, Doc::IdentitySettings)?)
}

pub fn change_identity(data: &str, addr: &str, f: impl FnOnce(&mut Identity)) -> R<Identity> {
    static TURN: std::sync::Mutex<()> = std::sync::Mutex::new(());
    let _turn = TURN.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
    let mut t = to_change(read_identity(data, addr))?;
    f(&mut t);
    write_identity(data, addr, &t)?;
    Ok(t)
}

pub fn endpoints(data: &str, addr: &str, chain: u64) -> R<Vec<String>> {
    let Some(s) = home_settings(data, addr)? else { return Ok(Vec::new()) };
    Ok(nodes_on(&s, chain))
}

pub fn reach(data: &str, addr: &str, chain: u64) -> R<(Vec<String>, chelek_literals::constants::Facts)> {
    let Some(s) = home_settings(data, addr)? else { return Ok((Vec::new(), chelek_literals::constants::Facts::known(chain))) };
    Ok((nodes_on(&s, chain), facts_on(&s, chain)))
}

pub fn indexes_of(s: &crate::settings::Settings) -> chelek_chain::table::Indexes {
    let t = crate::chainx::index_table(s);
    preset_indexes(|chain| s.chain(chain).is_none()).and(chelek_chain::table::Indexes { nodes: t.nodes, seeded: t.seeded })
}

fn preset_indexes(on: impl Fn(u64) -> bool) -> chelek_chain::table::Indexes {
    chelek_literals::constants::PRESETS.iter().filter(|n| on(n.chain_id)).fold(chelek_chain::table::Indexes::default(), |all, n| all.and(chelek_chain::table::Indexes::preset(n.chain_id)))
}

pub fn indexes(data: &str, addr: &str) -> chelek_chain::table::Indexes {
    home_settings(data, addr).ok().flatten().map_or_else(|| preset_indexes(|_| true), |s| indexes_of(&s))
}

pub fn kin(data: &str, addr: &str) -> chelek_chain::table::Kin {
    let (data, addr) = (data.to_string(), addr.to_string());
    chelek_chain::table::Kin::of(move |chain| {
        let s = home_settings(&data, &addr).ok().flatten()?;
        s.chain(chain)?;
        let nodes = nodes_on(&s, chain);
        if nodes.is_empty() {
            return None;
        }
        chelek_chain::endpoints::Table::new(chain, nodes).ok().map(|t| t.with_facts(facts_on(&s, chain)).with_kin(kin(&data, &addr)).with_indexes(indexes_of(&s)))
    })
}

pub fn facts_on(s: &crate::settings::Settings, chain: u64) -> chelek_literals::constants::Facts {
    crate::chains::record(s, chain).map_or_else(|| chelek_literals::constants::Facts::known(chain), |r| r.facts())
}

pub fn nodes_in(s: &crate::settings::Settings, chain: u64) -> Vec<String> {
    nodes_on(s, chain)
}

pub fn rpc_endpoints(data: &str, addr: &str, chain: u64) -> R<Vec<String>> {
    let Some(s) = home_settings(data, addr)? else { return Ok(Vec::new()) };
    Ok(record_on(&s, chain).map(|c| c.nodes).unwrap_or_default())
}

fn nodes_on(s: &crate::settings::Settings, chain: u64) -> Vec<String> {
    let g = chelek_seal::ground::Ground { list: record_on(s, chain).into_iter().collect(), ..s.ground() };
    chelek_chain::action::take_asks_cap(g.log_asks.unwrap_or(chelek_chain::action::ASKS_DEFAULT));
    crate::chainx::chain_nodes(&g, chain)
}

pub fn home_record(s: &crate::settings::Settings) -> Option<&chelek_seal::ground::Chain> {
    crate::chains::home_record(s)
}

pub fn home_record_mut(s: &mut crate::settings::Settings) -> Option<&mut chelek_seal::ground::Chain> {
    s.chains.first_mut()
}

fn record_on(s: &crate::settings::Settings, chain: u64) -> Option<chelek_seal::ground::Chain> {
    s.chain(chain).cloned()
}

pub fn factory_record(n: &chelek_literals::constants::Network) -> chelek_seal::ground::Chain {
    crate::chains::factory(n)
}

pub fn chain_of_old_form(v: &chelek::json::Value) -> chelek_seal::ground::Chain {
    use chelek::json::Value;
    let texts = |k: &str| -> Vec<String> {
        match v.member(k) {
            Some(Value::Arr(a)) => a.iter().filter_map(|x| x.as_str().map(str::to_string)).collect(),
            _ => Vec::new(),
        }
    };
    let asked = match v.member(chelek_seal::ground::CHAIN_ID) {
        Some(Value::Int(n)) => chelek_literals::constants::network_of(*n),
        _ => None,
    };
    let n = asked.unwrap_or_else(chelek_literals::constants::default_network);
    let chain = n.chain_id;
    let mut nodes: Vec<String> = Vec::new();
    for (c, u) in texts(chelek_seal::ground::ENDPOINTS).iter().filter_map(|x| chelek_seal::ground::node_of(x)) {
        if c == chain && !u.is_empty() && !nodes.contains(&u) {
            nodes.push(u);
        }
    }
    chelek_seal::ground::Chain { nodes, rest: texts(chelek_seal::ground::REST), ..crate::chains::of_preset(&n) }
}


pub fn home_settings(data: &str, addr: &str) -> R<Option<crate::settings::Settings>> {
    let Some(at) = home_at(data, addr)? else { return Ok(None) };
    if !at.is_dir() {
        return Ok(None);
    }
    let home = crate::home::Home::open(&at).map_err(sf)?;
    Ok(Some(filled(crate::settings::Settings::read(&home).map_err(sf)?)))
}

pub fn written_settings(data: &str, addr: &str) -> R<Option<crate::settings::Settings>> {
    let Some(at) = home_at(data, addr)? else { return Ok(None) };
    if !at.is_dir() {
        return Ok(None);
    }
    let home = crate::home::Home::open(&at).map_err(sf)?;
    let p = home.dir(crate::home::Slot::Settings).join(crate::settings::FILE);
    if crate::local::read(&p, crate::local::Doc::Settings).map_err(sf)?.is_none() {
        return Ok(None);
    }
    Ok(Some(filled(crate::settings::Settings::read(&home).map_err(sf)?)))
}

pub fn filled(mut s: crate::settings::Settings) -> crate::settings::Settings {
    crate::chains::fill_test_set(&mut s);
    s
}

pub fn network(data: &str, addr: &str) -> R<u64> {
    let Some(at) = home_at(data, addr)? else { return Ok(chelek_literals::constants::default_network().chain_id) };
    if !at.is_dir() {
        return Ok(chelek_literals::constants::default_network().chain_id);
    }
    let home = crate::home::Home::open(&at).map_err(sf)?;
    Ok(crate::chains::home_chain(&crate::settings::Settings::read(&home).map_err(sf)?))
}

pub fn found_home(data: &str, addr: &str, chain: u64, testing: bool) -> R<()> {
    let chain = known_chain(chain)?;
    change_home(data, addr, |s| found(s, chain, testing))
}

pub fn found(s: &mut crate::settings::Settings, chain: u64, testing: bool) {
    crate::chains::lay(s, crate::chains::Ground::On(chain), testing);
}

pub fn found_on(s: &mut crate::settings::Settings, ground: crate::chains::Ground, testing: bool) {
    crate::chains::lay(s, ground, testing);
}

pub fn write_endpoints(data: &str, addr: &str, urls: &[String]) -> R<()> {
    let (home, mut s) = settings_to_write(data, addr)?;
    let chain = crate::chains::home_chain(&s);
    let nodes = urls_on(&specs_on(chain, urls), chain);
    match s.chain_mut(chain) {
        Some(c) => c.nodes = nodes,
        None => crate::chains::only(&mut s, chelek_seal::ground::Chain { nodes, ..crate::chains::of_preset(&chelek_literals::constants::network_of(chain).unwrap_or_else(chelek_literals::constants::default_network)) }),
    }
    s.write(&home).map_err(sf)
}

pub fn write_factory_endpoints(data: &str, addr: &str, ground: crate::chains::Ground) -> R<bool> {
    let (home, mut s) = settings_to_write(data, addr)?;
    if own_table(&s) {
        return Ok(false);
    }
    match ground {
        crate::chains::Ground::Factory => {
            let testing = s.testing;
            crate::chains::lay_factory(&mut s, testing);
        }
        crate::chains::Ground::On(chain) => {
            let Some(n) = chelek_literals::constants::trade_network_of(chain) else { return Ok(false) };
            crate::chains::only(&mut s, crate::chains::factory(&n));
        }
    }
    s.write(&home).map_err(sf)?;
    Ok(true)
}

pub fn own_table(s: &crate::settings::Settings) -> bool {
    s.chains.iter().any(|c| !c.nodes.is_empty() || !c.rest.is_empty())
}

pub fn change_home(data: &str, addr: &str, f: impl FnOnce(&mut crate::settings::Settings)) -> R<()> {
    let (home, mut s) = settings_to_write(data, addr)?;
    f(&mut s);
    s.write(&home).map_err(sf)
}

pub fn home_born_of(data: &str, addr: &str) -> R<()> {
    if let Some(at) = home_at(data, addr)? {
        let home = crate::home::Home::open_or_create(&at).map_err(sf)?;
        if !home.dir(crate::home::Slot::Settings).join(crate::settings::FILE).exists() {
            crate::settings::Settings::default().write(&home).map_err(sf)?;
        }
    }
    Ok(())
}

fn settings_to_write(data: &str, addr: &str) -> R<(crate::home::Home, crate::settings::Settings)> {
    let at = home_at(data, addr)?.ok_or_else(|| sf(crate::fault::Fault::known(crate::fault::Known::NoHome, addr.to_string())))?;
    let home = crate::home::Home::open_or_create(&at).map_err(sf)?;
    let s = filled(crate::settings::Settings::read(&home).map_err(sf)?);
    Ok((home, s))
}

fn known_chain(c: u64) -> R<u64> {
    match chelek_literals::constants::network_of(c) {
        Some(n) if n.kind.trades() => Ok(c),
        Some(n) => Err(Fault::Form(format!("链 {c}({})是钱包链,不能单独建家", n.name))),
        None => Err(Fault::Form(format!("链 {c} 不是已知的网"))),
    }
}

pub fn home_at(data: &str, addr: &str) -> R<Option<PathBuf>> {
    seam::need_address(addr)?;
    records::bind(data).map_err(sf)?;
    let (row, seat) = records::seat_of(addr).map_err(sf)?;
    row.home(seat).map(records::stands).transpose().map_err(sf)
}

pub fn nodes_chain(s: &crate::settings::Settings, asked: Option<u64>) -> R<u64> {
    Ok(asked.unwrap_or_else(|| chain_of(s)))
}

pub fn chain_of(s: &crate::settings::Settings) -> u64 {
    crate::chains::home_chain(s)
}

pub fn specs_on(chain: u64, urls: &[String]) -> Vec<String> {
    urls.iter().map(|u| format!("{chain}={u}")).collect()
}

pub fn urls_on(specs: &[String], chain: u64) -> Vec<String> {
    specs.iter().filter_map(|s| chelek_chain::rpc::endpoint_spec(s).ok()).filter(|(c, _)| *c == chain).map(|(_, u)| u).collect()
}

pub fn typed_on(old: &[String], chain: u64, typed: Vec<String>) -> Vec<String> {
    let chain_of = |s: &String| chelek_chain::rpc::endpoint_spec(s).ok().map(|(c, _)| c);
    let mut named: Vec<u64> = typed.iter().filter_map(chain_of).collect();
    named.push(chain);
    let on = |s: &String| chain_of(s).is_some_and(|c| named.contains(&c));
    let mut out: Vec<String> = old.iter().filter(|s| !on(s)).cloned().collect();
    out.extend(typed);
    out
}

#[cfg(test)]
mod network_nodes {
    #[test]
    fn one_networks_nodes_never_touch_anothers() {
        let specs = vec!["1=https://a.example".to_string(), "11155111=https://s.example".to_string(), "1=https://b.example".to_string()];
        assert_eq!(super::urls_on(&specs, 1), vec!["https://a.example".to_string(), "https://b.example".to_string()]);
        assert_eq!(super::urls_on(&specs, 11155111), vec!["https://s.example".to_string()]);
        let got = super::replace_on(&specs, 11155111, &["http://127.0.0.1:9".to_string()]);
        assert_eq!(super::urls_on(&got, 1), super::urls_on(&specs, 1));
        assert_eq!(super::urls_on(&got, 11155111), vec!["http://127.0.0.1:9".to_string()]);
        let none = super::replace_on(&specs, 1, &[]);
        assert!(super::urls_on(&none, 1).is_empty() && super::urls_on(&none, 11155111).len() == 1);
    }

    #[test]
    fn a_typed_line_for_any_chain_replaces_that_chains_nodes() {
        let here = chelek_literals::constants::default_network().chain_id;
        let other = if here == 1 { 11155111 } else { 1 };
        let line = format!("{other}=https://n.example");
        let kept = format!("{other}0=https://k.example");
        let once = super::typed_on(&[kept.clone(), format!("{other}=https://old.example")], here, vec![line.clone()]);
        assert_eq!(super::typed_on(&once, here, vec![line.clone()]), vec![kept, line]);
    }

    #[test]
    fn the_nodes_chain_is_the_one_named_else_the_homes_own() {
        let on_main = crate::settings::Settings { chains: vec![super::factory_record(&chelek_literals::constants::NETWORK_MAINNET)], ..Default::default() };
        let on_none = crate::settings::Settings::default();
        let default = chelek_literals::constants::default_network().chain_id;
        assert_eq!(super::nodes_chain(&on_main, None).expect("the home's"), 1);
        assert_eq!(super::nodes_chain(&on_none, None).expect("the default"), default);
        assert_eq!(super::nodes_chain(&on_none, Some(1)).expect("named"), 1);
        assert_eq!(super::nodes_chain(&on_main, Some(424242)).expect("named"), 424242, "a chain is named as asked; whether the home has added it is the writer's check");
        let sepolia = vec!["11155111=https://s1.example".to_string(), "11155111=https://s2.example".to_string()];
        let typed = super::specs_on(1, &["https://m.example".to_string()]);
        let got = super::typed_on(&sepolia, super::nodes_chain(&on_none, Some(1)).expect("named"), typed);
        assert_eq!(super::urls_on(&got, 11155111).len(), 2, "the home's own network's nodes stay");
        assert_eq!(super::urls_on(&got, 1), vec!["https://m.example".to_string()]);
    }
}

pub fn replace_on(specs: &[String], chain: u64, urls: &[String]) -> Vec<String> {
    let on = |s: &String| chelek_chain::rpc::endpoint_spec(s).ok().is_some_and(|(c, _)| c == chain);
    let at = specs.iter().position(on).unwrap_or(specs.len());
    let mut out: Vec<String> = specs[..at].iter().filter(|s| !on(s)).cloned().collect();
    out.extend(urls.iter().map(|u| format!("{chain}={u}")));
    out.extend(specs[at..].iter().filter(|s| !on(s)).cloned());
    out
}

pub fn node_typed(spec: &str) -> Result<crate::chainx::Endpoint, String> {
    let e = crate::chainx::typed(spec)?;
    match chelek_chain::seam::node_at(1, e.url.for_transport()) {
        Ok(()) => Ok(e),
        Err(_) => Err(crate::chainx::said_of(&crate::chainx::Why::NotAddress { node: chelek_chain::seam::NodeAt::new(e.url.for_transport()).said() })),
    }
}
