use std::collections::{BTreeMap, BTreeSet};

use chelek::json::Value;
use chelek::seam;
use chelek_literals::standard::GENERATIONS;
use chelek_seal::pen::Pen;

pub const FILE: &str = "not-companies.json";

pub const FORM: &str = "chelek.not-companies/1";

pub type Record = BTreeMap<(u64, String), BTreeSet<String>>;

pub fn generations() -> BTreeSet<String> {
    GENERATIONS.iter().map(|g| chelek::hexfmt::encode(&g.company.at)).collect()
}

pub fn known() -> Record {
    crate::kept::kept(FILE).map(|b| read(&b)).unwrap_or_default()
}

pub fn holds(all: &Record, chain: u64, who: &[u8; 20], by: &BTreeSet<String>) -> bool {
    all.get(&(chain, chelek::hexfmt::encode(who))).is_some_and(|judged| by.is_subset(judged))
}

pub fn keep(pen: &Pen, chain: u64, addrs: &[[u8; 20]], by: &BTreeSet<String>) {
    if addrs.is_empty() {
        return;
    }
    crate::kept::keep(pen, FILE, |now| {
        let was = now.map(|b| read(&b)).unwrap_or_default();
        let mut all = was.clone();
        for a in addrs {
            all.entry((chain, chelek::hexfmt::encode(a))).or_default().extend(by.iter().cloned());
        }
        (all != was).then(|| write(&all))
    });
}

pub fn write(all: &Record) -> Vec<u8> {
    let row = |((chain, a), by): (&(u64, String), &BTreeSet<String>)| {
        Value::Obj(vec![("address".into(), Value::Str(a.clone())), ("chainId".into(), Value::Int(*chain)), ("generations".into(), Value::Arr(by.iter().cloned().map(Value::Str).collect()))])
    };
    seam::write(&Value::Obj(vec![("form".into(), Value::Str(FORM.into())), ("strangers".into(), Value::Arr(all.iter().map(row).collect()))]))
}

pub fn read(bytes: &[u8]) -> Record {
    let Ok(v) = seam::accept(bytes) else { return Record::new() };
    if v.member("form").and_then(Value::as_str) != Some(FORM) {
        return Record::new();
    }
    let row = |r: &Value| {
        let by = r.member("generations")?.as_arr()?.iter().map(|g| g.as_str().map(str::to_string)).collect::<Option<BTreeSet<_>>>()?;
        Some(((r.member("chainId")?.as_int()?, r.member("address")?.as_str()?.to_string()), by))
    };
    v.member("strangers").and_then(Value::as_arr).into_iter().flatten().filter_map(row).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn one_that_was_no_company_is_looked_at_again_when_a_generation_is_added() {
        let set = |l: &[&str]| l.iter().map(|s| s.to_string()).collect::<BTreeSet<_>>();
        let all = Record::from([((1, chelek::hexfmt::encode(&[7; 20])), set(&["0xaa"]))]);
        assert_eq!(read(&write(&all)), all);
        assert!(holds(&all, 1, &[7; 20], &set(&["0xaa"])));
        assert!(!holds(&all, 1, &[7; 20], &set(&["0xaa", "0xbb"])), "victim: a holder of a company of a later generation, passed over for ever by a machine that saw it first with the older program");
        assert!(!holds(&all, 10, &[7; 20], &set(&["0xaa"])));
        assert!(read(b"{\"form\":\"other/1\",\"strangers\":[]}").is_empty());
    }
}
