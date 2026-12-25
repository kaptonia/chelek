use chelek_literals::json::{In, Out};
use chelek_seal::envelope::Doc;

use crate::doc;
use crate::fault::{Fault, R};
use crate::seam::{self, Box_};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Company,
    Venture,
    Draft,
    Proposal,
    Original,
    Deal,
    Offer,
    Progress,
    TxReceipt,
    NoticeRead,
    CasePost,
}

impl Kind {
    pub const ALL: [Kind; 11] = [
        Kind::Company,
        Kind::Venture,
        Kind::Draft,
        Kind::Proposal,
        Kind::Original,
        Kind::Deal,
        Kind::Offer,
        Kind::Progress,
        Kind::TxReceipt,
        Kind::NoticeRead,
        Kind::CasePost,
    ];

    pub const fn doc(self) -> Doc {
        match self {
            Kind::Company => Doc::Company,
            Kind::Venture => Doc::Venture,
            Kind::Draft => Doc::Draft,
            Kind::Proposal => Doc::Proposal,
            Kind::Original => Doc::Original,
            Kind::Deal => Doc::Deal,
            Kind::Offer => Doc::Offer,
            Kind::Progress => Doc::Progress,
            Kind::TxReceipt => Doc::TxReceipt,
            Kind::NoticeRead => Doc::NoticeRead,
            Kind::CasePost => Doc::CasePost,
        }
    }

    pub fn word(self) -> &'static str {
        self.doc().tag().rsplit('/').next().unwrap_or_default()
    }

    pub fn on_disk(self) -> &'static str {
        match self {
            Kind::TxReceipt => "tx",
            Kind::NoticeRead => "read",
            Kind::CasePost => "post",
            other => other.word(),
        }
    }

    pub const fn home(self) -> Box_ {
        match self {
            Kind::Company | Kind::Venture | Kind::Progress | Kind::TxReceipt | Kind::NoticeRead => Box_::Companies,
            Kind::Draft | Kind::Proposal => Box_::Proposals,
            Kind::Original => Box_::Originals,
            Kind::Deal | Kind::Offer => Box_::Trades,
            Kind::CasePost => Box_::Cases,
        }
    }

    pub fn from_word(s: &str) -> Option<Kind> {
        Kind::ALL.into_iter().find(|k| k.word() == s)
    }

    pub fn need(s: &str) -> R<Kind> {
        Kind::from_word(s).ok_or_else(|| Fault::Kind(format!("不在十一类闭集里:{s:?}")))
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Record {
    pub id: String,
    pub kind: Kind,
    pub created: u64,
    pub updated: u64,
    pub writer: String,
    pub fields: Vec<(String, String)>,
    pub parts: Vec<(String, u64)>,
    pub other: Vec<String>,
}

impl Record {
    pub fn seal(&self) -> Vec<u8> {
        let mut fields = self.fields.clone();
        fields.sort_by(|a, b| a.0.as_bytes().cmp(b.0.as_bytes()));
        let mut parts = self.parts.clone();
        parts.sort_by(|a, b| a.0.as_bytes().cmp(b.0.as_bytes()));
        doc::seal(
            seam::V_RECORD,
            vec![
                ("createdAt", Out::N(self.created)),
                (
                    "fields",
                    Out::A(
                        fields
                            .into_iter()
                            .map(|(k, v)| Out::O(vec![("k", Out::S(k)), ("v", Out::S(v))]))
                            .collect(),
                    ),
                ),
                ("id", Out::S(self.id.clone())),
                ("kind", Out::S(self.kind.word().to_string())),
                (
                    "parts",
                    Out::A(
                        parts
                            .into_iter()
                            .map(|(n, b)| {
                                let other = self.other.contains(&n).then_some(("other", Out::B(true)));
                                Out::O([("bytes", Out::N(b)), ("name", Out::S(n))].into_iter().chain(other).collect())
                            })
                            .collect(),
                    ),
                ),
                ("updatedAt", Out::N(self.updated)),
                ("writer", Out::S(self.writer.clone())),
            ],
        )
    }

    pub fn open(bytes: &[u8]) -> R<Record> {
        let v = doc::open(seam::V_RECORD, bytes)?;
        let kind = Kind::need(&doc::need_str(&v, "kind")?)?;
        let id = doc::need_str(&v, "id")?;
        seam::need_name("记录号", &id)?;
        let mut fields = Vec::new();
        for f in doc::need_arr(&v, "fields")? {
            fields.push((doc::need_str(f, "k")?, doc::need_str(f, "v")?));
        }
        let (mut parts, mut other) = (Vec::new(), Vec::new());
        for p in doc::need_arr(&v, "parts")? {
            let name = doc::need_str(p, "name")?;
            seam::need_name("零件名", &name)?;
            match p.get("other") {
                None => {}
                Some(In::Bool(true)) => other.push(name.clone()),
                Some(x) => return Err(Fault::Form(format!("other 只写真,档上是 {x:?}"))),
            }
            parts.push((name, doc::need_u64(p, "bytes")?));
        }
        Ok(Record {
            id,
            kind,
            created: doc::need_u64(&v, "createdAt")?,
            updated: doc::need_u64(&v, "updatedAt")?,
            writer: doc::need_str(&v, "writer")?,
            fields,
            parts,
            other,
        })
    }

    pub fn file_of(&self, part: &str) -> Option<R<String>> {
        let named = self.parts.iter().any(|(n, _)| n == part);
        named.then(|| if self.other.iter().any(|n| n == part) { seam::other_file(part, self.kind) } else { seam::part_file(part, self.kind) })
    }

    pub fn files(&self) -> R<Vec<String>> {
        self.parts.iter().filter_map(|(n, _)| self.file_of(n)).chain([Ok(seam::record_file(self.kind))]).collect()
    }

    pub fn row(&self) -> Out {
        Out::O(vec![
            ("createdAt", Out::N(self.created)),
            ("id", Out::S(self.id.clone())),
            ("kind", Out::S(self.kind.word().to_string())),
            ("parts", Out::N(self.parts.len() as u64)),
            ("updatedAt", Out::N(self.updated)),
            ("writer", Out::S(self.writer.clone())),
        ])
    }

    pub fn field(&self, k: &str) -> Option<&str> {
        self.fields.iter().find(|(a, _)| a == k).map(|(_, v)| v.as_str())
    }
}

pub fn newest_first_by<T, W, I>(rows: &mut [T], when: W, tie: I)
where
    W: Fn(&T) -> u64,
    I: Fn(&T) -> &[u8],
{
    rows.sort_by(|a, b| when(b).cmp(&when(a)).then(tie(a).cmp(tie(b))));
}


pub fn newest_first(rows: &mut [Record]) {
    newest_first_by(rows, |r| r.updated, |r| r.id.as_bytes());
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_record_s_kind_is_the_word_its_file_is_sealed_as() {
        assert_eq!(Kind::ALL.map(Kind::word), ["company", "venture", "draft", "proposal", "original", "deal", "offer", "progress", "tx-receipt", "notice-read", "case-post"]);
        for k in Kind::ALL {
            assert_eq!(Kind::need(k.word()), Ok(k));
            assert!(chelek_literals::literals::LOCAL_DATA_KINDS.contains(&k.doc().tag()), "{k:?}");
        }
        for not in ["", "label", "reading", "Company", "product"] {
            assert!(matches!(Kind::need(not), Err(Fault::Kind(_))), "victim: a holder whose file of a kind this build does not know is read as one it knows: {not:?}");
        }
    }

    #[test]
    fn a_record_reads_back_what_was_written_and_one_of_another_kind_is_refused() {
        let r = Record {
            id: "1-0a1b".into(),
            kind: Kind::Company,
            created: 1,
            updated: 2,
            writer: "w".into(),
            fields: vec![("name".into(), "甲公司".into()), ("block".into(), "9".into())],
            parts: vec![("charter-31337.json".into(), 3), ("body".into(), 1)],
            other: vec!["body".into()],
        };
        let b = r.seal();
        let back = Record::open(&b).expect("reads");
        assert_eq!((back.kind, back.field("name"), back.parts.len(), back.seal() == b), (Kind::Company, Some("甲公司"), 2, true));
        assert_eq!(back.files().expect("named"), ["body~.company", "charter-31337.json.company", "record.company"]);
        assert!(back.file_of("later").is_none());
        let other = String::from_utf8(b).expect("text").replace("\"kind\":\"company\"", "\"kind\":\"listing\"");
        assert!(matches!(Record::open(other.as_bytes()), Err(Fault::Kind(_))));
    }
}
