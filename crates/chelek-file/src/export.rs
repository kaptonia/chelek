use std::collections::HashSet;

use chelek_literals::constants::{FILE_MAX, FOLDER_BYTES_MAX, FOLDER_FILES_MAX, SIDE_FILES};
use chelek_proposal::{Document, Fault};

use crate::bundle::shown;
use crate::kind::hash;

pub const LONGEST: usize = 180;
const EXTENSION: usize = 24;

#[derive(Clone, Copy, Debug)]
pub struct Body<'a> {
    pub hash: [u8; 32],
    pub bytes: &'a [u8],
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Folder {
    pub name: String,
    pub files: Vec<(String, Vec<u8>)>,
    pub missing: Vec<Document>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum NotWritten {
    NoBody,
    Mismatch { said: [u8; 32], is: [u8; 32] },
    Law(Fault),
    TwoOnOneChain(u64),
    TooLarge(String),
    TooMany,
}

fn plain(name: &str) -> String {
    let odd = |c: char| c.is_control() || c.is_whitespace() || matches!(c, '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|');
    let mut out = String::with_capacity(name.len());
    for c in name.chars() {
        let c = if odd(c) { '-' } else { c };
        if !(c == '-' && out.ends_with('-')) {
            out.push(c);
        }
    }
    let out = out.trim_end_matches(['.', '-']).trim_start_matches(['.', '-']).to_string();
    let stem = out.split('.').next().unwrap_or_default().to_ascii_uppercase();
    let device = ["CON", "PRN", "AUX", "NUL"].contains(&stem.as_str()) || ((stem.starts_with("COM") || stem.starts_with("LPT")) && stem.len() == 4 && stem.ends_with(|c: char| c.is_ascii_digit()));
    if out.is_empty() || device { format!("_{out}") } else { out }
}

fn cut(s: &str, most: usize) -> &str {
    let mut at = most.min(s.len());
    while !s.is_char_boundary(at) {
        at -= 1;
    }
    &s[..at]
}

fn parted(name: &str) -> (&str, &str) {
    match name.rfind('.') {
        Some(i) if i > 0 && name.len() - i <= EXTENSION => name.split_at(i),
        _ => (name, ""),
    }
}

fn numbered(name: &str, n: u32) -> String {
    let (stem, ext) = parted(name);
    let tail = if n == 1 { String::new() } else { format!("-{n}") };
    format!("{}{tail}{ext}", cut(stem, LONGEST - ext.len() - tail.len()))
}

fn folded(name: &str) -> String {
    let low = name.to_lowercase();
    chelek_literals::names::encode(chelek_literals::names::Kind::Attachment, &low).unwrap_or(low)
}

pub fn apart(taken: &mut HashSet<String>, name: &str) -> String {
    let name = plain(name);
    let mut n = 1;
    loop {
        let got = numbered(&name, n);
        if taken.insert(folded(&got)) {
            return got;
        }
        n += 1;
    }
}

pub fn folder(title: &str, bodies: &[Body<'_>], originals: &[&[u8]]) -> Result<Folder, NotWritten> {
    let mut read = Vec::with_capacity(bodies.len());
    for b in bodies {
        let is = hash(b.bytes);
        if is != b.hash {
            return Err(NotWritten::Mismatch { said: b.hash, is });
        }
        read.push((chelek_proposal::check(b.bytes).map_err(NotWritten::Law)?, b.bytes));
    }
    read.sort_by_key(|(p, _)| p.said.chain);
    if let Some(w) = read.windows(2).find(|w| w[0].0.said.chain == w[1].0.said.chain) {
        return Err(NotWritten::TwoOnOneChain(w[0].0.said.chain));
    }
    let lowest = &read.first().ok_or(NotWritten::NoBody)?.0;
    let short = chelek::hexfmt::encode(&lowest.hash[..4]);
    let name = format!("{}-{}", cut(&plain(title), LONGEST - 9), &short[2..]);
    let mut taken: HashSet<String> = SIDE_FILES.iter().map(|s| folded(s)).collect();
    let mut out = Folder { name, files: Vec::new(), missing: Vec::new() };
    for (p, bytes) in &read {
        let own = if read.len() == 1 { "proposal.json".to_string() } else { format!("proposal-{}.json", p.said.chain) };
        out.files.push((apart(&mut taken, &own), bytes.to_vec()));
    }
    let held: Vec<([u8; 32], &[u8])> = originals.iter().map(|b| (hash(b), *b)).collect();
    let mut done = HashSet::new();
    for d in read.iter().flat_map(|(p, _)| &p.said.documents).filter(|d| done.insert(d.sha256)) {
        match held.iter().find(|(h, _)| *h == d.sha256) {
            Some((_, bytes)) => out.files.push((apart(&mut taken, &shown(d)), bytes.to_vec())),
            None => out.missing.push(d.clone()),
        }
    }
    if let Some((n, _)) = out.files.iter().find(|(_, b)| b.len() as u64 > FILE_MAX) {
        return Err(NotWritten::TooLarge(n.clone()));
    }
    if out.files.len() > FOLDER_FILES_MAX || out.files.iter().map(|(_, b)| b.len() as u64).sum::<u64>() > FOLDER_BYTES_MAX {
        return Err(NotWritten::TooMany);
    }
    Ok(out)
}
