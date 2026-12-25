use crate::key::Secret;
use crate::vfault::{Fault, R};

pub fn path_of(generation: u32) -> R<String> {
    if generation > crate::family::GENERATION_LAST {
        return Err(Fault::Path(format!("代只到 {}:{}", crate::family::GENERATION_LAST, crate::family::path_text(generation))));
    }
    Ok(crate::family::path_text(generation))
}

pub fn generation_of(path: &str) -> R<u32> {
    let bad = |why: &str| Fault::Path(format!("{path}:{why}"));
    let parts: Vec<&str> = path.split('/').collect();
    let &["m", purpose, coin, project, generation, index] = parts.as_slice() else { return Err(bad("这一条路径不成形")) };
    let own = |n: u32| format!("{n}'");
    if project != own(crate::family::PROJECT) {
        return Err(bad(&format!("第三段不是 {},那一支不是本家的", own(crate::family::PROJECT))));
    }
    if purpose != own(crate::family::PURPOSE) || coin != own(crate::family::COIN) || index != crate::family::INDEX.to_string() {
        return Err(bad("不是派生表上的一行"));
    }
    let g: u32 = generation.parse().map_err(|_| bad("代不是一个数"))?;
    path_of(g).and_then(|p| if p == path { Ok(g) } else { Err(bad("代写得不正")) })
}

pub(crate) fn at(entropy: &[u8; crate::family::ENTROPY_BYTES], path: &str) -> R<Secret> {
    Ok(crate::key::derived(entropy, generation_of(path)?)?)
}

pub fn address(key: &[u8; 32]) -> R<String> {
    Secret::take(*key).and_then(|s| s.address()).map(|a| a.hex()).ok_or_else(|| Fault::Path("这三十二字节不是一枚 secp256k1 私钥".into()))
}

#[cfg(test)]
mod tests {
    use super::*;

    const PHRASE: &str = "legal winner thank year wave sausage worth useful legal winner thank yellow";

    fn entropy() -> [u8; crate::family::ENTROPY_BYTES] {
        crate::cryptx::entropy_of(PHRASE).expect("a public test phrase")
    }

    #[test]
    fn the_first_two_generations_of_a_public_phrase_are_the_keys_computed_elsewhere() {
        for (g, key) in [(0, "0x1688e94f27f4fef8323f6e5ccf851c2b2a84b5a22376635ff6496edb64b00e6e"), (1, "0xb6be3aa80db1ae71fc8d392906960f8cd45b6608103ae054877bcffb7a62cbfc")] {
            let want = crate::key::from_hex(key).and_then(|s| s.address()).expect("a key");
            assert_eq!(at(&entropy(), &path_of(g).expect("a path")).expect("derived").address(), Some(want), "generation {g}");
        }
    }

    #[test]
    fn only_this_products_rows_are_derived() {
        for no in ["m/44'/60'/0'/0/0", "m/44'/60'/1'/0/0", "m/44'/60'/2'/0/0", "m/44'/60'/4'/0/0", "m/44'/60'/0'/0/0/0", "m/44'/60'/3'/0/1", "m/44'/61'/3'/0/0", "m/44'/60'/3'/00/0", "m/44'/60'/3'/0'/0", "m/44'/60'/3'/65/0", "m/44'/60'/3'/4294967296/0", ""] {
            let e = generation_of(no).unwrap_err();
            assert_eq!(e.name(), "E_VAULT_PATH", "victim: one whose key of another product is used here without a word: {no}");
        }
        assert_eq!(generation_of("m/44'/60'/3'/64/0"), Ok(64));
        assert_eq!(path_of(65).unwrap_err().name(), "E_VAULT_PATH");
        assert!(crate::key::derived(&entropy(), 65).is_err_and(|f| f.which() == Some(crate::fault::Known::VaultPath)));
        assert!(crate::key::derived(&entropy(), crate::family::HARDENED).is_err(), "victim: one handed a key at a hardened place no words lead back to");
    }
}
