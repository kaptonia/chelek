fn first_quoted(text: &str) -> Option<&str> {
    let open = text.find('"')? + 1;
    let len = text[open..].find('"')?;
    Some(&text[open..open + len])
}

fn value_of<'a>(source: &'a str, name: &str) -> Option<&'a str> {
    let needle = format!(" constant {name} =");
    let mut at = source.match_indices(&needle).map(|(i, m)| i + m.len());
    let (Some(from), None) = (at.next(), at.next()) else { return None };
    let end = from + source[from..].find(';')?;
    Some(source[from..end].trim())
}

fn hashed_words(text: &str) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    for (at, m) in text.match_indices("keccak256(\"") {
        let rest = &text[at + m.len()..];
        if let Some(end) = rest.find('"') {
            let w = rest[..end].to_string();
            if !out.contains(&w) {
                out.push(w);
            }
        }
    }
    out
}

fn table_rows(text: &str) -> Vec<(String, String)> {
    text.lines()
        .filter(|l| l.starts_with('|'))
        .filter_map(|l| {
            let cells: Vec<&str> = l.split('`').collect();
            (cells.len() == 5).then(|| (cells[1].to_string(), cells[3].to_string()))
        })
        .collect()
}

fn version_of(law: &str) -> Option<&str> {
    let mut rows = law.lines().filter(|l| l.starts_with("| `v` |")).filter_map(|l| l.split("byte-equal to `").nth(1)).filter_map(|r| r.split('`').next());
    let one = rows.next()?;
    rows.next().is_none().then_some(one)
}

fn hex_after<'a>(text: &'a str, words: &str) -> Option<&'a str> {
    let rest = &text[text.find(words)? + words.len()..];
    rest[rest.find("`0x")? + 1..].split('`').next()
}

pub struct Sources<'a> {
    pub company: &'a str,
    pub book: &'a str,
    pub identity: &'a str,
    pub charter: &'a str,
    pub proposal: &'a str,
    pub family: &'a str,
    pub succession: &'a str,
}

pub struct Law {
    pub strings: Vec<(&'static str, String)>,
    pub lists: Vec<(&'static str, Vec<String>)>,
    pub numbers: Vec<(&'static str, u64)>,
}

const IDENTITY: [(&str, &str); 18] = [
    ("LOGIC_INITCODE_HASH", "logicInitcodeHash"),
    ("LOGIC", "logic"),
    ("PROXY_CODE_HASH", "proxyCodeHash"),
    ("WALLET_INITCODE_HASH", "walletInitcodeHash"),
    ("WALLET_LOGIC", "walletLogic"),
    ("WALLET_CODE_HASH", "walletCodeHash"),
    ("LEDGER_INITCODE_HASH", "ledgerInitcodeHash"),
    ("LEDGER_LOGIC", "ledgerLogic"),
    ("LEDGER_CODE_HASH", "ledgerCodeHash"),
    ("BOOK_INITCODE_HASH", "bookInitcodeHash"),
    ("BOOK_LOGIC", "bookLogic"),
    ("BOOK_CODE_HASH", "bookCodeHash"),
    ("CLOCK_INITCODE_HASH", "clockInitcodeHash"),
    ("CLOCK", "clock"),
    ("CLOCK_CODE_HASH", "clockCodeHash"),
    ("COPIES_INITCODE_HASH", "copiesInitcodeHash"),
    ("COPIES", "copies"),
    ("COPIES_CODE_HASH", "copiesCodeHash"),
];

const SALTS: [(&str, &str); 6] = [("SALT_COMPANY", ""), ("SALT_WALLET", "/wallet"), ("SALT_LEDGER", "/ledger"), ("SALT_BOOK", "/book"), ("SALT_CLOCK", "/clock"), ("SALT_COPIES", "/copies")];

const TYPES: [(&str, &str, &str); 5] = [
    ("TYPE_HOLDER", "ENCODED_HOLDER", "TH_HOLDER"),
    ("TYPE_FOUNDING", "ENCODED_FOUNDING", "TH_FOUNDING"),
    ("TYPE_CALL", "ENCODED_CALL", "TH_CALL"),
    ("TYPE_ISSUE", "ENCODED_ISSUE", "TH_ISSUE"),
    ("TYPE_PROPOSAL", "ENCODED_PROPOSAL", "TH_PROPOSAL"),
];

pub fn read(s: &Sources<'_>) -> Result<Law, String> {
    let need = |what: &str, v: Option<&str>| v.map(str::to_string).ok_or_else(|| format!("the base does not say {what} once"));
    let mut strings: Vec<(&'static str, String)> = Vec::new();

    let rows = table_rows(s.identity);
    if rows.len() != IDENTITY.len() {
        return Err(format!("CODEHASH.md: {} rows, not {}", rows.len(), IDENTITY.len()));
    }
    for (name, key) in IDENTITY {
        strings.push((name, need(key, rows.iter().find(|(k, _)| k == key).map(|(_, v)| v.as_str()))?));
    }

    let salts = hashed_words(s.identity);
    if salts.len() != SALTS.len() {
        return Err(format!("CODEHASH.md: {} salts, not {}", salts.len(), SALTS.len()));
    }
    for (name, tail) in SALTS {
        let hit: Vec<&String> = salts.iter().filter(|w| if tail.is_empty() { w.matches('/').count() == 1 } else { w.ends_with(tail) }).collect();
        match hit.as_slice() {
            [one] => strings.push((name, one.to_string())),
            _ => return Err(format!("CODEHASH.md: {} salts for {name}", hit.len())),
        }
    }

    for (own, whole, constant) in TYPES {
        let text = need(constant, value_of(s.company, constant).and_then(first_quoted))?;
        let end = text.find(')').ok_or_else(|| format!("{constant}: no type string"))? + 1;
        strings.push((own, text[..end].to_string()));
        strings.push((whole, text));
    }
    strings.push(("TYPE_RECEIPT", need("RECEIPT_TYPEHASH", value_of(s.book, "RECEIPT_TYPEHASH").and_then(first_quoted))?));
    let words = hashed_words(s.book);
    let at = words.iter().position(|w| w.starts_with("EIP712Domain("));
    let Some([domain, name, version]) = at.and_then(|i| words.get(i..i + 3)) else { return Err("ChelekBook.sol: no receipt domain of a type, a name and a version".into()) };
    strings.push(("TYPE_RECEIPT_DOMAIN", domain.clone()));
    strings.push(("DOMAIN_NAME", name.clone()));
    strings.push(("DOMAIN_VERSION", version.clone()));
    if !s.book.contains("bytes2(0x1901)") {
        return Err("ChelekBook.sol: the receipt digest no longer opens with 0x1901".into());
    }
    strings.push(("EIP712_DIGEST_PREFIX", "0x1901".into()));

    let part = |name: &str| need(name, value_of(s.company, name).filter(|v| v.starts_with("0x")));
    let head = format!("{}{}", part("INIT_PREFIX")?, &part("RUNTIME_PREFIX")?[2..]);
    let tail = part("RUNTIME_SUFFIX")?;
    for bytes in [&head, &tail] {
        if !s.charter.contains(bytes.as_str()) {
            return Err(format!("the charter law's section 1 does not fix {bytes}"));
        }
    }
    strings.push(("PROXY_INITCODE_PREFIX", head));
    strings.push(("PROXY_INITCODE_SUFFIX", tail));
    strings.push(("PUBLIC_DEPLOYER", part("DEPLOYER")?));
    strings.push(("SUCCESSION_BOOK", part("SUCCESSION")?));
    for (name, constant) in [("BOOK_SAYS_LOGIC", "COMPANY_LOGIC"), ("BOOK_SAYS_WALLET_LOGIC", "WALLET_LOGIC"), ("BOOK_SAYS_COPIES", "COPIES"), ("BOOK_SAYS_SUCCESSION", "SUCCESSION")] {
        strings.push((name, need(constant, value_of(s.book, constant))?));
    }

    strings.push(("DOC_CHARTER", need("the charter's version", version_of(s.charter))?));
    strings.push(("DOC_PROPOSAL", need("the proposal's version", version_of(s.proposal))?));

    let flat = s.family.split_whitespace().collect::<Vec<_>>().join(" ");
    strings.push(("SUCCESSION_INITCODE_HASH", need("the succession book's initcode hash", hex_after(&flat, "under the pinned compile), whose keccak256 is"))?));
    let salt: Vec<String> = hashed_words(&flat).into_iter().filter(|w| w.ends_with("/succession-book")).collect();
    let [salt] = salt.as_slice() else { return Err(format!("the family standard names {} salts for the succession book", salt.len())) };
    strings.push(("SALT_SUCCESSION", salt.clone()));
    let section = s.succession.split("# GaleedSuccessionBook codeHash").nth(1).unwrap_or("");
    strings.push(("SUCCESSION_CODE_HASH", need("the succession book's code hash", hex_after(section, "codeHash (keccak256 of the runtime bytecode):"))?));

    let thirteen: Vec<String> = s
        .proposal
        .split("**[D] 4.2 The structural reading.**")
        .nth(1)
        .and_then(|r| r.split("the structural functions").next())
        .unwrap_or("")
        .lines()
        .filter_map(|l| l.strip_prefix("    "))
        .filter(|l| l.ends_with(')'))
        .map(str::to_string)
        .collect();
    if thirteen.len() != 13 {
        return Err(format!("the proposal law's section 4.2 gives {} strings, not thirteen", thirteen.len()));
    }

    let count = |name: &str| value_of(s.book, name).and_then(|v| v.parse::<u64>().ok()).ok_or_else(|| format!("ChelekBook.sol: no number {name}"));
    Ok(Law { strings, lists: vec![("STRUCTURAL", thirteen)], numbers: vec![("SIGNERS_MAX", count("MAX_SIGNERS")?), ("SALE_BIDS_MAX", count("MAX_CANDIDATES")?)] })
}
