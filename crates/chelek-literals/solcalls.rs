use std::collections::{BTreeMap, BTreeSet};

#[derive(Default)]
struct Fun {
    outside: bool,
    writes: bool,
    guards: Vec<String>,
    body: Vec<String>,
}

pub struct Row {
    pub contract: String,
    pub name: String,
    pub writes: bool,
    pub own: Vec<String>,
    pub brings: Vec<(String, String)>,
}

const FACES: [(&str, &str); 5] = [("IChelek", "Chelek"), ("IChelekTable", "Chelek"), ("IChelekWallet", "ChelekWallet"), ("IChelekLedger", "ChelekLedger"), ("ChelekBook", "ChelekBook")];

fn words(text: &str) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    let mut cur = String::new();
    for c in text.chars() {
        if c.is_ascii_alphanumeric() || c == '_' {
            cur.push(c);
            continue;
        }
        if !cur.is_empty() {
            out.push(std::mem::take(&mut cur));
        }
        if !c.is_whitespace() {
            out.push(c.to_string());
        }
    }
    out
}

fn past(t: &[String], open: usize) -> usize {
    let (a, b) = if t[open] == "{" { ("{", "}") } else { ("(", ")") };
    let mut depth = 0;
    for (i, w) in t.iter().enumerate().skip(open) {
        if w == a {
            depth += 1;
        } else if w == b {
            depth -= 1;
            if depth == 0 {
                return i + 1;
            }
        }
    }
    t.len()
}

type Contracts = BTreeMap<String, BTreeMap<String, Fun>>;

fn read(sources: &[(String, String)]) -> Contracts {
    let mut all = Contracts::new();
    for (_, text) in sources {
        let t = words(&crate::solsrc::blank(text));
        let (mut contract, mut i) = (String::new(), 0);
        while i < t.len() {
            match t[i].as_str() {
                "contract" => contract = t.get(i + 1).cloned().unwrap_or_default(),
                "interface" | "library" => {
                    while i < t.len() && t[i] != "{" {
                        i += 1;
                    }
                    i = past(&t, i);
                    continue;
                }
                kind @ ("function" | "modifier") => {
                    let name = t[i + 1].clone();
                    let mut j = i + 2;
                    if t[j] == "(" {
                        j = past(&t, j);
                    }
                    let mut f = Fun { writes: true, ..Fun::default() };
                    while t[j] != "{" && t[j] != ";" {
                        match t[j].as_str() {
                            "external" | "public" => f.outside = true,
                            "view" | "pure" => f.writes = false,
                            "(" => {
                                j = past(&t, j);
                                continue;
                            }
                            w => f.guards.push(w.to_string()),
                        }
                        j += 1;
                    }
                    if t[j] == "{" {
                        let end = past(&t, j);
                        f.body = t[j..end].to_vec();
                        j = end;
                    }
                    f.outside &= kind == "function";
                    all.entry(contract.clone()).or_default().insert(name, f);
                    i = j;
                    continue;
                }
                _ => {}
            }
            i += 1;
        }
    }
    all
}

fn face(name: &str) -> Option<&'static str> {
    FACES.iter().find(|(f, _)| *f == name).map(|(_, c)| *c)
}

fn before(body: &[String], dot: usize) -> Option<&'static str> {
    let w = body.get(dot.checked_sub(1)?)?;
    if w != ")" {
        return body.windows(2).find(|p| p[1] == *w && face(&p[0]).is_some()).and_then(|p| face(&p[0]));
    }
    let mut depth = 0;
    for i in (0..dot).rev() {
        match body[i].as_str() {
            ")" => depth += 1,
            "(" => {
                depth -= 1;
                if depth == 0 {
                    return face(body.get(i.checked_sub(1)?)?);
                }
            }
            _ => {}
        }
    }
    None
}

fn walk(own: &BTreeMap<String, Fun>, name: &str, seen: &mut BTreeSet<String>, errors: &mut BTreeSet<String>, out: &mut BTreeSet<(String, String)>) {
    let Some(f) = own.get(name).filter(|_| seen.insert(name.to_string())) else { return };
    for g in &f.guards {
        walk(own, g, seen, errors, out);
    }
    for (i, w) in f.body.iter().enumerate() {
        let (was, next) = (i.checked_sub(1).map(|p| f.body[p].as_str()), f.body.get(i + 1).map(String::as_str));
        if was == Some("revert") && next == Some("(") {
            errors.insert(w.clone());
        } else if next == Some("(") && was == Some(".") {
            if let Some(c) = before(&f.body, i - 1) {
                out.insert((c.to_string(), w.clone()));
            }
        } else if next == Some("(") {
            walk(own, w, seen, errors, out);
        }
    }
}

pub fn rows(sources: &[(String, String)]) -> Vec<Row> {
    let all = read(sources);
    let mut out = Vec::new();
    for (contract, own) in &all {
        for (name, f) in own.iter().filter(|(_, f)| f.outside) {
            let (mut errors, mut calls) = (BTreeSet::new(), BTreeSet::new());
            walk(own, name, &mut BTreeSet::new(), &mut errors, &mut calls);
            out.push(Row { contract: contract.clone(), name: name.clone(), writes: f.writes, own: errors.into_iter().collect(), brings: calls.into_iter().collect() });
        }
    }
    let quiet: BTreeSet<(String, String)> = out.iter().filter(|r| r.own.is_empty() && r.brings.is_empty()).map(|r| (r.contract.clone(), r.name.clone())).collect();
    for r in &mut out {
        r.brings.retain(|b| !quiet.contains(b));
    }
    out
}
