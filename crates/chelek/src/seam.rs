use crate::json::Value;
use crate::tokens::CanonToken;

pub fn accept(bytes: &[u8]) -> Result<Value, CanonToken> {
    crate::json::accept(bytes)
}

pub fn write(value: &Value) -> Vec<u8> {
    match value {
        _ => crate::json::canon_bytes(value),
    }
}

pub fn sha256(bytes: &[u8]) -> [u8; 32] {
    crate::cryptox::sha256(bytes)
}

pub fn keccak256(bytes: &[u8]) -> [u8; 32] {
    crate::cryptox::keccak256(bytes)
}

pub fn recover(digest: &[u8; 32], sig: &[u8; 65]) -> Option<[u8; 20]> {
    let (mut r, mut s) = ([0u8; 32], [0u8; 32]);
    r.copy_from_slice(&sig[..32]);
    s.copy_from_slice(&sig[32..64]);
    let ruled = crate::cryptox::in_range(&r) && crate::cryptox::in_range(&s) && crate::cryptox::is_low_s(&s);
    match sig[64] {
        v @ (27 | 28) if ruled => crate::cryptox::recover_address(digest, &r, &s, v - 27),
        _ => None,
    }
}

#[cfg(test)]
fn the_other_half(s: &[u8; 32]) -> [u8; 32] {
    let mut out = crate::cryptox::N;
    let mut under = 0;
    for i in (0..32).rev() {
        let d = i16::from(out[i]) - i16::from(s[i]) - under;
        under = i16::from(d < 0);
        out[i] = d.rem_euclid(256) as u8;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn one_signature_has_two_writings_and_one_is_read() {
        let digest = [7; 32];
        let (r, s, v) = crate::cryptox::sign_digest(&[9; 32], &digest).expect("signed");
        let high = the_other_half(&s);
        assert_eq!((the_other_half(&high), crate::cryptox::is_low_s(&s), crate::cryptox::is_low_s(&high)), (s, true, false));
        let whole = |s: &[u8; 32], v: u8| -> [u8; 65] { [&r[..], s, &[v]].concat().try_into().expect("65 bytes") };
        assert_eq!((recover(&digest, &whole(&s, v)), recover(&digest, &whole(&high, 55 - v))), (crate::cryptox::address_of_privkey(&[9; 32]), None), "victim: one whose receipt a stranger writes another way and shows again");
    }
}
