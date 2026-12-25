use chelek::json::Value;
use chelek::{hexfmt, seam};
use chelek_literals::literals::DOC_RECEIPT_SIGNATURE;
use chelek_rules::receipt::{DealName, Receipt};

type At = [u8; 20];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Signed {
    pub deal: DealName,
    pub signer: At,
    pub receipt: Receipt,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NotTaken {
    Form(&'static str),
    OtherDeal(DealName),
    NotListed(At),
    OtherSigner { said: At, signed: Option<At> },
    Held(usize),
}

impl NotTaken {
    pub const fn word(&self) -> &'static str {
        match self {
            NotTaken::Form(_) => "form",
            NotTaken::OtherDeal(_) => "other-deal",
            NotTaken::NotListed(_) => "not-listed",
            NotTaken::OtherSigner { .. } => "other-signer",
            NotTaken::Held(_) => "held",
        }
    }
}

const MEMBERS: [&str; 4] = ["deal", "sig", "signer", "v"];

fn fixed<const N: usize>(v: &Value, k: &str) -> Option<[u8; N]> {
    let text = v.member(k)?.as_str().filter(|s| hexfmt::is_lower_bytes(s))?;
    hexfmt::decode(text)?.try_into().ok()
}

pub fn read(bytes: &[u8]) -> Result<Signed, &'static str> {
    let v = seam::accept(bytes).map_err(|_| "canon")?;
    let Value::Obj(ms) = &v else { return Err("canon") };
    if ms.len() != MEMBERS.len() || !MEMBERS.iter().all(|k| ms.iter().any(|(m, _)| m == k)) {
        return Err("members");
    }
    if v.member("v").and_then(Value::as_str) != Some(DOC_RECEIPT_SIGNATURE) {
        return Err("v");
    }
    let deal = DealName(fixed(&v, "deal").ok_or("deal")?);
    let signer = fixed(&v, "signer").ok_or("signer")?;
    let receipt = fixed(&v, "sig").and_then(Receipt::from_wallet).ok_or("sig")?;
    if deal.signed_by(&receipt).is_none() {
        return Err("sig");
    }
    Ok(Signed { deal, signer, receipt })
}

pub fn take(bytes: &[u8], deal: &DealName, signers: &[At], held: &[Option<Receipt>]) -> Result<(usize, Receipt), NotTaken> {
    let s = read(bytes).map_err(NotTaken::Form)?;
    if s.deal != *deal {
        return Err(NotTaken::OtherDeal(s.deal));
    }
    let place = signers.iter().position(|a| *a == s.signer).ok_or(NotTaken::NotListed(s.signer))?;
    let signed = deal.signed_by(&s.receipt);
    if signed != Some(s.signer) {
        return Err(NotTaken::OtherSigner { said: s.signer, signed });
    }
    if held.get(place).copied().flatten().is_some() {
        return Err(NotTaken::Held(place));
    }
    Ok((place, s.receipt))
}

pub fn write(s: &Signed) -> Vec<u8> {
    let text = |b: &[u8]| Value::Str(hexfmt::encode(b));
    seam::write(&Value::Obj(vec![
        ("deal".into(), text(&s.deal.0)),
        ("sig".into(), text(&s.receipt.0)),
        ("signer".into(), text(&s.signer)),
        ("v".into(), Value::Str(DOC_RECEIPT_SIGNATURE.into())),
    ]))
}
