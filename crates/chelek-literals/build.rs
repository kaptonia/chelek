#[path = "../chelek-standard/solsrc.rs"]
#[allow(dead_code)]
mod solsrc;
#[path = "solerrors.rs"]
#[allow(dead_code)]
mod solerrors;
#[path = "lawread.rs"]
mod lawread;
#[path = "solcalls.rs"]
mod solcalls;

use std::fmt::Write as _;
use std::path::{Path, PathBuf};

const VIEWS: [&str; 4] = ["calendarBound", "wallet", "ledger", "holds"];
const NOTE: [&str; 1] = ["note"];

fn text(at: &Path) -> String {
    println!("cargo:rerun-if-changed={}", at.display());
    std::fs::read_to_string(at).unwrap_or_else(|e| panic!("{} reads: {e}", at.display()))
}

fn put(name: &str, out: &str) {
    let dest = Path::new(&std::env::var("OUT_DIR").expect("cargo sets OUT_DIR")).join(name);
    std::fs::write(&dest, out).unwrap_or_else(|e| panic!("{} writes: {e}", dest.display()));
}

fn main() {
    let here = PathBuf::from(std::env::var("CARGO_MANIFEST_DIR").expect("cargo sets the manifest dir"));
    let base = here.join("../../base");
    for own in ["../chelek-standard/solsrc.rs", "solerrors.rs", "lawread.rs", "solcalls.rs"] {
        println!("cargo:rerun-if-changed={own}");
    }
    let standard = base.join("chelek/standard/src");
    println!("cargo:rerun-if-changed={}", standard.display());
    let mut files = solerrors::sol_files(&standard);
    files.push(base.join("galeed-core/contracts/src/GaleedSuccessionBook.sol"));
    let sources: Vec<(String, String)> = files.iter().map(|p| (p.display().to_string(), text(p))).collect();
    let items = solsrc::read(&sources);

    let (rows, counts) = solerrors::group_rows("chelek", &sources);
    let mut out = String::from("pub const ERRORS: &[(&str, &str, &str)] = &[\n");
    for (label, name, sig) in &rows {
        writeln!(out, "    ({label:?}, {name:?}, {sig:?}),").expect("writes");
    }
    out.push_str("];\n\npub const DECLARED: &[(&str, usize)] = &[\n");
    for (label, n) in &counts {
        writeln!(out, "    ({label:?}, {n}),").expect("writes");
    }
    out.push_str("];\n");
    put("contract_errors.rs", &out);

    let mut out = String::from("pub const ENTRIES: &[(&str, &str, bool, &[&str], &[(&str, &str)])] = &[\n");
    for r in solcalls::rows(&sources) {
        writeln!(out, "    ({:?}, {:?}, {}, &{:?}, &{:?}),", r.contract, r.name, r.writes, r.own, r.brings).expect("writes");
    }
    out.push_str("];\n");
    put("contract_entries.rs", &out);

    let mut out = String::from("pub const EVENTS: &[(&str, &str, &str, &[bool])] = &[\n");
    for i in items.iter().filter(|i| i.kind == "event") {
        writeln!(out, "    ({:?}, {:?}, {:?}, &{:?}),", i.contract, i.name, i.sig, i.indexed).expect("writes");
    }
    out.push_str("];\n");
    put("contract_events.rs", &out);

    let of = |name: &str| sources.iter().find(|(p, _)| Path::new(p).file_name().is_some_and(|f| f == name)).map(|(_, t)| t.as_str()).unwrap_or_else(|| panic!("{name} is in the base"));
    let docs = ["chelek/standard/CODEHASH.md", "docs/chelek-charter-v1.md", "docs/chelek-proposal-v1.md", "docs/eravon-standard-v1.md", "galeed-core/contracts/CODEHASH.md"].map(|d| text(&base.join(d)));
    let law = lawread::read(&lawread::Sources { company: of("Chelek.sol"), book: of("ChelekBook.sol"), identity: &docs[0], charter: &docs[1], proposal: &docs[2], family: &docs[3], succession: &docs[4] }).unwrap_or_else(|e| panic!("{e}"));
    let named = |contract: &str, names: &[&str]| -> Vec<String> {
        names
            .iter()
            .map(|v| {
                let hit: Vec<&str> = items.iter().filter(|i| i.contract == contract && i.kind == "function" && i.name == *v).map(|i| i.sig.as_str()).collect();
                let [one] = hit.as_slice() else { panic!("{contract}.sol gives {} functions named {v}", hit.len()) };
                one.to_string()
            })
            .collect()
    };
    let (views, note) = (named("Chelek", &VIEWS), named("ChelekBook", &NOTE));
    let mut out = String::new();
    for (name, value) in &law.strings {
        writeln!(out, "pub const {name}: &str = {value:?};").expect("writes");
        if let Some(hex) = value.strip_prefix("0x") {
            let bytes: Vec<u8> = (0..hex.len() / 2).map(|i| u8::from_str_radix(&hex[2 * i..2 * i + 2], 16).unwrap_or_else(|e| panic!("{name} is not hex: {e}"))).collect();
            writeln!(out, "pub const {name}_BYTES: [u8; {}] = {bytes:?};", bytes.len()).expect("writes");
        }
    }
    for (name, n) in &law.numbers {
        writeln!(out, "pub const {name}: usize = {n};").expect("writes");
    }
    for (name, list) in law.lists.iter().map(|(n, l)| (*n, l)).chain([("COMPANY_VIEWS", &views), ("BOOK_NOTE", &note)]) {
        writeln!(out, "pub const {name}: [&str; {}] = {list:?};", list.len()).expect("writes");
    }
    put("law.rs", &out);
}
