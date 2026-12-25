#![forbid(unsafe_code)]

use chelek_literals::misuse::Misuse;
use std::process::ExitCode;

use chelek_literals::json::{Out, write};
use chelek_store as a5;
use a5::fault::Fault;
use a5::record::Kind;
use a5::seam::Box_;

#[allow(dead_code)]
const EXIT_OK: u8 = 0;
const EXIT_MISUSE: u8 = 2;
const FILE_BOUND: u64 = 16 * 1024 * 1024;

fn main() -> ExitCode {
    let Some(args) = argv() else {
        return misuse(&Misuse::not_text());
    };
    chelek_literals::misuse::keep_arguments(&args);
    chelek_chain::ask::asks_out();
    chelek_literals::trace::entry("cks", chelek_store::mark::FEATURE, args.first().map(String::as_str).unwrap_or(""));
    match chelek_chain::task::entry(|| run(&args)) {
        Ok(v) => {
            print(&v);
            ExitCode::from(chelek_literals::schema::exit_of(&v))
        }
        Err(m) => misuse(&m),
    }
}

fn argv() -> Option<Vec<String>> {
    std::env::args_os().skip(1).map(|a| a.into_string().ok()).collect()
}

fn print(v: &Out) {
    write_out(&write(v));
}


fn misuse(m: &Misuse) -> ExitCode {
    m.say("cks");
    ExitCode::from(EXIT_MISUSE)
}


fn write_out(bytes: &[u8]) {
    use std::io::Write;
    let out = std::io::stdout();
    let mut h = out.lock();
    if h.write_all(bytes).is_err() || h.flush().is_err() {
        std::process::exit(EXIT_MISUSE as i32);
    }
}

struct Flags {
    pairs: Vec<(String, String)>,
    bare: Vec<String>,
}

impl Flags {
    fn one(&self, k: &str) -> Option<&str> {
        self.pairs.iter().find(|(a, _)| a == k).map(|(_, v)| v.as_str())
    }
    fn many(&self, k: &str) -> Vec<&str> {
        self.pairs.iter().filter(|(a, _)| a == k).map(|(_, v)| v.as_str()).collect()
    }
    fn has(&self, k: &str) -> bool {
        self.bare.iter().any(|a| a == k)
    }
}

const BARE: &[&str] = &["--ready"];

fn flags(args: &[String]) -> Result<Flags, Misuse> {
    let (pairs, bare) = chelek_literals::schema::read_flags(args.get(1..).unwrap_or_default(), BARE)?;
    Ok(Flags { pairs, bare })
}

fn split_once(arg: &str, s: &str, c: char) -> Result<(String, String), Misuse> {
    let i = s.find(c).ok_or_else(|| Misuse::bad(arg, s, chelek_literals::misuse::said("要写成 名与值以分隔符相连", "a name and a value joined by the separator")))?;
    Ok((s[..i].to_string(), s[i + c.len_utf8()..].to_string()))
}

fn read_bounded(path: &str) -> Result<Vec<u8>, Misuse> {
    let m = std::fs::metadata(path).map_err(|_| Misuse::unreadable(path, chelek_literals::misuse::UNREADABLE))?;
    if !m.is_file() || m.len() > FILE_BOUND {
        return Err(Misuse::unreadable(path, chelek_literals::misuse::TOO_BIG));
    }
    std::fs::read(path).map_err(|_| Misuse::unreadable(path, chelek_literals::misuse::UNREADABLE))
}

fn ok(mut m: Vec<(&'static str, Out)>) -> Out {
    m.push(("ok", Out::B(true)));
    Out::O(m)
}

fn refused(f: &Fault) -> Out {
    Out::O(vec![
        ("detail", Out::S(f.detail())),
        ("ok", Out::B(false)),
        ("token", Out::S(f.name().to_string())),
    ])
}

fn ans(r: a5::fault::R<Out>) -> Result<Out, Misuse> {
    Ok(match r {
        Ok(v) => v,
        Err(f) => refused(&f),
    })
}

fn need(f: &Flags, k: &str) -> Result<String, Misuse> {
    f.one(k).map(str::to_string).ok_or_else(|| Misuse::missing(k))
}

fn triple(f: &Flags) -> Result<(String, String, u64), Misuse> {
    Ok((
        need(f, "--data")?,
        need(f, "--writer")?,
        { let v = need(f, "--now")?; v.parse::<u64>().map_err(|_| Misuse::not_int("--now", &v))? },
    ))
}

fn box_of(f: &Flags) -> Result<Box_, Misuse> {
    let b = need(f, "--box")?;
    Box_::from_dir(&b).ok_or_else(|| Misuse::bad("--box", &b, chelek_literals::misuse::said("要是存储表里的一格", "a box of the storage table")))
}

mod register {
    use chelek_literals::schema::{Arg, Verb};
    #[allow(unused_imports)]
    use chelek_literals::schema::{T_ARR, T_BOOL, T_INT, T_PATH, T_STR};

    pub const COMMON: &[&str] = &["E_STORE_IO", "E_STORE_NO_KEY", "E_STORE_SEALED"];
    const W: [&str; 3] = ["E_STORE_LOCKED", "E_STORE_OTHER_MACHINE", "E_STORE_MACHINE"];
    pub const ALL: &[Verb] = &[
        Verb::new("init", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--writer", T_STR), Arg::need("--now", T_INT)], &["E_STORE_TIME", "E_STORE_NAME", "E_STORE_LOCKED", "E_STORE_OTHER_MACHINE", "E_STORE_MACHINE", "E_STORE_UNREAD"], &[]),
        Verb::new("identity-init", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--writer", T_STR), Arg::need("--now", T_INT), Arg::need("--address", T_STR)], &["E_STORE_TIME", "E_STORE_NAME", "E_STORE_LOCKED", "E_STORE_OTHER_MACHINE", "E_STORE_MACHINE", "E_STORE_UNREAD"], &[]),
        Verb::new("put", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--writer", T_STR), Arg::need("--now", T_INT), Arg::need("--address", T_STR), Arg::need("--id", T_STR), Arg::need("--kind", T_STR), Arg::opt("--field", T_ARR), Arg::opt("--part", T_ARR)], &["E_STORE_KIND", "E_STORE_NAME", "E_STORE_TIME", "E_STORE_LOCKED", "E_STORE_OTHER_MACHINE", "E_STORE_MACHINE", "E_STORE_UNREAD", "E_STORE_VERSION", "E_STORE_FORM"], &[]),
        Verb::new("delete", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--writer", T_STR), Arg::need("--now", T_INT), Arg::need("--address", T_STR), Arg::need("--kind", T_STR), Arg::need("--id", T_STR)], &["E_STORE_TIME", "E_STORE_NAME", "E_STORE_LOCKED", "E_STORE_OTHER_MACHINE", "E_STORE_MACHINE", "E_STORE_MISSING", "E_STORE_KIND"], &[]),
        Verb::new("get", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--address", T_STR), Arg::need("--box", T_STR), Arg::need("--id", T_STR)], &["E_STORE_ROOT", "E_STORE_NAME", "E_STORE_MISSING", "E_STORE_VERSION", "E_STORE_FORM"], &[]),
        Verb::new("part", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--address", T_STR), Arg::need("--box", T_STR), Arg::need("--id", T_STR), Arg::need("--name", T_STR), Arg::opt("--out", T_PATH)], &["E_STORE_ROOT", "E_STORE_NAME", "E_STORE_MISSING", "E_STORE_VERSION", "E_STORE_FORM"], &[]),
        Verb::new("open-file", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--path", T_STR), Arg::opt("--out", T_PATH)], &["E_STORE_NAME", "E_STORE_MISSING", "E_STORE_VERSION", "E_STORE_FORM", "E_STORE_KIND"], &[]),
        Verb::new("list", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--address", T_STR), Arg::need("--box", T_STR)], &["E_STORE_ROOT", "E_STORE_NAME", "E_STORE_VERSION", "E_STORE_FORM"], &[]),
        Verb::new("identities", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR)], &["E_STORE_FORM", "E_STORE_VERSION"], &[]),
        Verb::new("name", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--kind", T_STR), Arg::need("--logical", T_STR)], &["E_STORE_NAME"], &[]),
        Verb::new("settings-put", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--writer", T_STR), Arg::need("--now", T_INT), Arg::opt("--active", T_STR), Arg::opt("--language", T_STR), Arg::opt("--ready", T_BOOL)], &["E_STORE_TIME", "E_STORE_NAME", "E_STORE_LOCKED", "E_STORE_OTHER_MACHINE", "E_STORE_MACHINE", "E_STORE_UNREAD"], &[]),
        Verb::new("settings-get", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR)], &["E_STORE_MISSING", "E_STORE_VERSION", "E_STORE_FORM"], &[]),
        Verb::new("identity-settings-put", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--writer", T_STR), Arg::need("--now", T_INT), Arg::need("--address", T_STR), Arg::opt("--company", T_STR), Arg::opt("--chain", T_INT), Arg::opt("--test-mode", T_STR), Arg::opt("--add-chain", T_STR), Arg::opt("--endpoint", T_ARR)], &["E_STORE_TIME", "E_STORE_NAME", "E_STORE_LOCKED", "E_STORE_OTHER_MACHINE", "E_STORE_MACHINE", "E_STORE_UNREAD", "E_STORE_FORM"], &[]),
        Verb::new("identity-settings-get", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--address", T_STR)], &["E_STORE_NAME", "E_STORE_MISSING", "E_STORE_VERSION", "E_STORE_FORM"], &[]),
        Verb::new("export", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--writer", T_STR), Arg::need("--now", T_INT), Arg::need("--out", T_PATH)], &["E_STORE_TIME", "E_STORE_ARCHIVE", "E_STORE_VERSION", "E_STORE_FORM"], &[]),
        Verb::new("import", &[Arg::need("--bundle", T_PATH), Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR)], &["E_STORE_ARCHIVE", "E_STORE_VERSION", "E_STORE_FORM", "E_STORE_EXISTS"], &[]),
        Verb::new("hold", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--writer", T_STR), Arg::need("--now", T_INT), Arg::need("--address", T_STR)], &["E_STORE_TIME", "E_STORE_NAME", "E_STORE_LOCKED", "E_STORE_OTHER_MACHINE", "E_STORE_MACHINE"], &[]),
        Verb::new("lock-status", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--address", T_STR)], &["E_STORE_NAME", "E_STORE_MISSING"], &[]),
        Verb::new("take-over", &[Arg::need("--data", T_PATH), Arg::opt("--passcode", T_STR), Arg::need("--writer", T_STR), Arg::need("--now", T_INT), Arg::need("--address", T_STR)], &W, &[]),
        Verb::plain("schema", &[]),
    ];
}

fn run(args: &[String]) -> Result<Out, Misuse> {
    let verb = args.first().map(String::as_str).ok_or_else(|| Misuse::verb(None))?;
    let f = flags(args)?;
    chelek_literals::schema::form_gate(register::ALL, verb, &f.pairs)?;
    let mut session = None;
    if args.iter().any(|a| a == "--passcode") {
        return Err(Misuse::bad("--passcode", "", chelek_literals::misuse::said("口令只从档读:写 --passcode-file", "a passcode is read from a file only: write --passcode-file")));
    }
    if let (Some(p), Some(data)) = (f.one("--passcode"), f.one("--data")) {
        let mut s = chelek_vault::session::Session::locked(data);
        let opened = s.unlock(p);
        if let Err(e) = opened {
            return Ok(Out::O(vec![
                ("detail", Out::S(e.detail())),
                ("ok", Out::B(false)),
                ("token", Out::S(e.name().to_string())),
            ]));
        }
        session = Some(s);
    }
    let answered = dispatch(verb, &f);
    drop(session);
    answered
}

fn dispatch(verb: &str, f: &Flags) -> Result<Out, Misuse> {
    match verb {
        "init" => init(&f),
        "identity-init" => identity_init(&f),
        "put" => put(&f),
        "get" => get(&f),
        "delete" => delete(&f),
        "part" => part(&f),
        "open-file" => open_file(&f),
        "list" => list(&f),
        "identities" => identities(&f),
        "name" => name(&f),
        "settings-put" => settings_put(&f),
        "settings-get" => settings_get(&f),
        "identity-settings-put" => identity_settings_put(&f),
        "identity-settings-get" => identity_settings_get(&f),
        "export" => export(&f),
        "import" => import(&f),
        "hold" => hold(&f),
        "lock-status" => lock_status(&f),
        "take-over" => take_over(&f),
        "schema" => Ok(ok(chelek_literals::schema::out_rows(chelek_literals::schema::register(
            &chelek_literals::schema::version("cks"),
            register::ALL,
            register::COMMON,
        )))),
        _ => Err(Misuse::verb(Some(verb))),
    }
}

fn init(f: &Flags) -> Result<Out, Misuse> {
    let (data, writer, now) = triple(f)?;
    ans((|| {
        a5::doc::need_time(now)?;
        chelek_vault::store::change_global(&data, |g| g.last_writer = writer.clone())?;
        Ok(ok(vec![
            ("data", Out::S(data.clone())),
            ("identities", Out::N(chelek_vault::store::identity_table(&data)?.len() as u64)),
        ]))
    })())
}

fn identity_init(f: &Flags) -> Result<Out, Misuse> {
    let (data, writer, now) = triple(f)?;
    let addr = need(f, "--address")?;
    ans((|| {
        let s = chelek_vault::store::open_write(&data, &addr, &writer, now)?;
        s.init_identity(now)?;
        Ok(ok(vec![
            ("address", Out::S(addr.clone())),
            ("boxes", Out::N(Box_::ALL.len() as u64)),
        ]))
    })())
}

fn put(f: &Flags) -> Result<Out, Misuse> {
    let (data, writer, now) = triple(f)?;
    let addr = need(f, "--address")?;
    let id = need(f, "--id")?;
    let kind_word = need(f, "--kind")?;
    let mut fields = Vec::new();
    for kv in f.many("--field") {
        fields.push(split_once("--field", kv, '=')?);
    }
    let mut parts = Vec::new();
    for np in f.many("--part") {
        let (n, path) = split_once("--part", np, '=')?;
        parts.push((n, read_bounded(&path)?));
    }
    ans((|| {
        let kind = Kind::need(&kind_word)?;
        let s = chelek_vault::store::open_write(&data, &addr, &writer, now)?;
        let rec = s.put(kind, &id, &fields, &parts, now)?;
        Ok(ok(vec![("record", rec.row())]))
    })())
}

fn delete(f: &Flags) -> Result<Out, Misuse> {
    let (data, writer, now) = triple(f)?;
    let addr = need(f, "--address")?;
    let id = need(f, "--id")?;
    let kind = need(f, "--kind")?;
    ans((|| {
        let k = a5::record::Kind::from_word(&kind)
            .ok_or_else(|| a5::fault::Fault::Kind(format!("{kind} 不在记录种类的闭集里")))?;
        let s = chelek_vault::store::open_write(&data, &addr, &writer, now)?;
        s.delete(k, &id)?;
        Ok(ok(vec![("deleted", Out::S(id.clone())), ("kind", Out::S(kind.clone()))]))
    })())
}

fn get(f: &Flags) -> Result<Out, Misuse> {
    let data = need(f, "--data")?;
    let addr = need(f, "--address")?;
    let b = box_of(f)?;
    let id = need(f, "--id")?;
    ans((|| {
        let s = chelek_vault::store::open_read(&data, &addr)?;
        let rec = s.get(b, &id)?;
        let at = chelek_vault::records::record_path(&addr, b, &id, rec.kind).map_err(chelek_vault::records::store_fault)?;
        let logical = at.strip_prefix(&data).map(|r| r.display().to_string()).unwrap_or_else(|_| at.display().to_string());
        let mut fields = rec.fields.clone();
        fields.sort_by(|x, y| x.0.as_bytes().cmp(y.0.as_bytes()));
        Ok(ok(vec![
            (
                "fields",
                Out::A(
                    fields
                        .into_iter()
                        .map(|(k, v)| Out::O(vec![("k", Out::S(k)), ("v", Out::S(v))]))
                        .collect(),
                ),
            ),
            ("logical", Out::S(logical)),
            ("partNames", Out::A(rec.parts.iter().map(|(n, _)| Out::S(n.clone())).collect())),
            ("record", rec.row()),
        ]))
    })())
}

fn part(f: &Flags) -> Result<Out, Misuse> {
    let data = need(f, "--data")?;
    let addr = need(f, "--address")?;
    let b = box_of(f)?;
    let id = need(f, "--id")?;
    let name = need(f, "--name")?;
    let out = f.one("--out").map(str::to_string);
    ans((|| {
        let s = chelek_vault::store::open_read(&data, &addr)?;
        let bytes = s.part(b, &id, &name)?;
        if let Some(o) = &out {
            a5::atomic::write_atomic(o, &bytes)?;
        }
        Ok(ok(vec![
            ("bytes", Out::N(bytes.len() as u64)),
            ("name", Out::S(name.clone())),
        ]))
    })())
}

fn open_file(f: &Flags) -> Result<Out, Misuse> {
    let data = need(f, "--data")?;
    let rel = need(f, "--path")?;
    let out = f.one("--out").map(str::to_string);
    ans((|| {
        use chelek_vault::records::store_fault;
        let p = std::path::Path::new(&rel);
        if p.is_absolute() || p.components().any(|c| !matches!(c, std::path::Component::Normal(_))) {
            return Err(a5::fault::Fault::Name(format!("{rel} 要是数据根里的相对路径")));
        }
        chelek_vault::records::bind(&data).map_err(store_fault)?;
        let at = std::path::Path::new(&data).join(&rel);
        let found = chelek_vault::local::all_files().map_err(store_fault)?.into_iter().find(|x| x.at == at);
        let Some(x) = found else { return Err(a5::fault::Fault::Sealed(format!("swapped · {rel}"))) };
        let plain = chelek_vault::local::read(&x.at, x.doc).map_err(store_fault)?.ok_or_else(|| a5::fault::Fault::Missing(rel.clone()))?;
        let logical = chelek_vault::local::logical_rel(x.doc, &x.rel, &plain).map_err(store_fault)?;
        if let Some(o) = &out {
            a5::atomic::write_atomic(o, &plain)?;
        }
        Ok(ok(vec![
            ("bytes", Out::N(plain.len() as u64)),
            ("disk", Out::S(rel.clone())),
            ("kind", Out::S(x.doc.tag().to_string())),
            ("logical", Out::S(logical)),
        ]))
    })())
}

fn identities(f: &Flags) -> Result<Out, Misuse> {
    let data = need(f, "--data")?;
    ans((|| {
        let ids = chelek_vault::store::identity_table(&data)?;
        Ok(ok(vec![("count", Out::N(ids.len() as u64)), ("identities", Out::A(ids.into_iter().map(Out::S).collect()))]))
    })())
}

fn name(f: &Flags) -> Result<Out, Misuse> {
    let data = need(f, "--data")?;
    let kind_word = need(f, "--kind")?;
    let kind = a5::seam::NameKind::of_tag(&kind_word).ok_or_else(|| Misuse::bad("--kind", &kind_word, chelek_literals::misuse::ONE_OF))?;
    let logical = need(f, "--logical")?;
    ans((|| {
        use chelek_vault::records::store_fault;
        chelek_vault::records::bind(&data).map_err(store_fault)?;
        let token = match kind {
            a5::seam::NameKind::Identity => a5::seam::home_name(&chelek_vault::names::key().map_err(store_fault)?, &logical),
            a5::seam::NameKind::Box(b) => a5::seam::record_name(&chelek_vault::names::key().map_err(store_fault)?, b, &logical),
            a5::seam::NameKind::Staging => chelek_vault::names::key().map_err(store_fault)?.name(chelek_vault::names::Logical::Staging(&logical)),
        };
        Ok(ok(vec![("kind", Out::S(kind.tag().to_string())), ("token", Out::S(token))]))
    })())
}

fn list(f: &Flags) -> Result<Out, Misuse> {
    let data = need(f, "--data")?;
    let addr = need(f, "--address")?;
    let b = box_of(f)?;
    ans((|| {
        let s = chelek_vault::store::open_read(&data, &addr)?;
        let rows = s.list(b)?;
        Ok(ok(vec![
            ("box", Out::S(b.dir().to_string())),
            ("count", Out::N(rows.len() as u64)),
            ("rows", Out::A(rows.iter().map(a5::record::Record::row).collect())),
        ]))
    })())
}

fn settings_put(f: &Flags) -> Result<Out, Misuse> {
    let (data, writer, now) = triple(f)?;
    ans((|| {
        a5::doc::need_time(now)?;
        if let Some(v) = f.one("--active") {
            chelek_vault::accounts::switch(&data, v).map_err(|e| a5::fault::Fault::Missing(format!("{} {}", e.name(), e.detail())))?;
        }
        if let Some(v) = f.one("--language") {
            let lang = chelek_vault::lang::Lang::ALL.into_iter().find(|l| l.as_str() == v).ok_or_else(|| a5::fault::Fault::Form(format!("--language 只收 zh 或 en,给的是 {v}")))?;
            chelek_vault::machine::update(|m| m.lang = Some(lang)).map_err(chelek_vault::records::store_fault)?;
        }
        let g = chelek_vault::store::change_global(&data, |g| {
            g.ready |= f.has("--ready");
            g.last_writer = writer.clone();
        })?;
        Ok(ok(vec![("lastWriter", Out::S(g.last_writer))]))
    })())
}

fn settings_get(f: &Flags) -> Result<Out, Misuse> {
    let data = need(f, "--data")?;
    ans((|| {
        let g = chelek_vault::store::read_global(&data)?;
        let active = chelek_vault::accounts::active(&data).map(Option::unwrap_or_default).map_err(|e| a5::fault::Fault::NoKey(format!("{} {}", e.name(), e.detail())))?;
        Ok(ok(vec![
            ("active", Out::S(active)),
            ("language", Out::S(chelek_vault::machine::read().map_err(chelek_vault::records::store_fault)?.lang.map(|l| l.as_str().to_string()).unwrap_or_default())),
            ("lastWriter", Out::S(g.last_writer.clone())),
            ("ready", Out::B(g.ready)),
        ]))
    })())
}

fn identity_settings_put(f: &Flags) -> Result<Out, Misuse> {
    let (data, writer, now) = triple(f)?;
    let addr = need(f, "--address")?;
    ans((|| {
        let _s = chelek_vault::store::open_write(&data, &addr, &writer, now)?;
        chelek_vault::store::change_identity(&data, &addr, |t| {
            if let Some(v) = f.one("--company") {
                t.company = v.to_string();
            }
        })?;
        let added = f.one("--add-chain") == Some("true");
        if let Some(c) = f.one("--chain") {
            let c: u64 = c.parse().map_err(|_| chelek_store::fault::Fault::Form(format!("--chain 要链号:{c}")))?;
            if added {
                let nodes: Vec<String> = f.many("--endpoint").iter().map(|x| x.to_string()).collect();
                let record = match chelek_literals::constants::network_of(c) {
                    Some(n) => chelek_seal::ground::Chain { nodes, ..chelek_vault::chains::factory(&n) },
                    None => chelek_seal::ground::Chain { nodes, ..chelek_vault::chains::custom(c, 0) },
                };
                chelek_vault::store::change_home(&data, &addr, |s| chelek_vault::chains::put(s, record, chelek_vault::chains::Measured::default()))?;
            } else {
                chelek_vault::store::found_home(&data, &addr, c, f.one("--test-mode") == Some("on"))?;
            }
        }
        let e = f.many("--endpoint");
        if !e.is_empty() && !added {
            chelek_vault::store::write_endpoints(&data, &addr, &e.iter().map(|x| x.to_string()).collect::<Vec<_>>())?;
        }
        Ok(ok(vec![("address", Out::S(addr.clone()))]))
    })())
}

fn identity_settings_get(f: &Flags) -> Result<Out, Misuse> {
    let data = need(f, "--data")?;
    let addr = need(f, "--address")?;
    ans((|| {
        let t = chelek_vault::store::read_identity(&data, &addr)?;
        Ok(ok(vec![
            ("company", Out::S(t.company.clone())),
            ("endpoints", Out::A(chelek_vault::store::rpc_endpoints(&data, &addr, chelek_vault::store::network(&data, &addr)?)?.into_iter().map(Out::S).collect())),
        ]))
    })())
}

fn export(f: &Flags) -> Result<Out, Misuse> {
    let (data, writer, now) = triple(f)?;
    let out = need(f, "--out")?;
    ans((|| {
        let bytes = a5::archive::export(&data, &writer, now)?;
        let (dirs, files, _, _) = a5::archive::read_bundle(&bytes)?;
        a5::atomic::write_atomic(&out, &bytes)?;
        Ok(ok(vec![
            ("bundleBytes", Out::N(bytes.len() as u64)),
            ("dirs", Out::N(dirs.len() as u64)),
            ("files", Out::N(files.len() as u64)),
        ]))
    })())
}

fn import(f: &Flags) -> Result<Out, Misuse> {
    let from = need(f, "--bundle")?;
    let bundle = read_bounded(&from)?;
    let data = need(f, "--data")?;
    ans((|| {
        let n = a5::archive::import(&bundle, &data, &from)?;
        Ok(ok(vec![("files", Out::N(n as u64))]))
    })())
}

fn hold(f: &Flags) -> Result<Out, Misuse> {
    let (data, writer, now) = triple(f)?;
    let addr = need(f, "--address")?;
    ans((|| {
        let s = chelek_vault::store::open_write(&data, &addr, &writer, now)?;
        ready_line(&writer, now);
        let mut sink = String::new();
        let _ = std::io::Read::read_to_string(&mut std::io::stdin(), &mut sink);
        drop(s);
        Ok(ok(vec![("held", Out::B(false)), ("released", Out::B(true)), ("writer", Out::S(writer))]))
    })())
}

fn ready_line(writer: &str, now: u64) {
    use std::io::Write;
    let line = chelek_literals::json::write(&ok(vec![
        ("held", Out::B(true)),
        ("pid", Out::N(u64::from(std::process::id()))),
        ("since", Out::N(now)),
        ("writer", Out::S(writer.to_string())),
    ]));
    let err = std::io::stderr();
    let mut h = err.lock();
    let _ = h.write_all(&line);
    let _ = h.write_all(b"\n");
    let _ = h.flush();
}

fn home_of(data: &str, addr: &str) -> a5::fault::R<std::path::PathBuf> {
    chelek_vault::records::bind(data).map_err(chelek_vault::records::store_fault)?;
    chelek_vault::records::home_of(addr).map_err(chelek_vault::records::store_fault)
}

fn lock_status(f: &Flags) -> Result<Out, Misuse> {
    let data = need(f, "--data")?;
    let addr = need(f, "--address")?;
    ans((|| {
        Ok(match a5::writer::look(&home_of(&data, &addr)?)? {
            Some(h) => ok(vec![
                ("held", Out::B(true)),
                ("pid", h.pid.map_or(Out::Null, |p| Out::N(u64::from(p)))),
                ("since", h.since.map_or(Out::Null, Out::N)),
                ("writer", Out::S(h.who)),
            ]),
            None => ok(vec![("held", Out::B(false))]),
        })
    })())
}

fn take_over(f: &Flags) -> Result<Out, Misuse> {
    let (data, writer, now) = triple(f)?;
    let addr = need(f, "--address")?;
    ans((|| {
        let pen = chelek_vault::pens::take_over(&home_of(&data, &addr)?, &writer, now).map_err(chelek_vault::records::store_fault)?;
        pen.still()?;
        Ok(ok(vec![("writer", Out::S(writer))]))
    })())
}
