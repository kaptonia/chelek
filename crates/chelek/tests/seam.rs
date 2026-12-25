use chelek::cryptox::{address_of_privkey, sign_digest, N};
use chelek::hexfmt::encode;
use chelek::json::Value;
use chelek::seam::{accept, keccak256, recover, sha256, write};

#[test]
fn the_two_hashes_are_the_published_ones() {
    assert_eq!(encode(&sha256(b"")), "0xe3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");
    assert_eq!(encode(&keccak256(b"")), "0xc5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470");
    assert_eq!(encode(&keccak256(b"transfer(address,uint256)")[..4]), "0xa9059cbb");
}

#[test]
fn members_are_written_in_the_order_of_their_keys_whatever_order_they_came_in() {
    let v = Value::Obj(vec![("b".into(), Value::Int(1)), ("a_md".into(), Value::Str("\u{1}\n/\u{7f}é".into()))]);
    let bytes = write(&v);
    assert_eq!(bytes, "{\"a_md\":\"\\u0001\\n/\u{7f}é\",\"b\":1}".as_bytes());
    assert_eq!(accept(&bytes).map(|v| write(&v)), Ok(bytes));
}

fn signed() -> ([u8; 32], [u8; 65], [u8; 20]) {
    let (key, digest) = ([7u8; 32], keccak256(b"received"));
    let (r, s, v) = sign_digest(&key, &digest).expect("signs");
    let mut sig = [0u8; 65];
    sig[..32].copy_from_slice(&r);
    sig[32..64].copy_from_slice(&s);
    sig[64] = v;
    (digest, sig, address_of_privkey(&key).expect("an address"))
}

fn minus(n: [u8; 32], s: &[u8]) -> [u8; 32] {
    let mut out = [0u8; 32];
    let mut borrow = 0i32;
    for i in (0..32).rev() {
        let d = i32::from(n[i]) - i32::from(s[i]) - borrow;
        borrow = i32::from(d < 0);
        out[i] = d.rem_euclid(256) as u8;
    }
    out
}

#[test]
fn a_signature_is_read_back_to_the_one_who_made_it_in_the_one_form_the_contracts_take() {
    let (digest, sig, signer) = signed();
    assert_eq!(recover(&digest, &sig), Some(signer));
    let with = |at: std::ops::Range<usize>, bytes: &[u8]| {
        let mut s = sig;
        s[at].copy_from_slice(bytes);
        recover(&digest, &s)
    };
    let other = if sig[64] == 27 { 28 } else { 27 };
    assert_ne!(with(64..65, &[other]), Some(signer));
    for v in [0, 1, 26, 29, 255] {
        assert_eq!(with(64..65, &[v]), None, "victim: a buyer whose receipt this program calls signed and the contract refuses: v {v}");
    }
    let mut high = sig;
    high[32..64].copy_from_slice(&minus(N, &sig[32..64]));
    high[64] = other;
    assert_eq!(recover(&digest, &high), None, "the same signature with s in the upper half");
    for (at, what) in [(0..32, "r"), (32..64, "s")] {
        assert_eq!((with(at.clone(), &[0; 32]), with(at.clone(), &N), with(at, &[0xff; 32])), (None, None, None), "{what} outside the curve's range");
    }
}
