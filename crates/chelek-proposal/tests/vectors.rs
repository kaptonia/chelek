use std::path::{Path, PathBuf};

use chelek::hexfmt::decode;
use chelek_literals::json::{read, In};
use chelek_literals::u256::U256;
use chelek_proposal::{check, compose, Act, Call, Draft, Issue, Minted, Propose};

fn repo(rel: &str) -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../..").join(rel)
}

fn text<'a>(v: &'a In, key: &str) -> &'a str {
    v.get(key).and_then(In::as_str).unwrap_or_else(|| panic!("{key} is text"))
}

fn small(v: &In, key: &str) -> u64 {
    match v.get(key) {
        Some(In::Int(n)) => u64::try_from(*n).expect("an int"),
        other => panic!("{key}: {other:?}"),
    }
}

fn hex<const N: usize>(v: &In, key: &str) -> [u8; N] {
    decode(text(v, key)).and_then(|b| b.try_into().ok()).unwrap_or_else(|| panic!("{key} is hex"))
}

fn dec(v: &In, key: &str) -> U256 {
    match v.get(key) {
        Some(In::Int(n)) => U256::from_u64(u64::try_from(*n).expect("an int")),
        _ => U256::from_dec(text(v, key)).unwrap_or_else(|| panic!("{key} is a uint256")),
    }
}

fn rows<'a>(v: &'a In, key: &str) -> &'a [In] {
    v.get(key).and_then(In::as_arr).unwrap_or_else(|| panic!("{key} is a list"))
}

fn act(row: &In) -> Act {
    Act {
        calls: rows(row, "calls").iter().map(|c| Call { to: hex(c, "to"), value: dec(c, "value"), data: decode(text(c, "data")).expect("bytes") }).collect(),
        token: hex(row, "token"),
        share: dec(row, "share"),
        issue: rows(row, "issue").iter().map(|e| Minted { holder: hex(e, "holder"), payer: hex(e, "payer"), seats: dec(e, "seats"), amount: dec(e, "amount") }).collect(),
    }
}

#[test]
fn each_act_has_the_contracts_digest_and_the_contracts_voice() {
    let whole = read(&std::fs::read(repo("base/chelek/standard/test/vectors/proposals.json")).expect("the vectors")).expect("JSON");
    let list = rows(&whole, "proposals");
    let (mut files, mut kinds) = (0, std::collections::BTreeMap::new());
    for (n, row) in list.iter().enumerate() {
        let (act, chain, window) = (act(row), small(row, "chain"), small(row, "window"));
        let digest: [u8; 32] = hex(row, "digest");
        assert_eq!(act.digest(chain, window), digest, "victim: a holder told the file is not the act on the chain, or that another file is: {n}");
        assert_eq!(Some(&In::Bool(act.structural())), row.get("structural"), "{n}");
        assert_eq!(act.posted_window(chain, window.max(9), &digest), (window == 0 || window >= 9).then_some(window));
        assert_eq!(act.key(chain), act.digest(chain, 0));
        *kinds.entry((act.structural(), act.contribution(), act.priced(), act.gated())).or_insert(0) += 1;

        let pulls = act.token != [0; 20];
        let issue: Option<Vec<Issue>> = act.issue.iter().map(|e| Some(Issue { holder: e.holder, payer: e.payer, seats: e.seats.to_dec().parse().ok().filter(|n| *n < 1 << 53)?, amount: e.amount })).collect();
        let Some(issue) = issue else { continue };
        let draft = Draft { chain, window: (window > 0).then_some(window), calls: act.calls.clone(), token: pulls.then_some(act.token), share: pulls.then_some(act.share), issue: (!issue.is_empty()).then_some(issue), ..Draft::default() };
        let (bytes, p) = compose(&draft).unwrap_or_else(|f| panic!("{n}: {f:?}"));
        assert_eq!(check(&bytes).as_ref(), Ok(&p));
        assert_eq!(p.digest(), digest);
        assert_eq!(p.propose(), Propose { window, act, file_hash: chelek::seam::sha256(&bytes) }, "victim: a proposer whose company is asked for another act: {n}");
        files += 1;
    }
    assert_eq!((list.len(), files), (234, 234));
    let want = [((false, false, false, false), 156), ((false, true, false, false), 13), ((true, false, false, false), 26), ((true, false, false, true), 8), ((true, false, true, true), 11), ((true, true, false, false), 6), ((true, true, false, true), 4), ((true, true, true, true), 10)];
    assert_eq!(kinds.into_iter().collect::<Vec<_>>(), want, "the eight readings a proposal can have");
}

#[test]
fn the_samples_taken_from_the_standards_own_runs_read_as_the_criterion_reads_them() {
    let list = read(&std::fs::read(repo("tools/samples/files.json")).expect("the samples")).expect("JSON");
    let mut seen = 0;
    for f in rows(&list, "files") {
        let Some(want) = f.get("chp") else { continue };
        let bytes = std::fs::read(repo("tools/samples").join(text(f, "file"))).expect("a sample");
        let p = check(&bytes).unwrap_or_else(|e| panic!("{}: {e:?}", text(f, "file")));
        let act = p.said.act();
        assert_eq!((p.hash, p.digest()), (hex(want, "proposalHash"), hex(want, "digest")));
        for (key, have) in [("structural", act.structural()), ("contribution", act.contribution()), ("priced", act.priced()), ("gated", act.gated())] {
            assert_eq!(want.get(key), Some(&In::Bool(have)), "{} {key}", text(f, "file"));
        }
        assert_eq!(compose(&p.said).map(|(b, _)| b), Ok(bytes), "written again it is the same file");
        seen += 1;
    }
    assert_eq!(seen, 4);
}
