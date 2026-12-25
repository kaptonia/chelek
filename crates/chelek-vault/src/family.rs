pub const PURPOSE: u32 = 44;
pub const COIN: u32 = 60;
pub const PROJECT: u32 = 3;
pub const INDEX: u32 = 0;
pub const HARDENED: u32 = 0x8000_0000;
pub const WORDS: usize = 12;
pub const ENTROPY_BYTES: usize = 16;
pub const GENERATION_LAST: u32 = chelek_seal::identities::DERIVED_LAST;

pub fn path(generation: u32) -> Option<[u32; 5]> {
    (generation <= GENERATION_LAST).then_some([PURPOSE | HARDENED, COIN | HARDENED, PROJECT | HARDENED, generation, INDEX])
}

pub fn path_text(generation: u32) -> String {
    format!("m/{PURPOSE}'/{COIN}'/{PROJECT}'/{generation}/{INDEX}")
}

#[cfg(test)]
mod tests {
    #[test]
    fn the_seat_paths_are_this_products_rows() {
        let row = |r: &str| chelek_literals::registry::DERIVATION_PATHS.iter().find(|x| x.role == r).map(|x| x.path.to_string());
        assert_eq!(Some(super::path_text(0)), row("holder"));
        assert_eq!(Some(super::path_text(7).replace("/7/", "/g/")), row("holder-generation-g"));
    }

    #[test]
    fn a_generation_past_the_last_has_no_path() {
        assert_eq!(super::path(64).map(|p| (p[3], p[4])), Some((64, 0)));
        for g in [65, super::HARDENED - 1, super::HARDENED, u32::MAX] {
            assert_eq!(super::path(g), None, "victim: one whose key is made at a place no import looks for: {g}");
        }
    }
}
