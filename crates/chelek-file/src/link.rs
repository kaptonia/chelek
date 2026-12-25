use chelek::hexfmt;
use chelek_literals::literals::COMPANY_LINK;

pub const LONGEST: usize = 256;
pub const WIDEST: u64 = (1 << 53) - 1;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Pointed {
    pub chain: u64,
    pub company: [u8; 20],
    pub founded_at: Option<u64>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum NotTaken {
    Other(String),
    Broken,
}

fn scheme(text: &str) -> Option<(String, &str)> {
    let (name, rest) = text.split_once(':')?;
    let shaped = name.starts_with(|c: char| c.is_ascii_alphabetic()) && name.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '+' | '-' | '.'));
    shaped.then(|| (name.to_ascii_lowercase(), rest))
}

fn number(s: &str, nought: bool) -> Option<u64> {
    let digits = !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit()) && (!s.starts_with('0') || (nought && s == "0"));
    if !digits {
        return None;
    }
    s.parse().ok().filter(|n| *n <= WIDEST)
}

pub fn company(text: &str) -> Result<Pointed, NotTaken> {
    let text = text.trim_ascii();
    let (ours, first) = COMPANY_LINK.trim_end_matches('/').split_once("://").ok_or(NotTaken::Broken)?;
    let (name, rest) = scheme(text).ok_or(NotTaken::Broken)?;
    if name != ours {
        return Err(NotTaken::Other(name));
    }
    let rest = rest.strip_prefix("//").ok_or(NotTaken::Broken)?;
    let (path, query) = rest.split_once('?').map_or((rest, None), |(p, q)| (p, Some(q)));
    let (head, rest) = path.split_once('/').unwrap_or((path, ""));
    if !head.eq_ignore_ascii_case(first) {
        return Err(if head.is_empty() { NotTaken::Broken } else { NotTaken::Other(name) });
    }
    let odd = !text.is_ascii() || text.len() > LONGEST || text.contains(['%', '#']);
    if odd {
        return Err(NotTaken::Broken);
    }
    let (chain, at) = rest.split_once('/').ok_or(NotTaken::Broken)?;
    let chain = number(chain, false).ok_or(NotTaken::Broken)?;
    let at = at.to_ascii_lowercase();
    let company = Some(at.as_str()).filter(|a| hexfmt::is_hex20(a)).and_then(hexfmt::decode).and_then(|b| b.try_into().ok()).ok_or(NotTaken::Broken)?;
    let mut founded_at = None;
    for part in query.into_iter().flat_map(|q| q.split('&')) {
        let (k, v) = part.split_once('=').unwrap_or((part, ""));
        if k != "b" {
            continue;
        }
        let block = number(v, true).ok_or(NotTaken::Broken)?;
        if founded_at.replace(block).is_some() {
            return Err(NotTaken::Broken);
        }
    }
    Ok(Pointed { chain, company, founded_at })
}
