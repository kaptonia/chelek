#![forbid(unsafe_code)]

use std::process::ExitCode;

use chelek_literals as k7;
use chelek_literals::misuse::{self, Misuse};
use chelek_literals::json::Out;

#[allow(dead_code)]
const EXIT_OK: u8 = 0;
const EXIT_COLLISION: u8 = 1;
const EXIT_MISUSE: u8 = 2;

fn argv() -> Option<Vec<String>> {
    std::env::args_os().skip(1).map(|a| a.into_string().ok()).collect()
}

fn main() -> ExitCode {
    if let Some(a) = argv() {
        misuse::keep_arguments(&a);
    }
    match run() {
        Ok(code) => ExitCode::from(code),
        Err(m) => {
            m.say("chelek-literals-check");
            ExitCode::from(EXIT_MISUSE)
        }
    }
}

mod register {
    use chelek_literals::schema::{Arg, Verb, T_PATH};

    pub const ALL: &[Verb] = &[
        Verb::plain("", &[Arg::need("--galeed", T_PATH), Arg::need("--zikaron", T_PATH), Arg::need("--eravon", T_PATH), Arg::need("--eravon-app", T_PATH), Arg::opt("--miknah", T_PATH)]),
        chelek_literals::door::VERBS[0],
        chelek_literals::door::VERBS[1],
        chelek_literals::door::VERBS[2],
        chelek_literals::door::VERBS[3],
        chelek_literals::door::VERBS[4],
        chelek_literals::door::VERBS[5],
        Verb::plain("schema", &[]),
    ];
}

fn run() -> Result<u8, Misuse> {
    let first = argv().and_then(|a| a.into_iter().next()).unwrap_or_default();
    k7::trace::entry("chelek-literals-check", k7::trace::Feature::K2, &first);
    if argv().map(|a| a == ["schema"]).unwrap_or(false) {
        let mut rows = k7::schema::out_rows(k7::schema::register(
            &k7::schema::version("chelek-literals-check"),
            register::ALL,
            &[],
        ));
        rows.push(("ok", Out::B(true)));
        print(&Out::O(rows));
        return Ok(EXIT_OK);
    }
    if let Some(said) = argv().as_deref().and_then(k7::door::ask) {
        let (v, code) = said?;
        print(&v);
        return Ok(code);
    }
    let files = args()?;

    k7::preflight().map_err(|code| Misuse::args(coded(code, "本二进制的自检没过", "this binary's self-check failed")))?;

    let mut families = vec![k7::own_family()];
    for (family, path) in &files {
        families.push(read_family(path, family)?);
    }

    let (collisions, shared) = k7::shared::split(k7::FAMILY, k7::check::distinct(&families));
    let ok = collisions.is_empty();

    print(&Out::O(vec![
        ("v", Out::S(k7::ANSWER_VERSION.to_string())),
        ("ok", Out::B(ok)),
        (
            "families",
            Out::A(
                families
                    .iter()
                    .map(|f| {
                        Out::O(vec![
                            ("name", Out::S(f.name.clone())),
                            ("source", Out::S(f.source.clone())),
                            ("count", Out::N(f.literals.len() as u64)),
                        ])
                    })
                    .collect(),
            ),
        ),
        (
            "collisions",
            Out::A(
                collisions
                    .iter()
                    .map(|c| {
                        Out::O(vec![
                            ("literal", Out::S(c.literal.clone())),
                            (
                                "families",
                                Out::A(c.families.iter().map(|n| Out::S(n.clone())).collect()),
                            ),
                        ])
                    })
                    .collect(),
            ),
        ),
        (
            "shared",
            Out::A(shared.iter().map(|(c, why)| Out::O(vec![("literal", Out::S(c.literal.clone())), ("families", Out::A(c.families.iter().map(|n| Out::S(n.clone())).collect())), ("why", Out::S(why.name().to_string()))])).collect()),
        ),
        ("constants", k7::door::facts()),
    ]));

    Ok(if ok { EXIT_OK } else { EXIT_COLLISION })
}

const FILES: [(&str, &str); 5] = [("--galeed", "galeed"), ("--zikaron", "zikaron"), ("--eravon", FOREIGN), ("--eravon-app", FOREIGN), ("--miknah", "miknah")];

const FOREIGN: &str = k7::literals::VENUE_TAGS[0];

fn args() -> Result<Vec<(&'static str, String)>, Misuse> {
    let given = argv().ok_or_else(Misuse::not_text)?;
    let pairs = k7::schema::read_pairs(&given)?;
    if let Some((other, _)) = pairs.iter().find(|(k, _)| !FILES.iter().any(|(f, _)| f == k)) {
        return Err(Misuse::unknown_arg("", other));
    }
    let mut out = Vec::new();
    for (flag, family) in FILES {
        match pairs.iter().filter(|(k, _)| k == flag).map(|(_, v)| v).collect::<Vec<_>>().as_slice() {
            [one] => out.push((family, one.to_string())),
            [] if flag == "--miknah" => {}
            [] => return Err(Misuse::missing(flag)),
            _ => return Err(Misuse::repeated(flag)),
        }
    }
    Ok(out)
}

fn coded(code: &'static str, zh: &str, en: &str) -> misuse::Said {
    let leak = |s: String| -> &'static str { Box::leak(s.into_boxed_str()) };
    misuse::said(leak(format!("{zh}({code})")), leak(format!("{en} ({code})")))
}

const FILE_BOUND: u64 = 16 * 1024 * 1024;

fn read_family(path: &str, family: &str) -> Result<k7::foreign::Family, Misuse> {
    let meta = std::fs::metadata(path).map_err(|_| Misuse::unreadable(path, misuse::UNREADABLE))?;
    if !meta.is_file() || meta.len() > FILE_BOUND {
        return Err(Misuse::unreadable(path, misuse::TOO_BIG));
    }
    let bytes = std::fs::read(path).map_err(|_| Misuse::unreadable(path, misuse::UNREADABLE))?;
    let text = String::from_utf8(bytes).map_err(|_| Misuse::unreadable(path, misuse::said("不是 UTF-8 文本", "not UTF-8 text")))?;
    k7::foreign::literals_of(&text, family, path).map_err(|code| Misuse::unreadable(path, coded(code, "这份登记簿里取不到这一家的字面", "this registry yields no literals of that family")))
}

fn print(v: &Out) {
    use std::io::Write;
    let bytes = k7::json::write(v);
    let out = std::io::stdout();
    let mut h = out.lock();
    if h.write_all(&bytes).is_err() || h.flush().is_err() {
        std::process::exit(EXIT_MISUSE as i32);
    }
}
