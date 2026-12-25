use crate::envelope::SEATS;
use chelek::json::{self, Value};

pub const SHAPE: &str = "chelek-desk/identities/2";
pub const SHAPE_V1: &str = "chelek-desk/identities/1";

pub const SLOT_OWN: &str = "own";

pub const UNSEATED: &str = "";
pub const NO_LABEL: &str = "";
pub const NO_CREATED: &str = "";
pub const NO_BACKUP_AT: &str = "";

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Kind {
    Words,
    Existing,
}

impl Kind {
    pub fn as_str(self) -> &'static str {
        match self {
            Kind::Words => "words",
            Kind::Existing => "existing",
        }
    }

    fn parse(s: &str) -> Option<Kind> {
        [Kind::Words, Kind::Existing].into_iter().find(|k| k.as_str() == s)
    }
}

pub fn seat_word(s: &str) -> Option<&'static str> {
    SEATS.into_iter().find(|w| *w == s)
}

pub fn address(s: &str) -> Option<[u8; 20]> {
    let low = s.trim().to_ascii_lowercase();
    if !chelek::hexfmt::is_hex20(&low) {
        return None;
    }
    chelek::hexfmt::decode(&low)?.try_into().ok()
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Office {
    pub derived: Option<u32>,
    pub current: [u8; 20],
    pub next: Option<[u8; 20]>,
    pub former: Vec<[u8; 20]>,
    pub away: bool,
    pub unchecked: bool,
}

pub const DERIVED_LAST: u32 = 64;

impl Office {
    pub fn root(root: [u8; 20], derived: Option<u32>) -> Office {
        Office { derived, current: root, next: None, former: Vec::new(), away: false, unchecked: false }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Line {
    pub id: String,
    pub kind: Kind,
    pub person: [u8; 20],
    pub person_office: Option<Office>,
    pub person_home: String,
    pub backed_words: bool,
    pub backed_file: bool,
    pub backup_at: String,
    pub label: String,
    pub created: String,
    pub network: Option<Value>,
    pub reroot_of: Option<[u8; 20]>,
    pub last_seat: Option<&'static str>,
}

impl Line {
    pub fn kind(&self) -> Kind {
        self.kind
    }

    pub fn address(&self, seat: &str) -> Option<[u8; 20]> {
        (seat == SEATS[0]).then_some(self.person)
    }

    pub fn office(&self, seat: &str) -> Option<Office> {
        let root = self.address(seat)?;
        Some(self.person_office.clone().unwrap_or(Office::root(root, (self.kind == Kind::Words).then_some(0))))
    }
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Book {
    pub current: Option<(String, &'static str)>,
    pub lines: Vec<Line>,
    pub left: Vec<(String, &'static str, String)>,
    pub upgraded: bool,
}

impl Book {
    pub fn to_bytes(&self) -> Vec<u8> {
        let s = |x: &str| Value::Str(x.to_string());
        let obj = |m: Vec<(&str, Value)>| Value::Obj(m.into_iter().map(|(k, v)| (k.to_string(), v)).collect());
        let seat = |r: &Line, w: &str| match (r.address(w), r.office(w)) {
            (Some(root), Some(o)) => {
                let mut m = vec![("current", s(&chelek::hexfmt::encode(&o.current)))];
                if o.away {
                    m.push(("away", Value::Bool(true)));
                }
                if let Some(g) = o.derived {
                    m.push(("derived", Value::Int(u64::from(g))));
                }
                if o.unchecked {
                    m.push(("unchecked", Value::Bool(true)));
                }
                if !o.former.is_empty() {
                    m.push(("former", Value::Arr(o.former.iter().map(|a| s(&chelek::hexfmt::encode(a))).collect())));
                }
                if let Some(n) = o.next {
                    m.push(("next", s(&chelek::hexfmt::encode(&n))));
                }
                m.push(("root", s(&chelek::hexfmt::encode(&root))));
                obj(m)
            }
            _ => s(UNSEATED),
        };
        let rows: Vec<Value> = self
            .lines
            .iter()
            .map(|r| {
                let mut m = vec![
                    ("backup", obj(vec![("at", s(&r.backup_at)), ("file", Value::Bool(r.backed_file)), ("words", Value::Bool(r.backed_words))])),
                    ("created", s(&r.created)),
                    ("homes", obj(vec![("person", s(&r.person_home))])),
                    ("id", s(&r.id)),
                    ("kind", s(r.kind().as_str())),
                    ("label", s(&r.label)),
                    ("person", seat(r, SEATS[0])),
                    ("slot", s(SLOT_OWN)),
                ];
                if let Some(n) = &r.network {
                    m.push(("network", n.clone()));
                }
                if let Some(seat) = r.last_seat {
                    m.push(("lastSeat", s(seat)));
                }
                if let Some(o) = &r.reroot_of {
                    m.push(("rerootOf", s(&chelek::hexfmt::encode(o))));
                }
                obj(m)
            })
            .collect();
        let mut top = Vec::new();
        if let Some((id, seat)) = &self.current {
            top.push(("current", obj(vec![("identity", s(id)), ("seat", s(seat))])));
        }
        top.push(("identities", Value::Arr(rows)));
        if !self.left.is_empty() {
            let left: Vec<Value> = self.left.iter().map(|(id, seat, home)| obj(vec![("home", s(home)), ("identity", s(id)), ("seat", s(seat))])).collect();
            top.push(("left", Value::Arr(left)));
        }
        top.push(("shape", s(SHAPE)));
        json::canon_bytes(&obj(top))
    }

    pub fn parse(bytes: &[u8]) -> Result<Book, String> {
        let v = json::parse(bytes).map_err(|t| format!("{t:?}"))?;
        let field = |v: &Value, k: &str| -> Option<Value> {
            match v {
                Value::Obj(m) => m.iter().find(|(n, _)| n == k).map(|(_, x)| x.clone()),
                _ => None,
            }
        };
        let text = |v: &Value, k: &str| -> Result<String, String> {
            match field(v, k) {
                Some(Value::Str(x)) => Ok(x),
                _ => Err(k.to_string()),
            }
        };
        let flag = |v: &Value, k: &str| -> Result<bool, String> {
            match field(v, k) {
                Some(Value::Bool(b)) => Ok(b),
                _ => Err(k.to_string()),
            }
        };
        let upgraded = match text(&v, "shape")?.as_str() {
            SHAPE => false,
            SHAPE_V1 => true,
            _ => return Err("shape".into()),
        };
        let Some(Value::Arr(items)) = field(&v, "identities") else {
            return Err("identities".into());
        };
        let mut lines: Vec<Line> = Vec::new();
        for it in &items {
            let kind = Kind::parse(&text(it, "kind")?).ok_or("kind")?;
            let words = kind == Kind::Words;
            let seat_of = |k: &str| -> Result<Option<([u8; 20], Office)>, String> {
                match field(it, k) {
                    Some(Value::Str(raw)) if raw == UNSEATED => Ok(None),
                    Some(Value::Str(raw)) if upgraded => address(&raw).map(|a| Some((a, Office::root(a, words.then_some(0))))).ok_or_else(|| k.to_string()),
                    Some(o @ Value::Obj(_)) if !upgraded => {
                        let at = |m: &str| text(&o, m).ok().and_then(|x| address(&x)).ok_or_else(|| format!("{k}.{m}"));
                        let root = at("root")?;
                        let current = at("current")?;
                        let derived = match field(&o, "derived") {
                            None => None,
                            Some(Value::Int(n)) if words && n <= u64::from(DERIVED_LAST) => u32::try_from(n).ok(),
                            Some(_) => return Err(format!("{k}.derived")),
                        };
                        let says = |m: &str| match field(&o, m) {
                            None => Ok(false),
                            Some(Value::Bool(true)) => Ok(true),
                            Some(_) => Err(format!("{k}.{m}")),
                        };
                        let (away, unchecked) = (says("away")?, says("unchecked")?);
                        if away && derived.is_some() {
                            return Err(format!("{k}.away"));
                        }
                        let next = match field(&o, "next") {
                            None => None,
                            Some(_) => Some(at("next")?).filter(|n| *n != root && *n != current).map(Some).ok_or_else(|| format!("{k}.next"))?,
                        };
                        let former = match field(&o, "former") {
                            None => Vec::new(),
                            Some(Value::Arr(xs)) => xs
                                .iter()
                                .map(|x| match x {
                                    Value::Str(t) => address(t).filter(|a| *a != root && *a != current),
                                    _ => None,
                                })
                                .collect::<Option<Vec<_>>>()
                                .ok_or_else(|| format!("{k}.former"))?,
                            Some(_) => return Err(format!("{k}.former")),
                        };
                        Ok(Some((root, Office { derived, current, next, former, away, unchecked })))
                    }
                    _ => Err(k.to_string()),
                }
            };
            let backup = field(it, "backup").ok_or("backup")?;
            let homes = field(it, "homes").ok_or("homes")?;
            if text(it, "slot")? != SLOT_OWN {
                return Err("slot".into());
            }
            let (person, person_office) = seat_of("person")?.map(|(r, o)| (r, Some(o))).ok_or("person")?;
            let line = Line {
                id: text(it, "id")?,
                kind,
                person,
                person_office,
                person_home: text(&homes, "person")?,
                backed_words: flag(&backup, "words")?,
                backed_file: flag(&backup, "file")?,
                backup_at: text(&backup, "at")?,
                label: text(it, "label")?,
                created: text(it, "created")?,
                network: field(it, "network"),
                reroot_of: match field(it, "rerootOf") {
                    None => None,
                    Some(Value::Str(x)) => Some(address(&x).ok_or("rerootOf")?),
                    Some(_) => return Err("rerootOf".into()),
                },
                last_seat: match field(it, "lastSeat") {
                    Some(Value::Str(x)) => seat_word(&x),
                    _ => None,
                },
            };
            let knows = |a: [u8; 20]| line.office(SEATS[0]).is_some_and(|o| o.current == a || o.former.contains(&a));
            if line.id != chelek::hexfmt::encode(&person) && !address(&line.id).is_some_and(knows) {
                return Err("id".into());
            }
            if lines.iter().any(|r| r.id == line.id) {
                return Err(format!("id {}", line.id));
            }
            lines.push(line);
        }
        let current = match field(&v, "current") {
            None => None,
            Some(c) => {
                let id = text(&c, "identity")?;
                let seat = seat_word(&text(&c, "seat")?).ok_or("seat")?;
                if !lines.iter().any(|r| r.id == id) {
                    return Err("current".into());
                }
                Some((id, seat))
            }
        };
        let mut left = Vec::new();
        match field(&v, "left") {
            None => {}
            Some(Value::Arr(a)) => {
                for it in &a {
                    let seat = seat_word(&text(it, "seat")?).ok_or("left seat")?;
                    left.push((text(it, "identity")?, seat, text(it, "home")?));
                }
            }
            Some(_) => return Err("left".into()),
        }
        Ok(Book { current, lines, left, upgraded })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn line(kind: Kind, person: [u8; 20]) -> Line {
        Line {
            id: chelek::hexfmt::encode(&person),
            kind,
            person,
            person_office: None,
            person_home: "/x/a".into(),
            backed_words: false,
            backed_file: true,
            backup_at: NO_BACKUP_AT.into(),
            label: NO_LABEL.into(),
            created: NO_CREATED.into(),
            network: None,
            reroot_of: None,
            last_seat: None,
        }
    }

    #[test]
    fn a_row_made_for_a_reroot_names_its_old_root() {
        let plain = Book { current: None, lines: vec![line(Kind::Existing, [0x11; 20])], left: Vec::new(), upgraded: false };
        let before = plain.to_bytes();
        assert!(!String::from_utf8(before.clone()).expect("text").contains("rerootOf"));
        assert_eq!(Book::parse(&before).expect("reads").to_bytes(), before);
        let mut made = line(Kind::Existing, [0x22; 20]);
        made.reroot_of = Some([0x11; 20]);
        let book = Book { current: None, lines: vec![made], left: Vec::new(), upgraded: false };
        let bytes = book.to_bytes();
        assert_eq!(Book::parse(&bytes).expect("reads").lines[0].reroot_of, Some([0x11; 20]));
        let bad = String::from_utf8(bytes).expect("text").replace("\"rerootOf\":\"0x1111111111111111111111111111111111111111\"", "\"rerootOf\":7");
        assert_eq!(Book::parse(bad.as_bytes()).err(), Some("rerootOf".to_string()));
    }

    #[test]
    fn a_seat_names_its_root_its_key_in_office_and_the_generation_of_the_words_it_comes_from() {
        let (a, g, k) = ([0x11; 20], [0x22; 20], [0x33; 20]);
        let mut words = line(Kind::Words, a);
        let office = Office { derived: Some(2), current: k, next: None, former: Vec::new(), away: false, unchecked: false };
        words.person_office = Some(office.clone());
        let book = Book { current: Some((words.id.clone(), SEATS[0])), lines: vec![words.clone(), line(Kind::Words, g), line(Kind::Existing, [0x44; 20])], left: Vec::new(), upgraded: false };
        let bytes = book.to_bytes();
        let text = String::from_utf8(bytes.clone()).expect("text");
        assert!(text.contains(SHAPE) && text.contains("\"derived\":2") && text.contains("\"root\":\"0x1111"), "{text}");
        let back = Book::parse(&bytes).expect("reads");
        assert!(!back.upgraded);
        assert_eq!(back.lines[0].office(SEATS[0]), Some(office));
        assert_eq!(back.lines[0].address(SEATS[0]), Some(a), "the root, not the key in office");
        assert_eq!(back.lines[1].office(SEATS[0]), Some(Office::root(g, Some(0))));
        assert_eq!(back.lines[2].office(SEATS[0]), Some(Office::root([0x44; 20], None)), "a key brought in alone comes from no words here");
        assert_eq!(back.lines[1].office("other"), None, "a seat this register has not has no office");
        assert_eq!(back.lines.iter().map(Line::kind).collect::<Vec<_>>(), [Kind::Words, Kind::Words, Kind::Existing], "victim: one whose recovery phrase is told apart from an imported key by nothing");
        assert_eq!(back.to_bytes(), bytes, "read and written alike");
        let v1 = text
            .replace(SHAPE, SHAPE_V1)
            .replace(&format!("{{\"current\":\"0x{}\",\"derived\":2,\"root\":\"0x{}\"}}", "33".repeat(20), "11".repeat(20)), &format!("\"0x{}\"", "11".repeat(20)))
            .replace(&format!("{{\"current\":\"0x{0}\",\"derived\":0,\"root\":\"0x{0}\"}}", "22".repeat(20)), &format!("\"0x{}\"", "22".repeat(20)))
            .replace(&format!("{{\"current\":\"0x{0}\",\"root\":\"0x{0}\"}}", "44".repeat(20)), &format!("\"0x{}\"", "44".repeat(20)));
        let old = Book::parse(v1.as_bytes()).expect("the earlier register reads");
        assert!(old.upgraded);
        assert_eq!(old.lines[0].office(SEATS[0]), Some(Office::root(a, Some(0))));
        let once = old.to_bytes();
        let again = Book::parse(&once).expect("reads");
        assert!(!again.upgraded);
        assert_eq!(again.to_bytes(), once, "the second reading writes the same bytes");
        for (was, now, why) in [("\"derived\":2", "\"derived\":65", "person.derived"), ("\"derived\":2", "\"derived\":\"2\"", "person.derived"), ("\"derived\":2", "\"away\":false", "person.away"), ("\"derived\":2", "\"away\":true,\"derived\":2", "person.away"), ("\"derived\":2", "\"derived\":2,\"unchecked\":1", "person.unchecked")] {
            assert_eq!(Book::parse(text.replace(was, now).as_bytes()).unwrap_err(), why, "{now}");
        }
        let alone = text.replace(&format!("{{\"current\":\"0x{0}\",\"root\"", "44".repeat(20)), &format!("{{\"current\":\"0x{0}\",\"derived\":1,\"root\"", "44".repeat(20)));
        assert_eq!(Book::parse(alone.as_bytes()).unwrap_err(), "person.derived", "a key brought in alone has no generation");
        let bare_here = v1.replace(SHAPE_V1, SHAPE);
        assert_eq!(Book::parse(bare_here.as_bytes()).unwrap_err(), "person");
        assert_eq!(Book::parse(text.replace(SHAPE, "chelek-desk/identities/3").as_bytes()).unwrap_err(), "shape");
    }

    #[test]
    fn new_words_whose_first_key_took_over_an_older_root_are_written_as_they_are() {
        let (root, now, between) = ([0x11; 20], [0x33; 20], [0x22; 20]);
        let mut one = line(Kind::Words, root);
        one.person_office = Some(Office { derived: Some(0), former: vec![between], ..Office::root(now, None) });
        let mut gone = line(Kind::Words, [0x55; 20]);
        gone.person_office = Some(Office { away: true, unchecked: true, ..Office::root([0x66; 20], None) });
        let bytes = Book { current: None, lines: vec![one, gone], left: Vec::new(), upgraded: false }.to_bytes();
        let back = Book::parse(&bytes).expect("victim: one who changed to new words and whose register cannot be written, the key in office being those words' first");
        let o = back.lines[0].office(SEATS[0]).expect("an office");
        assert_eq!((back.lines[0].address(SEATS[0]), o.derived, o.current, o.former), (Some(root), Some(0), now, vec![between]));
        let o = back.lines[1].office(SEATS[0]).expect("an office");
        assert_eq!((o.derived, o.away, o.unchecked), (None, true, true), "the key in office is not on this machine");
        assert_eq!(back.to_bytes(), bytes);
    }

    #[test]
    fn a_seat_names_its_next_and_former_keys() {
        let (a, k1, k2) = ([0x11; 20], [0x33; 20], [0x55; 20]);
        let mut words = line(Kind::Words, a);
        let office = Office { derived: Some(2), current: k2, next: Some([0x66; 20]), former: vec![k1], away: false, unchecked: false };
        words.person_office = Some(office.clone());
        let book = Book { current: None, lines: vec![words], left: Vec::new(), upgraded: false };
        let bytes = book.to_bytes();
        let back = Book::parse(&bytes).expect("reads");
        assert_eq!(back.lines[0].office(SEATS[0]), Some(office));
        assert_eq!(back.to_bytes(), bytes);
        let text = String::from_utf8(bytes).expect("text");
        let hex = |b: [u8; 20]| chelek::hexfmt::encode(&b);
        assert_eq!(Book::parse(text.replace(&format!("\"next\":\"{}\"", hex([0x66; 20])), &format!("\"next\":\"{}\"", hex(a))).as_bytes()).unwrap_err(), "person.next", "next is the root");
        assert_eq!(Book::parse(text.replace(&format!("\"former\":[\"{}\"]", hex(k1)), &format!("\"former\":[\"{}\"]", hex(k2))).as_bytes()).unwrap_err(), "person.former", "former is the key in office");
        assert_eq!(Book::parse(text.replace(&format!("\"former\":[\"{}\"]", hex(k1)), "\"former\":7").as_bytes()).unwrap_err(), "person.former");
    }
}
