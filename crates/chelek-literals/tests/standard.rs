use chelek::cryptox::keccak256;
use chelek::hexfmt::{decode, encode};
use chelek_literals::json::{self, In};
use chelek_literals::standard::{self, create2, generation_of, proxy_code_hash, proxy_initcode_hash, Part, CURRENT, GENERATIONS, SUCCESSION};
use chelek_literals::{law, literals as lit};

fn root() -> std::path::PathBuf {
    std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
}

fn base(rel: &str) -> String {
    let at = root().join("base").join(rel);
    std::fs::read_to_string(&at).unwrap_or_else(|e| panic!("{}: {e}", at.display()))
}

fn stands_where_its_code_says(p: &Part, says: &str) {
    assert_eq!(encode(&keccak256(p.initcode)), p.initcode_hash, "{says}: the creation code carried is the one the hash names; victim: whoever deploys the missing contract and pays for another");
    let at = create2(&law::PUBLIC_DEPLOYER_BYTES, &standard::salt(p.salt), &keccak256(p.initcode));
    assert_eq!((at, encode(&at)), (p.at, p.address.to_ascii_lowercase()), "{says}: at the address the public deployer gives it");
}

fn runtime_inside(initcode: &[u8], code_hash: &str) -> bool {
    (0..initcode.len()).any(|i| encode(&keccak256(&initcode[i..])) == code_hash)
}

#[test]
fn the_eighteen_values_follow_from_the_six_creation_codes() {
    let g = CURRENT;
    for (p, says) in g.parts().into_iter().zip(["company", "wallet", "ledger", "book", "clock", "copies"]) {
        stands_where_its_code_says(p, says);
    }
    for (p, says) in [(&g.company, "company"), (&g.wallet, "wallet"), (&g.ledger, "ledger"), (&g.book, "book")] {
        assert_eq!(Some(encode(&proxy_code_hash(&p.at)).as_str()), p.proxy_code_hash, "{says}: the proxy's code");
        assert_ne!(Some(p.code_hash), p.proxy_code_hash, "{says}: the code at the logic is not the code of its proxies; victim: one told a chain lacks a contract that stands there");
    }
    for (p, says) in [(&g.clock, "clock"), (&g.copies, "copies")] {
        assert!(runtime_inside(p.initcode, p.code_hash), "{says}: the code it leaves on the chain");
    }
}

#[test]
fn the_eighteen_values_are_the_locks() {
    let lock = json::read(&std::fs::read(root().join("BASE-LOCK.json")).expect("the lock")).expect("JSON");
    let In::Obj(rows) = lock.get("standard").expect("a standard section") else { panic!("the section is an object") };
    let g = CURRENT;
    let own = [
        ("logicInitcodeHash", g.company.initcode_hash),
        ("logic", g.company.address),
        ("proxyCodeHash", g.company.proxy_code_hash.expect("a proxy")),
        ("walletInitcodeHash", g.wallet.initcode_hash),
        ("walletLogic", g.wallet.address),
        ("walletCodeHash", g.wallet.proxy_code_hash.expect("a proxy")),
        ("ledgerInitcodeHash", g.ledger.initcode_hash),
        ("ledgerLogic", g.ledger.address),
        ("ledgerCodeHash", g.ledger.proxy_code_hash.expect("a proxy")),
        ("bookInitcodeHash", g.book.initcode_hash),
        ("bookLogic", g.book.address),
        ("bookCodeHash", g.book.proxy_code_hash.expect("a proxy")),
        ("clockInitcodeHash", g.clock.initcode_hash),
        ("clock", g.clock.address),
        ("clockCodeHash", g.clock.code_hash),
        ("copiesInitcodeHash", g.copies.initcode_hash),
        ("copies", g.copies.address),
        ("copiesCodeHash", g.copies.code_hash),
    ];
    assert_eq!(rows.len(), own.len());
    for (key, value) in own {
        assert_eq!(lock.get("standard").and_then(|s| s.get(key)).and_then(In::as_str), Some(value), "{key}");
    }
}

#[test]
fn the_succession_book_is_the_familys_one() {
    stands_where_its_code_says(&SUCCESSION, "succession book");
    assert!(runtime_inside(SUCCESSION.initcode, SUCCESSION.code_hash));
    assert_eq!(law::BOOK_SAYS_SUCCESSION, SUCCESSION.address, "the company and its book read one succession book");
    let (deployer, hash) = (encode(&law::PUBLIC_DEPLOYER_BYTES), SUCCESSION.initcode_hash);
    assert!(base("docs/chelek-charter-v1.md").contains(&deployer) && base("docs/eravon-standard-v1.md").contains(hash));
}

#[test]
fn the_addresses_the_books_logic_holds_are_the_tables() {
    let g = CURRENT;
    assert_eq!((law::BOOK_SAYS_LOGIC, law::BOOK_SAYS_WALLET_LOGIC, law::BOOK_SAYS_COPIES), (g.company.address, g.wallet.address, g.copies.address), "victim: a company whose book asks another copies book which chains it stands on");
}

#[test]
fn a_company_is_known_by_the_generation_whose_logic_gives_its_address() {
    let founding = decode("0x8ae4f1a69bf4cac34e8eb0bbdd87e0a3974271ac619f26a7e92ae6724b97144a").and_then(|b| b.try_into().ok()).expect("a digest");
    let company = decode("0xf88c864769c550b699f134807e5e04961f0fc90d").and_then(|b| b.try_into().ok()).expect("an address");
    assert_eq!(generation_of(&company, &founding).map(|g| g.company.address), Some(GENERATIONS[0].company.address));
    let mut other = company;
    other[19] ^= 1;
    assert!(generation_of(&other, &founding).is_none(), "victim: one who adds a contract that only claims to be a company");
    let unfounded = create2(&law::PUBLIC_DEPLOYER_BYTES, &[0; 32], &proxy_initcode_hash(&CURRENT.company.at));
    assert!(generation_of(&unfounded, &[0; 32]).is_none(), "a proxy with no founding digest is no company yet");
}

#[test]
fn the_proxies_creation_hashes_are_the_ones_written_down() {
    for (p, want) in [
        (&CURRENT.company, "0x4400288f2577f2511dcd618001956ddd8c9264c83fa2a9a2cd1adaa36c380c90"),
        (&CURRENT.wallet, "0xf9fa3a7b5a6863c6414adf89b8598c33bffc1d491722237a6b6603362fae8c74"),
        (&CURRENT.ledger, "0xbe22f8950eb8b0c826915497755bcc8932d11a8a7f19ec76616507eb44c9890b"),
        (&CURRENT.book, "0xb92fc9c131df694013f1994848c72e266bc1d861c33266685cd9a787fb8c526c"),
    ] {
        assert_eq!(encode(&proxy_initcode_hash(&p.at)), want);
    }
}

#[test]
fn the_two_storage_places_read_directly_are_where_the_contracts_keep_them() {
    let s = CURRENT.slots;
    for (id, want) in [(0, "0x352feee0eea125f11f791c1b77524172e9bc20f1b719b6cef0fc24f64db8e15e"), (1, "0x352feee0eea125f11f791c1b77524172e9bc20f1b719b6cef0fc24f64db8e16b"), (7, "0x352feee0eea125f11f791c1b77524172e9bc20f1b719b6cef0fc24f64db8e1b9")] {
        assert_eq!(s.proposal(id).map(|a| encode(&a)).as_deref(), Some(want), "proposal {id}");
    }
    assert!(s.proposal(u64::MAX).is_some());
    assert_eq!(encode(&s.tied(1)), "0xbbc70db1b6c7afd11e79c0fb0051300458f1a3acb8ee9789d9b6b26c61ad9bc7");
}

const SELECTORS: [(&str, &str); 13] = [
    ("setSchedule(uint256,uint256,uint256[40])", "0x9ea9a718"),
    ("setSuccessor(address)", "0x10e5bff8"),
    ("appoint(address,string[])", "0x61eb4be8"),
    ("setRetention(address,uint16,uint256,uint32)", "0x4c358e55"),
    ("affirm(uint256)", "0x77e54302"),
    ("transferSeats(address,uint256)", "0xbcefb5a7"),
    ("approveSeats(address,uint256)", "0x953155dc"),
    ("bindWallet(address,address)", "0xfe67c6d7"),
    ("allow(address,address,uint256)", "0xa79fafa4"),
    ("declare(address)", "0xa8788022"),
    ("accede(address)", "0x2e3eadf8"),
    ("record(uint256,address)", "0x83ac0c57"),
    ("strike(uint256)", "0x4674dce3"),
];

#[test]
fn the_thirteen_strings_and_their_selectors_are_the_proposal_laws() {
    let own: Vec<(&str, String)> = lit::STRUCTURAL.iter().map(|s| (*s, encode(&keccak256(s.as_bytes())[..4]))).collect();
    let want: Vec<(&str, String)> = SELECTORS.iter().map(|(s, x)| (*s, x.to_string())).collect();
    assert_eq!(own, want, "victim: a holder whose company changes its rules without the majority the law asks");
}

#[test]
fn the_type_strings_hash_as_the_contracts_do() {
    for (whole, own, want) in [
        (law::ENCODED_HOLDER, lit::TYPE_HOLDER, "0x63a0e9644efc74fda9f4e3c39478afddfd8194d8bcd3bafddeeb8c46bf1b4fa5"),
        (law::ENCODED_FOUNDING, lit::TYPE_FOUNDING, "0x0477fd7c63ad757a284cf18dca838428c16f652990b69ab3c255267c3123c98d"),
        (law::ENCODED_CALL, lit::TYPE_CALL, "0x9085b19ea56248c94d86174b3784cfaaa8673d1041d6441f61ff52752dac8483"),
        (law::ENCODED_ISSUE, lit::TYPE_ISSUE, "0xe1c7584ebcb6082fd31116f0c5654993d400c8ac8843a01c2269f361775dfc22"),
        (law::ENCODED_PROPOSAL, lit::TYPE_PROPOSAL, "0x89e720573b0f2a1754e4aa8a7348e1582006d88a0f93758622fa98f968e90277"),
        (lit::TYPE_RECEIPT, lit::TYPE_RECEIPT, "0xa7fb18fad2b7062620afc609071aed6c6250292b18b538007074a73f1b10008f"),
        (lit::TYPE_RECEIPT_DOMAIN, lit::TYPE_RECEIPT_DOMAIN, "0xb03948446334eb9b2196d5eb166f69b9d49403eb4a12f36de8d3f9f3cb8e15c3"),
    ] {
        assert_eq!(encode(&keccak256(whole.as_bytes())), want, "{own}");
        assert!(whole.starts_with(own) && own.matches('(').count() == 1);
    }
    let flat = |s: &str| s.split_whitespace().collect::<Vec<_>>().join(" ");
    assert!(flat(&base("docs/chelek-charter-v1.md")).contains(law::ENCODED_FOUNDING) && flat(&base("docs/chelek-proposal-v1.md")).contains(law::ENCODED_PROPOSAL), "the laws write the same strings");
}

#[test]
fn the_salts_the_documents_and_the_receipts_domain_are_written_in_the_base() {
    assert_eq!(lit::DEPLOY_SALTS, ["chelek/1", "chelek/1/wallet", "chelek/1/ledger", "chelek/1/book", "chelek/1/clock", "chelek/1/copies"]);
    assert_eq!((lit::DOC_CHARTER, lit::DOC_PROPOSAL), ("chelek.charter/1", "chelek.proposal/1"));
    assert_eq!((lit::DOMAIN_NAME, lit::DOMAIN_VERSION), ("chelek.book", "1"));
    let domain = [keccak256(lit::TYPE_RECEIPT_DOMAIN.as_bytes()), keccak256(lit::DOMAIN_NAME.as_bytes()), keccak256(lit::DOMAIN_VERSION.as_bytes())].concat();
    assert_eq!(encode(&keccak256(&domain)), "0x267b1d94b880b74a240122001f7037c0e493d26926044085fa61d952d30173d9");
    assert_eq!((law::SIGNERS_MAX, law::SALE_BIDS_MAX), (8, 32));
}

