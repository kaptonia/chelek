#![forbid(unsafe_code)]

use std::ffi::{OsStr, OsString};
use std::io::{Read as _, Write as _};
use std::process::ExitCode;

const FILE_BOUND: u64 = 16 * 1024 * 1024;
const EXIT_MISUSE: u8 = 2;

fn read(path: &OsStr) -> Option<Vec<u8>> {
    let mut b = Vec::new();
    std::fs::File::open(path).ok()?.take(FILE_BOUND + 1).read_to_end(&mut b).ok()?;
    (b.len() as u64 <= FILE_BOUND).then_some(b)
}

fn main() -> ExitCode {
    let argv: Vec<OsString> = std::env::args_os().skip(1).collect();
    chelek_literals::trace::entry("chp", chelek_literals::trace::Feature::K4, argv.first().and_then(|a| a.to_str()).unwrap_or(""));
    match chelek_proposal::answer::answer(&argv, &read) {
        Ok(out) => {
            let mut to = std::io::stdout().lock();
            if to.write_all(&out).and_then(|()| to.flush()).is_ok() { ExitCode::SUCCESS } else { ExitCode::from(EXIT_MISUSE) }
        }
        Err(m) => {
            eprintln!("chp: {}", m.said());
            ExitCode::from(EXIT_MISUSE)
        }
    }
}
