use chelek_literals::names::{self, Kind as Named};
use chelek_proposal::{Document, Proposal};

use crate::kind::{self, Broken, Doc, Kind};
use crate::receipt::Signed;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Given<'a> {
    pub name: &'a str,
    pub bytes: &'a [u8],
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Original {
    Here(usize),
    Changed(usize),
    Missing,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Carried {
    pub file: usize,
    pub proposal: Proposal,
    pub originals: Vec<Original>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Bundle {
    pub proposals: Vec<Carried>,
    pub charters: Vec<(usize, chelek_charter::Charter)>,
    pub receipts: Vec<(usize, Signed)>,
    pub broken: Vec<(usize, Kind, Broken)>,
    pub repeats: Vec<(usize, usize)>,
    pub unused: Vec<usize>,
}

fn composed(name: &str) -> String {
    names::encode(Named::Attachment, name).map(|raw| names::shown(Named::Attachment, &raw)).unwrap_or_else(|_| name.to_string())
}

pub fn shown(d: &Document) -> String {
    names::shown(Named::Attachment, &d.name)
}

pub fn gather(files: &[Given<'_>]) -> Bundle {
    let hashes: Vec<[u8; 32]> = files.iter().map(|f| kind::hash(f.bytes)).collect();
    let mut out = Bundle::default();
    let mut read = Vec::with_capacity(files.len());
    for (i, f) in files.iter().enumerate() {
        match hashes[..i].iter().position(|h| h == &hashes[i]) {
            Some(first) => {
                out.repeats.push((i, first));
                read.push(None);
            }
            None => read.push(kind::read(f.bytes)),
        }
    }
    let registered: Vec<[u8; 32]> = read.iter().filter_map(|r| if let Some((_, Ok(Doc::Proposal(p)))) = r { Some(p.said.documents.iter().map(|d| d.sha256)) } else { None }).flatten().collect();
    let mut used: Vec<bool> = files.iter().enumerate().map(|(i, _)| out.repeats.iter().any(|(r, _)| *r == i)).collect();
    for (i, r) in read.into_iter().enumerate() {
        let original = registered.contains(&hashes[i]);
        let Some((kind, doc)) = r.filter(|_| !original) else { continue };
        used[i] = true;
        match doc {
            Ok(Doc::Proposal(p)) => out.proposals.push(Carried { file: i, proposal: *p, originals: Vec::new() }),
            Ok(Doc::Charter(c)) => out.charters.push((i, *c)),
            Ok(Doc::Receipt(s)) => out.receipts.push((i, s)),
            Err(why) => out.broken.push((i, kind, why)),
        }
    }
    let here = |d: &Document| hashes.iter().position(|h| *h == d.sha256);
    for d in out.proposals.iter().flat_map(|p| &p.proposal.said.documents) {
        if let Some(i) = here(d) {
            used[i] = true;
        }
    }
    let names: Vec<String> = files.iter().map(|f| composed(f.name)).collect();
    let free = used.clone();
    for p in out.proposals.iter_mut() {
        for d in &p.proposal.said.documents {
            let named = || (0..files.len()).find(|i| !free[*i] && names[*i] == shown(d));
            p.originals.push(match here(d) {
                Some(i) => Original::Here(i),
                None => named().map_or(Original::Missing, |i| {
                    used[i] = true;
                    Original::Changed(i)
                }),
            });
        }
    }
    out.unused = (0..files.len()).filter(|i| !used[*i]).collect();
    out
}
