use crate::constants::{PresetKind, Slot, PRESETS, TX_GAS_CAP};
use crate::gas::{self, Act, Coin};
use crate::json::Out;
use crate::misuse::{self, Misuse};
use crate::names::{self, Kind};
use crate::schema::{Arg, Verb, T_STR};
use crate::standard::{self, Part};
use crate::refusal::{self, Door, House};
use crate::{contract, events, literals as lit, release};

pub const VERBS: [Verb; 6] = [
    Verb::plain("error", &[Arg::need("--selector", T_STR)]),
    Verb::plain("refusals", &[Arg::need("--contract", T_STR), Arg::need("--entry", T_STR)]),
    Verb::plain("event", &[Arg::need("--topic", T_STR)]),
    Verb::plain("generation", &[Arg::need("--address", T_STR), Arg::need("--founding", T_STR)]),
    Verb::plain("name", &[Arg::opt("--department", T_STR), Arg::opt("--attachment", T_STR)]),
    Verb::plain("release", &[]),
];

type Said = Result<(Out, u8), Misuse>;

const YES: u8 = 0;
const NO: u8 = 1;

pub fn ask(argv: &[String]) -> Option<Said> {
    let (verb, rest) = argv.split_first()?;
    let verb = VERBS.iter().find(|v| v.verb == verb)?;
    Some(crate::schema::read_pairs(rest).and_then(|pairs| {
        if let Some((other, _)) = pairs.iter().find(|(k, _)| !verb.args.iter().any(|a| a.name == k)) {
            return Err(Misuse::unknown_arg(verb.verb, other));
        }
        let one = |flag: &str| match pairs.iter().filter(|(k, _)| k == flag).collect::<Vec<_>>().as_slice() {
            [] => Ok(None),
            [(_, v)] => Ok(Some(v.clone())),
            _ => Err(Misuse::repeated(flag)),
        };
        match verb.verb {
            "error" => error(&hex::<4>("--selector", one("--selector")?)?),
            "refusals" => refusals(&one("--contract")?.ok_or_else(|| Misuse::missing("--contract"))?, &one("--entry")?.ok_or_else(|| Misuse::missing("--entry"))?),
            "event" => event(&hex::<32>("--topic", one("--topic")?)?),
            "generation" => generation(&hex::<20>("--address", one("--address")?)?, &hex::<32>("--founding", one("--founding")?)?),
            "name" => name(one("--department")?, one("--attachment")?),
            _ => may_ship(),
        }
    }))
}

fn hex<const N: usize>(flag: &str, given: Option<String>) -> Result<[u8; N], Misuse> {
    let given = given.ok_or_else(|| Misuse::missing(flag))?;
    chelek::hexfmt::decode(&given).and_then(|b| b.try_into().ok()).ok_or_else(|| Misuse::bad(flag, &given, misuse::HEX_N))
}

fn text(s: impl Into<String>) -> Out {
    Out::S(s.into())
}

fn texts<'a>(list: impl IntoIterator<Item = &'a &'a str>) -> Out {
    Out::A(list.into_iter().map(|x| text(*x)).collect())
}

fn answered(found: Option<Vec<(&'static str, Out)>>) -> Said {
    let (mut rows, ok) = match found {
        Some(rows) => (rows, true),
        None => (Vec::new(), false),
    };
    rows.push(("ok", Out::B(ok)));
    Ok((Out::O(rows), if ok { YES } else { NO }))
}

fn error(selector: &[u8; 4]) -> Said {
    answered(contract::sig_of(selector).map(|sig| vec![("layer", contract::name_of(selector).and_then(refusal::layer).map_or(Out::Null, |l| text(l.word()))), ("signature", text(sig))]))
}

fn refusals(contract: &str, name: &str) -> Said {
    let found = House::of(contract).and_then(|h| refusal::entry(h, name)).map(|e| {
        let mut names: Vec<&str> = refusal::through(e.door.house, name).iter().filter_map(|d| refusal::entry(d.house, d.entry)).flat_map(|e| e.own.iter().copied()).collect();
        names.sort_unstable();
        names.dedup();
        let from = |d: &Door| text(format!("{}.{}", d.house.word(), d.entry));
        let row = |n: &str| Out::O(vec![("from", Out::A(refusal::sources(e.door.house, name, n).iter().map(from).collect())), ("name", text(n))]);
        vec![("names", Out::A(names.into_iter().map(row).collect())), ("writes", Out::B(e.writes))]
    });
    answered(found)
}

fn event(topic: &[u8; 32]) -> Said {
    answered(events::of_topic(topic).map(|e| vec![("contract", text(e.contract)), ("indexed", Out::A(e.indexed.iter().map(|i| Out::B(*i)).collect())), ("signature", text(e.sig))]))
}

fn generation(address: &[u8; 20], founding: &[u8; 32]) -> Said {
    answered(standard::generation_of(address, founding).map(|g| vec![("company", text(g.company.salt))]))
}

fn name(department: Option<String>, attachment: Option<String>) -> Said {
    let (kind, given) = match (department, attachment) {
        (Some(d), None) => (Kind::Department, d),
        (None, Some(a)) => (Kind::Attachment, a),
        (None, None) => return Err(Misuse::missing("--department")),
        _ => return Err(Misuse::both(&["--department", "--attachment"], misuse::ONE_FORM)),
    };
    match names::encode(kind, &given) {
        Ok(raw) => answered(Some(vec![("shown", text(names::shown(kind, &raw))), ("written", text(raw))])),
        Err(why) => Ok((Out::O(vec![("ok", Out::B(false)), ("token", text(why.word()))]), NO)),
    }
}

fn gaps() -> Out {
    Out::A(release::may_ship().err().unwrap_or_default().into_iter().map(|g| Out::O(vec![("bornIn", text(g.born_in)), ("name", text(g.cell)), ("why", text(g.why))])).collect())
}

fn may_ship() -> Said {
    let ok = release::may_ship().is_ok();
    Ok((Out::O(vec![("ok", Out::B(ok)), ("unfilled", gaps())]), if ok { YES } else { NO }))
}

fn code(name: &str, p: &Part) -> Out {
    Out::O(vec![("bytes", Out::N(p.initcode.len() as u64)), ("initcodeHash", text(chelek::hexfmt::encode(&chelek::cryptox::keccak256(p.initcode)))), ("name", text(name))])
}

fn slot(cell: Option<&Slot<u64>>) -> Out {
    cell.and_then(Slot::get).map_or(Out::Null, |n| Out::N(*n))
}

pub fn facts() -> Out {
    let g = standard::CURRENT;
    let most = |act| Out::N(gas::most(act, TX_GAS_CAP));
    let rows = vec![
        ("logicInitcodeHash", text(g.company.initcode_hash)),
        ("logic", text(g.company.address)),
        ("proxyCodeHash", text(g.company.proxy_code_hash.unwrap_or_default())),
        ("walletInitcodeHash", text(g.wallet.initcode_hash)),
        ("walletLogic", text(g.wallet.address)),
        ("walletCodeHash", text(g.wallet.proxy_code_hash.unwrap_or_default())),
        ("ledgerInitcodeHash", text(g.ledger.initcode_hash)),
        ("ledgerLogic", text(g.ledger.address)),
        ("ledgerCodeHash", text(g.ledger.proxy_code_hash.unwrap_or_default())),
        ("bookInitcodeHash", text(g.book.initcode_hash)),
        ("bookLogic", text(g.book.address)),
        ("bookCodeHash", text(g.book.proxy_code_hash.unwrap_or_default())),
        ("clockInitcodeHash", text(g.clock.initcode_hash)),
        ("clock", text(g.clock.address)),
        ("clockCodeHash", text(g.clock.code_hash)),
        ("copiesInitcodeHash", text(g.copies.initcode_hash)),
        ("copies", text(g.copies.address)),
        ("copiesCodeHash", text(g.copies.code_hash)),
    ];
    let codes = ["company", "wallet", "ledger", "book", "clock", "copies"].iter().zip(g.parts()).map(|(n, p)| code(n, p)).chain([code("succession-book", &standard::SUCCESSION)]).collect();
    let networks = PRESETS
        .iter()
        .map(|n| {
            Out::O(vec![
                ("chainId", Out::N(n.chain_id)),
                ("firstBlock", slot(n.first_block.as_ref())),
                ("gasCap", Out::N(n.gas_cap)),
                ("kind", text(match n.kind {
                    PresetKind::Factory => "main",
                    PresetKind::Test => "test",
                    PresetKind::Wallet => "wallet",
                })),
                ("logIndexes", texts(n.log_indexes)),
                ("name", text(n.name)),
                ("nodes", texts(n.factory)),
                ("successionFirstBlock", Out::N(n.succession_first_block)),
                ("usdc", n.usdc().map_or(Out::Null, |t| text(t.address))),
            ])
        })
        .collect();
    Out::O(vec![
        ("codes", Out::A(codes)),
        (
            "crowd",
            Out::O(vec![
                ("founders", Out::N(gas::founders(TX_GAS_CAP))),
                ("fundedPlain", most(Act::ExecuteFunding(Coin::Plain))),
                ("fundedProxied", most(Act::ExecuteFunding(Coin::Proxied))),
                ("fundedProxiedGas", Out::N(gas::estimate(Act::ExecuteFunding(Coin::Proxied), gas::most(Act::ExecuteFunding(Coin::Proxied), TX_GAS_CAP)))),
                ("issue", most(Act::ExecuteIssue)),
                ("pricedIssuePlain", most(Act::ExecutePricedIssue(Coin::Plain))),
                ("pricedIssueProxied", most(Act::ExecutePricedIssue(Coin::Proxied))),
            ]),
        ),
        ("documents", texts(&lit::DOCUMENT_VERSIONS)),
        ("networks", Out::A(networks)),
        ("salts", texts(&lit::DEPLOY_SALTS)),
        ("standard", Out::O(rows)),
        ("structural", texts(&lit::STRUCTURAL)),
        ("unfilled", gaps()),
    ])
}
