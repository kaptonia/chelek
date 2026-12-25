use chelek_chain::kept::Shelf;
use chelek_literals::json::{self, In};
use chelek_seal::envelope::Doc;
use chelek_seal::pen::Pen;
use chelek_store::seam::{F_READING, V_READING};

use crate::fault::{Fault, R};

fn open(bytes: Option<Vec<u8>>) -> R<Vec<(String, In)>> {
    let Some(b) = bytes else { return Ok(Vec::new()) };
    let doc = json::read(&b).map_err(|_| Fault::Form("the last reading is no JSON".into()))?;
    match doc {
        In::Obj(m) if m.iter().any(|(k, v)| k == "v" && v.as_str() == Some(V_READING)) => Ok(m),
        _ => Err(Fault::Form("the last reading is of another form".into())),
    }
}

pub fn part(shelf: &Shelf, name: &str) -> R<Option<In>> {
    let bytes = shelf.read(Doc::Reading, F_READING)?;
    Ok(open(bytes)?.into_iter().find(|(k, _)| k == name).map(|(_, v)| v))
}

pub fn change(shelf: &Shelf, pen: &Pen, name: &str, edit: impl FnOnce(Option<&In>) -> In) -> R<()> {
    Ok(shelf.change(pen, Doc::Reading, F_READING, |was| {
        let mut m = open(was).unwrap_or_default();
        let now = edit(m.iter().find(|(k, _)| k == name).map(|(_, v)| v));
        m.retain(|(k, _)| k != name && k != "v");
        m.push((name.to_string(), now));
        m.push(("v".into(), In::Str(V_READING.into())));
        Ok((json::write_in(&In::Obj(m)), ()))
    })?)
}

pub fn text(b: &[u8]) -> In {
    In::Str(chelek::hexfmt::encode(b))
}

pub fn bytes(v: &In) -> Option<Vec<u8>> {
    chelek::hexfmt::decode(v.as_str()?)
}

pub fn fixed<const N: usize>(v: &In) -> Option<[u8; N]> {
    bytes(v)?.try_into().ok()
}

pub fn number(n: u64) -> In {
    In::Str(n.to_string())
}

pub fn small(v: &In) -> Option<u64> {
    v.as_str()?.parse().ok()
}
