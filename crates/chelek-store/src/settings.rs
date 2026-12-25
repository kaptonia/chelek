use chelek_literals::json::{In, Out};

use crate::doc;
use crate::fault::{Fault, R};
use crate::seam;

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Global {
    pub ready: bool,
    pub last_writer: String,
    pub export_dir: String,
    pub tokens: Option<Vec<TokenRow>>,
    pub refresh_every: Option<u64>,
    pub notify_all: bool,
    pub others_off: bool,
    pub stations: Option<Stations>,
    pub backed: Option<Backed>,
    pub extra: Vec<(String, In)>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Stations {
    pub inbox: Vec<String>,
    pub files: Vec<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Backed {
    pub at: u64,
    pub keys: Vec<(String, String)>,
}

impl Backed {
    pub fn holds(&self, id: &str, key: &str) -> bool {
        self.keys.iter().any(|(i, k)| i.eq_ignore_ascii_case(id) && k.eq_ignore_ascii_case(key))
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TokenRow {
    pub chain: u64,
    pub address: String,
    pub label: String,
    pub decimals: Option<u8>,
    pub source: String,
}

impl TokenRow {
    fn face(&self) -> Out {
        Out::O(vec![
            ("address", Out::S(self.address.clone())),
            ("chainId", Out::N(self.chain)),
            ("decimals", self.decimals.map_or(Out::Null, |d| Out::N(u64::from(d)))),
            ("decimalsSource", Out::S(self.source.clone())),
            ("label", Out::S(self.label.clone())),
        ])
    }

    fn of(v: &In) -> R<TokenRow> {
        let decimals = match v.get("decimals") {
            None | Some(In::Null) => None,
            Some(In::Int(d)) if *d >= 0 => Some(u8::try_from(*d).unwrap_or(u8::MAX)),
            Some(other) => return Err(Fault::Form(format!("tokens 一行的 decimals 要是非负整数或 null,档上是 {other:?}"))),
        };
        Ok(TokenRow {
            chain: doc::need_u64(v, "chainId")?,
            address: doc::need_str(v, "address")?,
            label: doc::need_str(v, "label")?,
            decimals,
            source: doc::need_str(v, "decimalsSource")?,
        })
    }
}

const GLOBAL_MEMBERS: [&str; 10] = ["backed", "exportDir", "lastWriter", "notifyAll", "notifyOthers", "ready", "refreshEvery", "stations", "tokens", "v"];

const IDENTITY_MEMBERS: [&str; 10] = ["auto", "company", "filters", "flows", "former", "formerOn", "messages", "rotation", "swept", "v"];

fn unknown_members(v: &In, known: &[&str]) -> Vec<(String, In)> {
    match v {
        In::Obj(m) => m.iter().filter(|(k, _)| !known.contains(&k.as_str())).cloned().collect(),
        _ => Vec::new(),
    }
}

fn with_extra(bytes: Vec<u8>, extra: &[(String, In)]) -> Vec<u8> {
    if extra.is_empty() {
        return bytes;
    }
    let Ok(In::Obj(mut m)) = chelek_literals::json::read(&bytes) else { return bytes };
    for (k, v) in extra {
        if !m.iter().any(|(n, _)| n == k) {
            m.push((k.clone(), v.clone()));
        }
    }
    chelek_literals::json::write_in(&In::Obj(m))
}

impl Global {
    pub fn seal(&self) -> Vec<u8> {
        let mut m = vec![("lastWriter", Out::S(self.last_writer.clone())), ("ready", Out::B(self.ready))];
        if !self.export_dir.is_empty() {
            m.push(("exportDir", Out::S(self.export_dir.clone())));
        }
        if let Some(rows) = &self.tokens {
            m.push(("tokens", Out::A(rows.iter().map(TokenRow::face).collect())));
        }
        if let Some(n) = self.refresh_every {
            m.push(("refreshEvery", Out::N(n)));
        }
        if self.notify_all {
            m.push(("notifyAll", Out::B(true)));
        }
        if self.others_off {
            m.push(("notifyOthers", Out::B(false)));
        }
        if let Some(s) = &self.stations {
            m.push(("stations", Out::O(vec![("files", strs(&s.files)), ("inbox", strs(&s.inbox))])));
        }
        if let Some(b) = &self.backed {
            let keys = b.keys.iter().map(|(id, key)| Out::O(vec![("id", Out::S(id.clone())), ("key", Out::S(key.clone()))])).collect();
            m.push(("backed", Out::O(vec![("at", Out::N(b.at)), ("keys", Out::A(keys))])));
        }
        with_extra(doc::seal(seam::V_SETTINGS, m), &self.extra)
    }

    pub fn open(bytes: &[u8]) -> R<Global> {
        let v = &doc::open(seam::V_SETTINGS, bytes)?;
        Ok(Global {
            ready: need_bool(v, "ready")?,
            last_writer: doc::need_str(v, "lastWriter")?,
            export_dir: given(v, "exportDir", doc::need_str)?.unwrap_or_default(),
            tokens: given(v, "tokens", doc::need_arr)?.map(|rows| rows.iter().map(TokenRow::of).collect::<R<Vec<_>>>()).transpose()?,
            refresh_every: given(v, "refreshEvery", doc::need_u64)?,
            notify_all: given(v, "notifyAll", need_bool)?.unwrap_or(false),
            others_off: given(v, "notifyOthers", need_bool)?.is_some_and(|on| !on),
            stations: given(v, "stations", doc::need_obj)?.map(|s| Ok::<_, Fault>(Stations { inbox: need_strs(s, "inbox")?, files: need_strs(s, "files")? })).transpose()?,
            backed: given(v, "backed", doc::need_obj)?
                .map(|b| Ok::<_, Fault>(Backed { at: doc::need_u64(b, "at")?, keys: doc::need_arr(b, "keys")?.iter().map(|x| Ok((doc::need_str(x, "id")?, doc::need_str(x, "key")?))).collect::<R<Vec<_>>>()? }))
                .transpose()?,
            extra: unknown_members(v, &GLOBAL_MEMBERS),
        })
    }
}

fn given<'a, T>(v: &'a In, key: &str, read: impl Fn(&'a In, &str) -> R<T>) -> R<Option<T>> {
    match v.get(key) {
        None | Some(In::Null) => Ok(None),
        Some(_) => read(v, key).map(Some),
    }
}

fn need_bool(v: &In, key: &str) -> R<bool> {
    match v.get(key) {
        Some(In::Bool(b)) => Ok(*b),
        Some(other) => {
            Err(Fault::Form(format!("{key} 要是真假,档上是 {other:?}")))
        }
        None => Err(Fault::Form(format!("档上缺 {key}"))),
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Identity {
    pub company: String,
    pub messages: Option<bool>,
    pub auto: Vec<(String, bool)>,
    pub filters: Vec<Filter>,
    pub former: Vec<String>,
    pub former_on: Vec<(u64, String)>,
    pub swept: Vec<String>,
    pub rotation: Vec<Passed>,
    pub flows: Vec<Flow>,
    pub extra: Vec<(String, In)>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Filter {
    pub company: String,
    pub own: bool,
    pub departments: Vec<String>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Passed {
    pub from: String,
    pub chain: u64,
    pub done: bool,
    pub step: String,
    pub why: String,
}

impl Passed {
    fn out(&self) -> Out {
        Out::O(vec![("chain", Out::N(self.chain)), ("done", Out::B(self.done)), ("from", Out::S(self.from.clone())), ("step", Out::S(self.step.clone())), ("why", Out::S(self.why.clone()))])
    }

    fn open(x: &In) -> R<Passed> {
        let bad = |why: String| Fault::Form(format!("rotation 的一项{why}"));
        let chain = match x.get("chain") {
            Some(In::Int(n)) if *n > 0 => *n as u64,
            other => return Err(bad(format!("的 chain 要是正整数,档上是 {other:?}"))),
        };
        let done = match x.get("done") {
            Some(In::Bool(b)) => *b,
            other => return Err(bad(format!("的 done 要是真假,档上是 {other:?}"))),
        };
        let text = |k: &str| -> R<String> {
            match x.get(k) {
                Some(In::Str(v)) => Ok(v.clone()),
                None => Ok(String::new()),
                other => Err(bad(format!("的 {k} 要是字符串,档上是 {other:?}"))),
            }
        };
        Ok(Passed { from: text("from")?, chain, done, step: text("step")?, why: text("why")? })
    }
}

pub use chelek_literals::ethbridge::FlowStep;

pub type Flow = chelek_literals::ethbridge::Flow<In>;

const FLOW_MEMBERS: [&str; 13] = ["amount", "began", "coin", "from", "handed", "hands", "id", "keep", "key", "kind", "nextAt", "steps", "to"];

fn int(n: u64) -> In {
    In::Int(i64::try_from(n).unwrap_or(i64::MAX))
}

pub trait FlowClaim {
    fn proof_kept(&self) -> bool;
    fn claim_unsent(&self) -> bool;
    fn claim_due(&self) -> bool;
}

impl FlowClaim for Flow {
    fn proof_kept(&self) -> bool {
        use chelek_literals::constants as k7;
        self.kind == k7::FLOW_CCTP && self.kept(k7::FLOW_KEEP_MESSAGE).is_some_and(|x| !x.is_empty()) && self.kept(k7::FLOW_KEEP_ATTESTATION).is_some_and(|x| !x.is_empty())
    }

    fn claim_unsent(&self) -> bool {
        use chelek_literals::constants as k7;
        self.steps.iter().find(|s| s.step == k7::FLOW_STEP_CLAIM).is_none_or(|s| s.tx.is_empty() || s.state == k7::FLOW_STEP_FAILED)
    }

    fn claim_due(&self) -> bool {
        self.proof_kept() && self.claim_unsent()
    }

}

struct FlowDoc;

impl FlowDoc {
    fn to_in(f: &Flow) -> In {
        let s = |v: &str| In::Str(v.to_string());
        let steps = f.steps.iter().map(|x| In::Obj(vec![("chain".into(), int(x.chain)), ("state".into(), s(&x.state)), ("step".into(), s(&x.step)), ("tx".into(), s(&x.tx))])).collect();
        let mut m: Vec<(String, In)> = vec![
            ("amount".into(), s(&f.amount)),
            ("began".into(), int(f.began)),
            ("coin".into(), s(&f.coin)),
            ("from".into(), int(f.from)),
            ("handed".into(), In::Bool(f.handed)),
            ("hands".into(), In::Bool(f.hands)),
            ("id".into(), s(&f.id)),
            ("keep".into(), In::Obj(f.keep.iter().map(|(k, v)| (k.clone(), s(v))).collect())),
            ("key".into(), s(&f.key)),
            ("kind".into(), s(&f.kind)),
            ("steps".into(), In::Arr(steps)),
            ("to".into(), int(f.to)),
        ];
        if let Some(t) = f.next_at {
            m.push(("nextAt".into(), int(t)));
        }
        for (k, v) in &f.extra {
            if !m.iter().any(|(n, _)| n == k) {
                m.push((k.clone(), v.clone()));
            }
        }
        In::Obj(m)
    }

    fn open(x: &In) -> R<Flow> {
        let bad = |why: String| Fault::Form(format!("flows 的一项{why}"));
        let In::Obj(m) = x else { return Err(bad(format!("要是对象,档上是 {x:?}"))) };
        let get = |k: &str| m.iter().find(|(n, _)| n == k).map(|(_, v)| v);
        let text = |v: Option<&In>, k: &str| -> R<String> {
            match v {
                Some(In::Str(s)) => Ok(s.clone()),
                None => Ok(String::new()),
                other => Err(bad(format!("的 {k} 要是字符串,档上是 {other:?}"))),
            }
        };
        let num = |v: Option<&In>, k: &str| -> R<u64> {
            match v {
                Some(In::Int(n)) if *n >= 0 => Ok(*n as u64),
                None => Ok(0),
                other => Err(bad(format!("的 {k} 要是非负整数,档上是 {other:?}"))),
            }
        };
        let flag = |k: &str| -> R<bool> {
            match get(k) {
                Some(In::Bool(b)) => Ok(*b),
                None => Ok(false),
                other => Err(bad(format!("的 {k} 要是真假,档上是 {other:?}"))),
            }
        };
        let id = text(get("id"), "id")?;
        if id.trim().is_empty() {
            return Err(bad("缺 id".to_string()));
        }
        let steps = match get("steps") {
            None => Vec::new(),
            Some(In::Arr(a)) => a.iter().map(|y| Ok(FlowStep { step: text(y.get("step"), "steps.step")?, chain: num(y.get("chain"), "steps.chain")?, state: text(y.get("state"), "steps.state")?, tx: text(y.get("tx"), "steps.tx")? })).collect::<R<Vec<_>>>()?,
            Some(other) => return Err(bad(format!("的 steps 要是数组,档上是 {other:?}"))),
        };
        let keep = match get("keep") {
            None => Vec::new(),
            Some(In::Obj(kv)) => kv.iter().map(|(k, v)| Ok((k.clone(), text(Some(v), k)?))).collect::<R<Vec<_>>>()?,
            Some(other) => return Err(bad(format!("的 keep 要是对象,档上是 {other:?}"))),
        };
        Ok(Flow {
            id,
            kind: text(get("kind"), "kind")?,
            from: num(get("from"), "from")?,
            to: num(get("to"), "to")?,
            coin: text(get("coin"), "coin")?,
            amount: text(get("amount"), "amount")?,
            key: text(get("key"), "key")?,
            steps,
            keep,
            next_at: match get("nextAt") {
                None => None,
                v => Some(num(v, "nextAt")?),
            },
            hands: flag("hands")?,
            began: num(get("began"), "began")?,
            handed: flag("handed")?,
            extra: unknown_members(x, &FLOW_MEMBERS),
        })
    }
}

impl Identity {
    pub fn live_flows(&self) -> impl Iterator<Item = &Flow> {
        self.flows.iter().filter(|f| !f.handed)
    }

    pub fn auto_on(&self, what: &str) -> Option<bool> {
        self.auto.iter().find(|(w, _)| w == what).map(|(_, on)| *on)
    }

    pub fn keys(&self, me: &str) -> Vec<String> {
        let mut out: Vec<String> = Vec::new();
        for k in std::iter::once(me).chain(self.former.iter().map(String::as_str)).map(str::to_ascii_lowercase) {
            if !k.is_empty() && !out.contains(&k) {
                out.push(k);
            }
        }
        out
    }

    pub fn take_over(&mut self, old_key: &str, old: &Identity) {
        self.former = former_after(old_key, old, &self.former);
        if self.company.is_empty() {
            self.company = old.company.clone();
        }
        self.messages = self.messages.or(old.messages);
        for (what, on) in &old.auto {
            if self.auto_on(what).is_none() {
                self.auto.push((what.clone(), *on));
            }
        }
        for f in &old.filters {
            if !self.filters.iter().any(|m| m.company == f.company) {
                self.filters.push(f.clone());
            }
        }
        for (k, v) in &old.extra {
            if !self.extra.iter().any(|(n, _)| n == k) {
                self.extra.push((k.clone(), v.clone()));
            }
        }
        for x in &old.former_on {
            if !self.former_on.contains(x) {
                self.former_on.push(x.clone());
            }
        }
        for f in old.live_flows() {
            if !self.flows.iter().any(|m| m.id == f.id) {
                self.flows.push(f.clone());
            }
        }
    }

    pub fn hand_flows_on(&mut self) {
        for f in &mut self.flows {
            f.handed = true;
        }
    }
}

fn keys_before(old_key: &str, old: &Identity) -> Vec<String> {
    old.former.iter().map(|k| k.to_ascii_lowercase()).chain(std::iter::once(old_key.to_ascii_lowercase())).collect()
}

fn former_after(old_key: &str, old: &Identity, mine: &[String]) -> Vec<String> {
    let mut former: Vec<String> = Vec::new();
    for k in keys_before(old_key, old).into_iter().chain(mine.iter().map(|k| k.to_ascii_lowercase())) {
        if !k.is_empty() && !former.contains(&k) {
            former.push(k);
        }
    }
    former
}


fn strs(v: &[String]) -> Out {
    Out::A(v.iter().map(|s| Out::S(s.clone())).collect())
}

fn need_strs(v: &In, key: &str) -> R<Vec<String>> {
    let mut out = Vec::new();
    for x in doc::need_arr(v, key)? {
        match x {
            In::Str(s) => out.push(s.clone()),
            other => {
                return Err(Fault::Form(format!(
                    "{key} 的每一项要是字符串,档上有 {other:?}"
                )));
            }
        }
    }
    Ok(out)
}

impl Identity {
    pub fn seal(&self) -> Vec<u8> {
        let mut m: Vec<(&'static str, Out)> = Vec::new();
        if !self.company.is_empty() {
            m.push(("company", Out::S(self.company.clone())));
        }
        if let Some(on) = self.messages {
            m.push(("messages", Out::B(on)));
        }
        if !self.auto.is_empty() {
            m.push(("auto", Out::A(self.auto.iter().map(|(what, on)| Out::O(vec![("on", Out::B(*on)), ("what", Out::S(what.clone()))])).collect())));
        }
        if !self.filters.is_empty() {
            m.push(("filters", Out::A(self.filters.iter().map(|f| Out::O(vec![("company", Out::S(f.company.clone())), ("departments", strs(&f.departments)), ("own", Out::B(f.own))])).collect())));
        }
        for (key, list) in [("former", &self.former), ("swept", &self.swept)] {
            if !list.is_empty() {
                m.push((key, strs(list)));
            }
        }
        if !self.rotation.is_empty() {
            m.push(("rotation", Out::A(self.rotation.iter().map(Passed::out).collect())));
        }
        if !self.former_on.is_empty() {
            m.push(("formerOn", Out::A(self.former_on.iter().map(|(c, k)| Out::O(vec![("chain", Out::N(*c)), ("key", Out::S(k.clone()))])).collect())));
        }
        let mut extra = self.extra.clone();
        if !self.flows.is_empty() {
            extra.push(("flows".to_string(), In::Arr(self.flows.iter().map(FlowDoc::to_in).collect())));
        }
        with_extra(doc::seal(seam::V_IDENTITY_SETTINGS, m), &extra)
    }

    pub fn open(bytes: &[u8]) -> R<Identity> {
        let v = doc::open(seam::V_IDENTITY_SETTINGS, bytes)?;
        fn rows<T>(v: &In, key: &str, one: impl Fn(&In) -> R<T>) -> R<Vec<T>> {
            given(v, key, doc::need_arr)?.unwrap_or_default().iter().map(one).collect()
        }
        Ok(Identity {
            company: given(&v, "company", doc::need_str)?.unwrap_or_default(),
            messages: given(&v, "messages", need_bool)?,
            auto: rows(&v, "auto", |x| Ok((doc::need_str(x, "what")?, need_bool(x, "on")?)))?,
            filters: rows(&v, "filters", |x| Ok(Filter { company: doc::need_str(x, "company")?, own: need_bool(x, "own")?, departments: need_strs(x, "departments")? }))?,
            former: given(&v, "former", need_strs)?.unwrap_or_default(),
            former_on: rows(&v, "formerOn", |x| Ok((doc::need_u64(x, "chain")?, doc::need_str(x, "key")?)))?,
            swept: given(&v, "swept", need_strs)?.unwrap_or_default(),
            rotation: rows(&v, "rotation", Passed::open)?,
            flows: rows(&v, "flows", FlowDoc::open)?,
            extra: unknown_members(&v, &IDENTITY_MEMBERS),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn k(b: &str) -> String {
        format!("0x{}", b.repeat(20))
    }

    #[test]
    fn a_home_that_touched_nothing_writes_only_what_it_must() {
        assert_eq!(String::from_utf8(Global::default().seal()).unwrap(), r#"{"lastWriter":"","ready":false,"v":"chelek.store.settings/3"}"#);
        assert_eq!(String::from_utf8(Identity::default().seal()).unwrap(), r#"{"v":"chelek.store.identity-settings/2"}"#);
    }

    #[test]
    fn every_cell_of_the_machine_s_settings_reads_back() {
        let g = Global {
            ready: true,
            last_writer: "w".into(),
            export_dir: "/x".into(),
            tokens: Some(vec![TokenRow { chain: 10, address: k("aa"), label: "甲".into(), decimals: Some(6), source: "chain".into() }]),
            refresh_every: Some(60),
            notify_all: true,
            others_off: true,
            stations: Some(Stations { inbox: vec!["wss://a".into()], files: Vec::new() }),
            backed: Some(Backed { at: 7, keys: vec![(k("11"), k("22"))] }),
            extra: Vec::new(),
        };
        assert_eq!(Global::open(&g.seal()).unwrap(), g);
        let b = g.backed.unwrap();
        assert!(b.holds(&k("11"), &k("22")) && !b.holds(&k("11"), &k("33")), "victim: one whose key was changed after the last backup, told it is in it");
    }

    #[test]
    fn every_cell_of_an_identity_s_settings_reads_back() {
        let t = Identity {
            company: "10-ab".into(),
            messages: Some(false),
            auto: vec![("execute".into(), true)],
            filters: vec![Filter { company: "10-ab".into(), own: true, departments: vec!["采购".into()] }],
            former: vec![k("aa")],
            former_on: vec![(8453, k("aa"))],
            swept: vec![k("aa")],
            rotation: vec![Passed { from: k("aa"), chain: 1, done: true, ..Passed::default() }, Passed { from: k("aa"), chain: 10, done: false, step: "accede".into(), why: "x".into() }],
            flows: vec![Flow { id: "f-1".into(), ..Flow::default() }],
            extra: Vec::new(),
        };
        assert_eq!(Identity::open(&t.seal()).unwrap(), t);
        assert_eq!((t.auto_on("execute"), t.auto_on("book")), (Some(true), None), "a switch never touched has no answer of its own");
    }

    #[test]
    fn members_another_writer_put_in_go_back_as_they_came() {
        let newer = r#"{"future":{"a":[1,-2,null],"名":"甲"},"lastWriter":"w","ready":false,"v":"chelek.store.settings/3"}"#;
        let mut g = Global::open(newer.as_bytes()).unwrap();
        g.last_writer = "v".into();
        assert_eq!(String::from_utf8(g.seal()).unwrap(), newer.replace(r#""lastWriter":"w""#, r#""lastWriter":"v""#), "victim: one who opens the app once in an older version and loses what the newer one kept");
        let id = r#"{"later":"kept","v":"chelek.store.identity-settings/2"}"#;
        assert_eq!(String::from_utf8(Identity::open(id.as_bytes()).unwrap().seal()).unwrap(), id);
        let flow = r#"{"flows":[{"amount":"5","began":7,"coin":"native","from":1,"handed":false,"hands":false,"id":"f-1","keep":{"l2Tx":"0xab","note":"其他"},"key":"0x00000000000000000000000000000000000000a1","kind":"eth-deposit","later":{"deep":[1,null]},"nextAt":9,"steps":[{"chain":1,"state":"sent","step":"deposit","tx":"0xcd"}],"to":10}],"v":"chelek.store.identity-settings/2"}"#;
        assert_eq!(String::from_utf8(Identity::open(flow.as_bytes()).unwrap().seal()).unwrap(), flow, "victim: one whose move between chains is under way and loses the member a newer version wrote in it");
        assert!(Identity::open(br#"{"flows":[{"kind":"x"}],"v":"chelek.store.identity-settings/2"}"#).is_err(), "a move without its number is refused");
    }

    #[test]
    fn a_file_of_another_version_or_with_a_cell_of_another_shape_is_refused() {
        for bad in [r#"{"lastWriter":"","ready":false,"v":"chelek.store.settings/4"}"#, r#"{"lastWriter":"","ready":false}"#] {
            assert!(matches!(Global::open(bad.as_bytes()), Err(Fault::Version { .. })), "{bad}");
        }
        for bad in [r#"{"lastWriter":"","ready":1,"v":"chelek.store.settings/3"}"#, r#"{"backed":7,"lastWriter":"","ready":false,"v":"chelek.store.settings/3"}"#, r#"{"lastWriter":"","ready":false,"refreshEvery":-1,"v":"chelek.store.settings/3"}"#] {
            assert!(matches!(Global::open(bad.as_bytes()), Err(Fault::Form(_))), "{bad}");
        }
    }

    #[test]
    fn a_key_changed_twice_keeps_every_key_and_what_was_under_way() {
        let (a, b, c) = (k("aa"), k("bb"), k("cc"));
        let f = |id: &str| Flow { id: id.into(), kind: "eth-deposit".into(), from: 1, to: 10, ..Flow::default() };
        let old = Identity { company: "1-c0".into(), auto: vec![("execute".into(), false)], flows: vec![f("a"), f("b")], former_on: vec![(10, a.clone())], ..Identity::default() };
        let mut tb = Identity { flows: vec![f("b")], ..Identity::default() };
        tb.take_over(&a, &old);
        assert_eq!((tb.former.clone(), tb.company.as_str(), tb.auto_on("execute")), (vec![a.clone()], "1-c0", Some(false)));
        assert_eq!(tb.flows.iter().map(|x| x.id.as_str()).collect::<Vec<_>>(), ["b", "a"], "victim: one who changes the key while money is between chains and loses the move, or sees it twice");
        let mut tc = Identity::default();
        tc.take_over(&b.to_ascii_uppercase().replace("0X", "0x"), &tb);
        assert_eq!(tc.keys(&c), [c.clone(), a.clone(), b.clone()], "the key in office, then the root and each key in the order it took over");
        assert_eq!(tc.former_on, [(10, a)], "victim: one whose first key still holds seats on a chain added since, told of none");
        tb.hand_flows_on();
        assert_eq!(tb.live_flows().count(), 0, "the old home no longer shows them as under way");
    }
}
