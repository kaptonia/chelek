#[path = "solsrc.rs"]
#[allow(dead_code)]
mod solsrc;

use std::fmt::Write as _;
use std::path::{Path, PathBuf};

const HOUSES: [(&str, &str); 7] = [
    ("Chelek", "company"),
    ("ChelekWallet", "wallet"),
    ("ChelekLedger", "ledger"),
    ("ChelekBook", "book"),
    ("ChelekClock", "clock"),
    ("ChelekCopies", "copies"),
    ("GaleedSuccessionBook", "succession"),
];
const FACES: [&str; 2] = ["IERC20", "IPriceFeed"];

fn text(at: &Path) -> (String, String) {
    println!("cargo:rerun-if-changed={}", at.display());
    (at.display().to_string(), std::fs::read_to_string(at).unwrap_or_else(|e| panic!("{} reads: {e}", at.display())))
}

fn main() {
    println!("cargo:rerun-if-changed=solsrc.rs");
    let base = PathBuf::from(std::env::var("CARGO_MANIFEST_DIR").expect("cargo sets the manifest dir")).join("../../base");
    let standard = base.join("chelek/standard/src");
    println!("cargo:rerun-if-changed={}", standard.display());
    let mut files: Vec<PathBuf> = std::fs::read_dir(&standard).unwrap_or_else(|e| panic!("{} reads: {e}", standard.display())).flatten().map(|e| e.path()).filter(|p| p.extension().is_some_and(|x| x == "sol")).collect();
    files.sort();
    files.push(base.join("galeed-core/contracts/src/GaleedSuccessionBook.sol"));
    let mut items = solsrc::read(&files.iter().map(|p| text(p)).collect::<Vec<_>>());
    items.extend(solsrc::read(&[text(&base.join("eravon-standard/src/interfaces.sol"))]).into_iter().filter(|i| i.contract == "IPriceFeed"));

    let mut out = String::from("pub mod src_abi {\n");
    for it in items.iter().filter(|i| i.kind == "function" && FACES.contains(&i.contract.as_str())) {
        let name = format!("{}_{}", solsrc::upper_snake(&it.contract), solsrc::upper_snake(&it.name));
        writeln!(out, "    pub const {name}: &str = {:?};\n    pub const {name}_RETURNS: &str = {:?};", it.sig, it.returns).expect("writes");
        for (i, col) in it.return_names.iter().enumerate().filter(|(_, n)| !n.is_empty()) {
            writeln!(out, "    pub const {name}_COL_{}: usize = {i};", solsrc::upper_snake(col)).expect("writes");
        }
    }
    out.push_str("}\n");
    let (mut events, mut funs) = (String::new(), String::new());
    for (contract, house) in HOUSES {
        let own: Vec<&solsrc::Item> = items.iter().filter(|i| i.contract == contract && i.kind != "error").collect();
        assert!(!own.is_empty(), "the base declares {contract}");
        let types = if own.iter().any(|i| i.kind == "event") { "{Ev, Fun}" } else { "Fun" };
        writeln!(out, "pub mod {house} {{\n    use super::{types};").expect("writes");
        let mut names: Vec<String> = Vec::new();
        for it in own {
            let n = if it.kind == "event" { format!("EV_{}", solsrc::upper_snake(&it.name)) } else { solsrc::upper_snake(&it.name) };
            assert!(!names.contains(&n), "{contract} gives {n} twice");
            if it.kind == "event" {
                writeln!(out, "    pub const {n}: Ev = Ev {{ name: {:?}, sig: {:?}, indexed: &{:?} }};", it.name, it.sig, it.indexed).expect("writes");
                writeln!(events, "    {house}::{n},").expect("writes");
            } else {
                writeln!(out, "    pub const {n}: Fun = Fun {{ name: {:?}, sig: {:?} }};\n    pub const {n}_OUT: &str = {:?};", it.name, it.sig, it.returns).expect("writes");
                writeln!(funs, "    ({house:?}, {house}::{n}, {}),", it.writes).expect("writes");
            }
            names.push(n);
        }
        out.push_str("}\n");
    }
    write!(out, "pub const EVENTS: &[Ev] = &[\n{events}];\npub const FUNS: &[(&str, Fun, bool)] = &[\n{funs}];\n").expect("writes");
    let dest = Path::new(&std::env::var("OUT_DIR").expect("cargo sets OUT_DIR")).join("abi_gen.rs");
    std::fs::write(&dest, out).unwrap_or_else(|e| panic!("{} writes: {e}", dest.display()));
}
