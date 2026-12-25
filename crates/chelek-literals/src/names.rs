use unicode_normalization::UnicodeNormalization as _;

use crate::literals as lit;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Department,
    Attachment,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Refused {
    Empty,
    Unseen,
    Reserved,
}

impl Refused {
    pub const ALL: [Refused; 3] = [Refused::Empty, Refused::Unseen, Refused::Reserved];

    pub const fn word(self) -> &'static str {
        match self {
            Refused::Empty => "name-empty",
            Refused::Unseen => "name-unseen",
            Refused::Reserved => "name-reserved",
        }
    }
}

const UNSEEN: [(u32, u32); 17] = [
    (0x00ad, 0x00ad),
    (0x034f, 0x034f),
    (0x061c, 0x061c),
    (0x115f, 0x1160),
    (0x17b4, 0x17b5),
    (0x180e, 0x180e),
    (0x200b, 0x200f),
    (0x2028, 0x202e),
    (0x2060, 0x206f),
    (0x3164, 0x3164),
    (0xfeff, 0xfeff),
    (0xffa0, 0xffa0),
    (0xfff9, 0xfffb),
    (0x13430, 0x1343f),
    (0x1bca0, 0x1bca3),
    (0x1d173, 0x1d17a),
    (0xe0000, 0xe0fff),
];

fn unseen(c: char) -> bool {
    c.is_control() || UNSEEN.iter().any(|(a, b)| (*a..=*b).contains(&(c as u32)))
}

fn settled(kind: Kind, name: &str) -> String {
    let composed: String = name.nfc().collect();
    match kind {
        Kind::Attachment => composed,
        Kind::Department => composed.split_whitespace().collect::<Vec<_>>().join(" "),
    }
}

fn written(name: &str) -> String {
    const DIGITS: &[u8; 16] = b"0123456789ABCDEF";
    let mut out = String::with_capacity(name.len());
    for b in name.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.' | b'_' | b'~') {
            out.push(char::from(b));
        } else {
            out.push('%');
            out.push(char::from(DIGITS[usize::from(b >> 4)]));
            out.push(char::from(DIGITS[usize::from(b & 15)]));
        }
    }
    out
}

pub fn encode(kind: Kind, name: &str) -> Result<String, Refused> {
    let name = settled(kind, name);
    if name.is_empty() {
        return Err(Refused::Empty);
    }
    if name.chars().any(unseen) {
        return Err(Refused::Unseen);
    }
    if kind == Kind::Department && reserved(&name) {
        return Err(Refused::Reserved);
    }
    Ok(written(&name))
}

pub fn reserved(tag: &str) -> bool {
    lit::VENUE_TAGS.contains(&tag)
}

fn read(raw: &str) -> Option<String> {
    let digit = |b: u8| match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    };
    let mut out = Vec::with_capacity(raw.len());
    let mut rest = raw.bytes();
    while let Some(b) = rest.next() {
        out.push(match b {
            b'%' => (digit(rest.next()?)? << 4) | digit(rest.next()?)?,
            b => b,
        });
    }
    String::from_utf8(out).ok()
}

pub fn shown(kind: Kind, raw: &str) -> String {
    match read(raw) {
        Some(name) if encode(kind, &name).as_deref() == Ok(raw) => name,
        _ => raw.to_string(),
    }
}

pub fn company_link(chain_id: u64, company: &[u8; 20], founded_at: Option<u64>) -> String {
    let link = crate::seam::with_prefix(lit::COMPANY_LINK, &format!("{chain_id}/{}", chelek::hexfmt::encode(company)));
    match founded_at {
        Some(block) => format!("{link}?b={block}"),
        None => link,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_name_is_written_in_the_bytes_the_law_takes() {
        for (kind, name, raw) in [
            (Kind::Department, "采购", "%E9%87%87%E8%B4%AD"),
            (Kind::Department, "市场 营销", "%E5%B8%82%E5%9C%BA%20%E8%90%A5%E9%94%80"),
            (Kind::Attachment, "验收单.pdf", "%E9%AA%8C%E6%94%B6%E5%8D%95.pdf"),
            (Kind::Department, "R&D 组", "R%26D%20%E7%BB%84"),
            (Kind::Attachment, "e\u{301}t", "%C3%A9t"),
            (Kind::Attachment, "a b (1).pdf", "a%20b%20%281%29.pdf"),
            (Kind::Department, "100%", "100%25"),
        ] {
            let got = encode(kind, name).expect("taken");
            assert_eq!(got, raw, "{name}");
            assert!(got.bytes().all(|b| (0x21..=0x7e).contains(&b)), "victim: one whose proposal file the law refuses for its tag: {got}");
            assert_eq!(shown(kind, &got), name.nfc().collect::<String>(), "read back as it was typed");
        }
    }

    #[test]
    fn a_department_typed_with_other_spaces_is_the_same_department() {
        let one = encode(Kind::Department, "市场 营销");
        for same in ["  市场 营销 ", "市场   营销", "市场\u{3000}营销", "市场\t营销"] {
            assert_eq!(encode(Kind::Department, same), one, "victim: a company whose one department becomes two: {same:?}");
        }
        assert_ne!(encode(Kind::Attachment, "a  b"), encode(Kind::Attachment, "a b"), "a file's name keeps its own spaces");
    }

    #[test]
    fn a_name_nobody_can_tell_from_another_is_refused() {
        for empty in ["", " ", "\u{3000}\t"] {
            assert_eq!(encode(Kind::Department, empty), Err(Refused::Empty), "{empty:?}");
        }
        assert_eq!(encode(Kind::Attachment, ""), Err(Refused::Empty));
        for c in ['\u{0}', '\u{7f}', '\u{85}', '\u{ad}', '\u{200b}', '\u{200d}', '\u{200f}', '\u{2028}', '\u{202e}', '\u{2060}', '\u{2066}', '\u{feff}', '\u{e0061}'] {
            assert_eq!(encode(Kind::Attachment, &format!("a{c}b")), Err(Refused::Unseen), "victim: a holder who reads one name and votes on another: {:x}", c as u32);
        }
        for tag in lit::VENUE_TAGS {
            assert_eq!(encode(Kind::Department, tag), Err(Refused::Reserved), "victim: a department whose proposals are read as a venue's: {tag}");
            assert!(encode(Kind::Attachment, tag).is_ok(), "a file may be called so");
        }
    }

    #[test]
    fn a_tag_that_is_not_this_writing_is_shown_as_it_stands() {
        for raw in ["%e9%87%87", "%E9%87", "a%", "a%2", "a b", "%41", "%E2%80%8B", "e%CC%81t", "%20a", ""] {
            assert_eq!(shown(Kind::Department, raw), raw, "victim: a holder shown a name another tag also shows as");
        }
        assert_eq!(shown(Kind::Department, "%E9%87%87%E8%B4%AD"), "采购");
    }

    #[test]
    fn a_company_link_writes_its_block_only_when_known() {
        let at = [0x11; 20];
        assert_eq!(company_link(10, &at, Some(160_000_000)), "chelek://company/10/0x1111111111111111111111111111111111111111?b=160000000");
        assert_eq!(company_link(1, &at, None), "chelek://company/1/0x1111111111111111111111111111111111111111");
    }
}
