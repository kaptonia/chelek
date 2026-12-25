use chelek_seal::envelope::{self as env, Doc, Expect, Ident, Owner};

fn d() -> [u8; 32] {
    std::array::from_fn(|i| i as u8)
}

fn nonce() -> [u8; env::NONCE] {
    std::array::from_fn(|i| 0x40 + i as u8)
}

const HOME: &str = "0123456789abcdef0123456789abcdef";

fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{x:02x}")).collect()
}

fn vectors() -> Vec<(Ident, &'static [u8], &'static str, &'static str)> {
    vec![
        (Ident { owner: Owner::Machine, doc: Doc::GlobalSettings, logical: "settings.json".into() }, br#"{"language":"zh"}"#, DIGEST_GLOBAL, ENVELOPE_GLOBAL),
        (Ident { owner: Owner::Home(HOME.into()), doc: Doc::IdentitySettings, logical: "identity.json".into() }, br#"{"entries":[]}"#, DIGEST_IDENTITY, ENVELOPE_IDENTITY),
        (Ident { owner: Owner::Home(HOME.into()), doc: Doc::Company, logical: "companies/c1/record.json".into() }, br#"{"id":"c1"}"#, DIGEST_COMPANY, ENVELOPE_COMPANY),
    ]
}

const DIGEST_GLOBAL: &str = "2def62199efcdb54c0bbad94f99a1406";
const ENVELOPE_GLOBAL: &str = "6368656c656b2d6c6f63616c2f320a021c6368656c656b2f6c6f63616c2f676c6f62616c2d73657474696e677300012def62199efcdb54c0bbad94f99a1406404142434445464748494a4b4c4d4e4f5051525354555657d43e6811b3881078eaf48acdcae811fbfcdddeea792a3cf411139124676356f1719c205477e8ec3282ee00c197e71d09decc1d4f2d44e32167";
const DIGEST_IDENTITY: &str = "df5eed13093181b50b13ccd0111e7a74";
const ENVELOPE_IDENTITY: &str = "6368656c656b2d6c6f63616c2f320a021e6368656c656b2f6c6f63616c2f6964656e746974792d73657474696e67730001df5eed13093181b50b13ccd0111e7a74404142434445464748494a4b4c4d4e4f5051525354555657d41c6d1fbd854326bec6b48a9aaa52aaabdbcfa7773c35aa5b03ce713c3214a82f98600d31f7e210f2db902964aeb385e245179b00ebcfbed3927c867ad73f766070a50f3fc3ca993633af0f8c8effb7fe8f600a";
const DIGEST_COMPANY: &str = "df5eed13093181b5f50cd56ed03a684d";
const ENVELOPE_COMPANY: &str = "6368656c656b2d6c6f63616c2f320a02146368656c656b2f6c6f63616c2f636f6d70616e790001df5eed13093181b5f50cd56ed03a684d404142434445464748494a4b4c4d4e4f5051525354555657d41c6d1fbd854326bec6b48a9aaa52aaabdbcfa7773c35aa5b03ce713c3214a82f98600d31f7e210e7d19b217abbb498fe18528b5eaac6f9d5937a903dd83f3b3450da1b70917feae63292820e4e1cd11c541c529064fe1c5d35fc32";

#[test]
fn the_vectors_are_the_envelopes_this_version_writes_and_reads() {
    for (id, plain, digest, envelope) in vectors() {
        let got = env::envelope(&d(), &id, &nonce(), plain).expect("sealed");
        assert_eq!(hex(&id.digest_keyed(&d())), digest, "{}", id.doc.tag());
        assert_eq!(hex(&got), envelope, "{}", id.doc.tag());
        let ex = Expect { owner: Some(id.owner.clone()), doc: id.doc, rel: None };
        assert_eq!(env::unseal(&d(), &ex, &got, "t", None).expect("opens"), plain);
    }
}

fn why(bytes: &[u8], ex: &Expect, key: &[u8; 32]) -> String {
    let t = env::unseal(key, ex, bytes, "t", None).expect_err("refused");
    t.tail.split(' ').next().unwrap_or_default().to_string()
}

fn global() -> (Ident, Vec<u8>, Expect) {
    let id = Ident { owner: Owner::Machine, doc: Doc::GlobalSettings, logical: "settings.json".into() };
    let bytes = env::envelope(&d(), &id, &nonce(), br#"{"language":"zh"}"#).expect("sealed");
    let ex = Expect { owner: Some(Owner::Machine), doc: Doc::GlobalSettings, rel: None };
    (id, bytes, ex)
}

#[test]
fn an_earlier_envelope_is_refused_whole_as_not_sealed() {
    let (_, bytes, ex) = global();
    let mut first = env::MAGIC.to_vec();
    first.extend_from_slice(&bytes[env::MAGIC_V2.len()..]);
    assert_eq!(why(&first, &ex, &d()), "not-sealed");
    let mut unkeyed = bytes.clone();
    unkeyed[env::MAGIC_V2.len()] = 1;
    assert_eq!(why(&unkeyed, &ex, &d()), "not-sealed");
    assert_eq!(why(br#"{"language":"zh"}"#, &ex, &d()), "not-sealed");
    let mut later = bytes;
    later[env::MAGIC_V2.len()] = env::ALG_KEYED + 1;
    assert_eq!(why(&later, &ex, &d()), "newer-version");
}

#[test]
fn each_way_a_file_does_not_read_has_its_reason() {
    let (_, bytes, ex) = global();
    assert_eq!(why(&bytes[..env::MAGIC_V2.len() + 5], &ex, &d()), "truncated", "the head cut short");
    assert_eq!(why(&bytes, &Expect { doc: Doc::IdentitySettings, ..ex.clone() }, &d()), "other-kind");
    let home = Expect { owner: Some(Owner::Home(HOME.into())), ..ex.clone() };
    assert_eq!(why(&bytes, &home, &d()), "swapped");
    let other: [u8; 32] = std::array::from_fn(|i| 0x80 + i as u8);
    assert_eq!(why(&bytes, &ex, &other), "unopenable", "another key does not open it");
    let mut altered = bytes.clone();
    let last = altered.len() - 1;
    altered[last] ^= 1;
    assert_eq!(why(&altered, &ex, &d()), "unopenable");
}
