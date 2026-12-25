use std::path::Path;

use chelek_literals::json::Out;
use chelek_seal::envelope::Doc;
use chelek_seal::keybox::LocalKey;

use crate::doc;
use crate::fault::{Fault, R};
use crate::{cells, seam};

pub const KEPT: usize = 4_096;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum What {
    Words,
    Proposal,
    Original,
    Charter,
    Receipt,
    Statement,
}

impl What {
    pub const ALL: [What; 6] = [What::Words, What::Proposal, What::Original, What::Charter, What::Receipt, What::Statement];

    pub const fn word(self) -> &'static str {
        match self {
            What::Words => "words",
            What::Proposal => "proposal",
            What::Original => "original",
            What::Charter => "charter",
            What::Receipt => "receipt",
            What::Statement => "statement",
        }
    }

    fn need(s: &str) -> R<What> {
        What::ALL.into_iter().find(|w| w.word() == s).ok_or_else(|| Fault::Form(format!("明文导出件的种类不在闭集里:{s:?}")))
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Export {
    pub path: String,
    pub what: What,
    pub sha256: String,
    pub at: u64,
}

fn read(bytes: &[u8]) -> R<Vec<Export>> {
    let v = doc::open(seam::V_EXPORTS, bytes)?;
    doc::need_arr(&v, "rows")?.iter().map(|r| Ok(Export { path: doc::need_str(r, "path")?, what: What::need(&doc::need_str(r, "what")?)?, sha256: doc::need_str(r, "sha256")?, at: doc::need_u64(r, "at")? })).collect()
}

fn written(rows: &[Export]) -> Vec<u8> {
    let row = |e: &Export| Out::O(vec![("at", Out::N(e.at)), ("path", Out::S(e.path.clone())), ("sha256", Out::S(e.sha256.clone())), ("what", Out::S(e.what.word().into()))]);
    doc::seal(seam::V_EXPORTS, vec![("rows", Out::A(rows.iter().map(row).collect()))])
}

pub fn note(machine: &Path, key: &LocalKey, path: &str, what: What, bytes: &[u8], now: u64) -> R<()> {
    note_all(machine, key, &[(path.to_string(), what, chelek::hexfmt::encode(&chelek::cryptox::sha256(bytes)))], now)
}

pub fn note_all(machine: &Path, key: &LocalKey, wrote: &[(String, What, String)], now: u64) -> R<()> {
    cells::change(machine, Doc::GlobalSettings, seam::F_EXPORTS, key, |was| {
        let mut rows = was.map_or_else(|| Ok(Vec::new()), |b| read(&b))?;
        rows.retain(|r| !wrote.iter().any(|(p, _, _)| *p == r.path));
        rows.extend(wrote.iter().map(|(path, what, sha256)| Export { path: path.clone(), what: *what, sha256: sha256.clone(), at: now }));
        let over = rows.len().saturating_sub(KEPT);
        rows.drain(..over);
        Ok((written(&rows), ()))
    })
}

pub fn forget(machine: &Path, key: &LocalKey, wrote: &[(String, What, String)]) -> R<()> {
    cells::change(machine, Doc::GlobalSettings, seam::F_EXPORTS, key, |was| {
        let mut rows = was.map_or_else(|| Ok(Vec::new()), |b| read(&b))?;
        rows.retain(|r| !wrote.iter().any(|(p, w, h)| *p == r.path && *w == r.what && *h == r.sha256));
        Ok((written(&rows), ()))
    })
}

pub fn list(machine: &Path, key: &LocalKey) -> R<Vec<Export>> {
    cells::read(machine, Doc::GlobalSettings, seam::F_EXPORTS, key)?.map_or_else(|| Ok(Vec::new()), |b| read(&b))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_file_written_out_is_listed_once_with_its_kind_and_hash_and_the_oldest_go_first() {
        let one = |i: usize| Export { path: format!("/out/提案-{i}/proposal.json"), what: What::Proposal, sha256: "0xab".into(), at: 9 };
        let rows: Vec<Export> = (0..3).map(one).collect();
        assert_eq!(read(&written(&rows)), Ok(rows));
        for what in What::ALL {
            assert_eq!(What::need(what.word()), Ok(what));
        }
        assert!(What::need("key").is_err());
    }
}
