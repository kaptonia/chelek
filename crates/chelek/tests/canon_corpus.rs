use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use chelek::json::{parse, Value};
use chelek::seam;
use chelek::tokens::CanonToken;

fn list(v: Option<&Value>) -> &[Value] {
    v.and_then(Value::as_arr).map_or(&[], Vec::as_slice)
}

fn agrees(corpora: &Path, law: &str) -> usize {
    let root = corpora.join(format!("{law}-corpus"));
    let manifest = parse(&std::fs::read(root.join("manifest.json")).unwrap_or_else(|e| panic!("{}: {e}", root.display()))).expect("a JSON manifest");
    let mut want: BTreeMap<&str, Option<&str>> = BTreeMap::new();
    for case in list(manifest.member("cases")) {
        let (Some(path), Some(predicted @ Value::Obj(_))) = (case.member("path").and_then(Value::as_str), case.member("predicted")) else { continue };
        let token = predicted.member("token").and_then(Value::as_str).filter(|t| CanonToken::ALL.iter().any(|c| c.as_str() == *t));
        assert_eq!(*want.entry(path).or_insert(token), token, "{path}: one document, one answer");
    }
    let mut docs = 0;
    for (path, token) in want.iter().filter(|(p, _)| p.starts_with("docs/")) {
        let bytes = std::fs::read(root.join(path)).unwrap_or_else(|e| panic!("{path}: {e}"));
        let said = seam::accept(&bytes);
        assert_eq!(said.as_ref().err().map(|t| t.as_str()), *token, "{law} {path}: victim: two parties of whom one reads the document and the other is told it is broken");
        if let Ok(v) = said {
            assert_eq!(seam::write(&v), bytes, "{path}: written as it was read");
        }
        docs += 1;
    }
    assert_eq!(docs, std::fs::read_dir(root.join("docs")).expect("the documents").count(), "every document was asked");
    docs
}

#[test]
fn both_laws_documents_are_taken_and_refused_as_the_criteria_do() {
    let base = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../base/chelek-conformance");
    assert_eq!((agrees(&base, "charter"), agrees(&base, "proposal")), (339, 732));
}

#[test]
#[ignore = "reads the corpora of seeds 2 to 6 that tools/converge lays down: CHELEK_SEED_CORPORA names their folder"]
fn six_seeds_of_both_laws_are_taken_and_refused_as_the_criteria_do() {
    let at = PathBuf::from(std::env::var_os("CHELEK_SEED_CORPORA").expect("CHELEK_SEED_CORPORA"));
    let first = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../base/chelek-conformance");
    let mut seeds: Vec<PathBuf> = std::fs::read_dir(&at).expect("the seeds").map(|e| e.expect("a seed").path()).filter(|p| p.join("charter-corpus").is_dir()).collect();
    seeds.push(first);
    assert_eq!(seeds.len(), 6, "{seeds:?}");
    assert_eq!(seeds.iter().map(|s| agrees(s, "charter") + agrees(s, "proposal")).sum::<usize>(), 6_426);
}
