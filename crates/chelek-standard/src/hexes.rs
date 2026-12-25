use crate::fault::{Fault, R};

fn hex20(s: &str) -> R<[u8; 20]> {
    let b = s.strip_prefix("0x").unwrap_or(s);
    if b.len() != 40 || !b.bytes().all(|c| c.is_ascii_hexdigit()) {
        return Err(Fault::Form(format!("要 0x 加四十位十六进制,给的是 {s:?}")));
    }
    let mut out = [0u8; 20];
    for (i, p) in b.as_bytes().chunks(2).enumerate() {
        let v = |c: u8| (c as char).to_digit(16).unwrap_or(0) as u8;
        out[i] = (v(p[0]) << 4) | v(p[1]);
    }
    Ok(out)
}

pub fn bytes_of(what: &str, s: &str) -> R<Vec<u8>> {
    let b = s.strip_prefix("0x").unwrap_or(s);
    if b.len() % 2 != 0 || !b.bytes().all(|c| c.is_ascii_hexdigit()) {
        return Err(Fault::Form(format!("{what} 要是 0x 加偶数位十六进制,给的是 {s:?}")));
    }
    let mut out = Vec::with_capacity(b.len() / 2);
    for p in b.as_bytes().chunks(2) {
        let v = |c: u8| (c as char).to_digit(16).unwrap_or(0) as u8;
        out.push((v(p[0]) << 4) | v(p[1]));
    }
    Ok(out)
}

pub fn hex_of(b: &[u8]) -> String {
    const D: &[u8; 16] = b"0123456789abcdef";
    let mut s = String::with_capacity(2 + b.len() * 2);
    s.push_str("0x");
    for x in b {
        s.push(D[(x >> 4) as usize] as char);
        s.push(D[(x & 15) as usize] as char);
    }
    s
}

pub fn b32_of(what: &str, s: &str) -> R<[u8; 32]> {
    let v = bytes_of(what, s)?;
    if v.len() != 32 {
        return Err(Fault::Form(format!("{what} 要恰三十二字节,给的是 {} 字节", v.len())));
    }
    Ok(v.try_into().expect("三十二字节"))
}

pub fn addr_norm(what: &str, s: &str) -> R<String> {
    let b = s.strip_prefix("0x").unwrap_or(s);
    if b.len() != 40 || !b.bytes().all(|c| c.is_ascii_hexdigit()) {
        return Err(Fault::Form(format!("{what} 要 0x 加四十位十六进制,给的是 {s:?}")));
    }
    Ok(format!("0x{}", b.to_ascii_lowercase()))
}

pub fn addr_of(what: &str, s: &str) -> R<[u8; 20]> {
    hex20(s).map_err(|_| Fault::Form(format!("{what} 要 0x 加四十位十六进制,给的是 {s:?}")))
}

