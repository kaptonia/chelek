use chelek_literals::constants::{network_of, NETWORK_BASE_SEPOLIA, PRESETS};
use chelek_literals::json::{read_raw, Raw};
use chelek_literals::law;
use chelek_literals::release::ONE_SEQUENCER;
use chelek_literals::standard::PUBLIC_DEPLOYER_CODE_HASH;

fn readings() -> Raw {
    read_raw(include_bytes!("samples/netread.json")).expect("what the read-only run wrote")
}

fn arr(v: Option<&Raw>) -> &[Raw] {
    match v {
        Some(Raw::Arr(a)) => a,
        _ => &[],
    }
}

fn ok<'a>(v: &'a Raw, path: &[&str]) -> Option<&'a Raw> {
    path.iter().try_fold(v, |v, k| v.get(k)).and_then(|v| v.get("ok"))
}

fn each_node(f: &mut dyn FnMut(u64, &str, &Raw)) {
    let r = readings();
    for c in arr(r.get("chains")) {
        let chain = c.get("chain").and_then(Raw::as_u64).expect("a chain");
        for n in arr(c.get("nodes")) {
            f(chain, n.get("node").and_then(Raw::as_str).expect("a node"), n);
        }
    }
}

#[test]
fn what_is_listed_of_each_chain_is_what_two_operators_said_of_it() {
    let mut book = std::collections::BTreeMap::new();
    let mut coins = std::collections::BTreeMap::new();
    each_node(&mut |chain, node, n| {
        let net = network_of(chain).expect("a preset");
        for (part, want) in [("publicDeployer", PUBLIC_DEPLOYER_CODE_HASH), ("successionBook", law::SUCCESSION_CODE_HASH)] {
            if let Some(got) = ok(n, &["ground", part]) {
                assert_eq!(got.get("keccak").and_then(Raw::as_str), Some(want), "{node}: {part}");
                *book.entry((chain, part)).or_insert(0) += 1;
            }
        }
        if ok(n, &["ground", "multicall3"]).is_some() {
            *book.entry((chain, "multicall3")).or_insert(0) += 1;
        }
        let first = n.get("succession");
        if let (Some(at), Some(before)) = (first.and_then(|s| ok(s, &["codeAt"])), first.and_then(|s| ok(s, &["codeBefore"]))) {
            assert_eq!(first.and_then(|s| s.get("firstBlock")).and_then(Raw::as_u64), Some(net.succession_first_block));
            assert!(at.as_u64() > Some(0) && before.as_u64() == Some(0), "{node}: victim: one whose change of key before the listed block is never found");
            *book.entry((chain, "first block")).or_insert(0) += 1;
        }
        for t in arr(n.get("tokens")) {
            let listed = t.get("listed").expect("listed");
            let address = listed.get("address").and_then(Raw::as_str).expect("an address");
            let token = net.tokens.iter().find(|x| x.address == address).expect("a coin of the table");
            if let Some(d) = ok(t, &["decimals"]) {
                assert_eq!(d.as_u64(), Some(token.decimals.into()), "{node}: victim: one who pays a thousand times the {} they meant", token.symbol);
                *coins.entry((chain, token.symbol)).or_insert(0) += 1;
            }
            if let Some(s) = ok(t, &["symbol"]).and_then(Raw::as_str) {
                assert_eq!(s.replace('₮', "T"), token.symbol, "{node}");
            }
        }
    });
    for net in PRESETS {
        for part in ["publicDeployer", "successionBook", "multicall3"] {
            assert!(book.get(&(net.chain_id, part)).is_some_and(|n| *n >= 2), "{}: {part}", net.name);
        }
        for t in net.tokens {
            assert!(coins.get(&(net.chain_id, t.symbol)).is_some_and(|n| *n >= 1), "{}: {}", net.name, t.symbol);
        }
    }
    let read_at_first: Vec<&str> = PRESETS.iter().filter(|n| !book.contains_key(&(n.chain_id, "first block"))).map(|n| n.name).collect();
    assert_eq!(read_at_first, ["arbitrum"], "no node of that chain keeps the state of its listed block; its receipt is held");
}

#[test]
fn the_third_node_of_base_sepolia_was_read_and_its_final_height_is_near_its_head() {
    let third = NETWORK_BASE_SEPOLIA.factory[2];
    let mut read = false;
    each_node(&mut |chain, node, n| {
        if chain == NETWORK_BASE_SEPOLIA.chain_id && node == third {
            read = true;
            let behind = ok(n, &["finalized"]).and_then(|f| f.get("secondsBehind")).and_then(Raw::as_u64);
            assert!(behind.is_some_and(|s| s < 3_600), "victim: a seller who waits two days for a payment that was final in a quarter of an hour: {behind:?}");
        }
    });
    assert!(read, "{third}");
}

#[test]
fn how_long_a_forced_inclusion_takes_is_the_window_each_chain_is_configured_with() {
    let kept = read_raw(include_bytes!("samples/rollup-config.json")).expect("what the nodes answered");
    let mut chains = Vec::new();
    for c in arr(kept.get("chains")) {
        let n = |path: &[&str]| path.iter().try_fold(c, |v, k| v.get(k)).and_then(Raw::as_u64);
        let chain = n(&["chain"]).expect("a chain");
        assert_eq!((n(&["chainId"]), n(&["rollupConfig", "l2_chain_id"])), (Some(chain), Some(chain)), "the answer is that chain's own");
        assert!([Some(1), Some(11_155_111)].contains(&n(&["rollupConfig", "l1_chain_id"])), "its parent makes a block every twelve seconds");
        let secs = n(&["rollupConfig", "seq_window_size"]).map(|blocks| blocks * 12);
        assert_eq!(network_of(chain).and_then(|n| n.forced_inclusion_secs).and_then(|s| s.get().copied()), secs, "victim: a holder whose veto the sequencer leaves out, told a shorter wait");
        chains.push(chain);
    }
    chains.sort_unstable();
    let mut want = ONE_SEQUENCER;
    want.sort_unstable();
    assert_eq!(chains, want);
}
