use crate::vfault::{Fault, R};
use crate::seam;

pub fn split(text: &str) -> Vec<String> {
    text.split_whitespace().map(|w| w.to_ascii_lowercase()).collect()
}

pub fn strangers<S: AsRef<str>>(cells: &[S]) -> Vec<bool> {
    cells.iter().map(|c| stranger(c.as_ref().trim())).collect()
}

fn stranger(w: &str) -> bool {
    !w.is_empty() && bip39::Language::English.find_word(&w.to_ascii_lowercase()).is_none()
}

pub fn filled(text: &str) -> bool {
    text.split_whitespace().count() == seam::WORDS
}

pub fn fresh() -> R<String> {
    let mut e = [0u8; crate::family::ENTROPY_BYTES];
    crate::key::fill_random(&mut e)?;
    let p = crate::cryptx::phrase_of(&e);
    chelek_os::wipe(&mut e);
    Ok(p)
}

pub fn entropy(phrase: &str) -> R<[u8; crate::family::ENTROPY_BYTES]> {
    crate::cryptx::entropy_of(phrase).map_err(|e| Fault::Mnemonic(match e {
        crate::cryptx::PhraseTrouble::WordCount(n) => format!("word-count {n}"),
        crate::cryptx::PhraseTrouble::NotAPhrase => "not-a-phrase".into(),
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    const GOOD: &str = "test test test test test test test test test test test junk";

    #[test]
    fn pasting_one_blob_splits_into_words() {
        assert_eq!(split("  Alpha\tBETA\n gamma ").len(), 3);
        assert_eq!(split("Alpha BETA")[0], "alpha", "一律转小写");
        assert!(filled(GOOD));
        assert!(!filled("test test test"));
    }

    #[test]
    fn the_wordlist_and_the_checksum_are_both_asked() {
        assert!(entropy(GOOD).is_ok());
        let e = entropy(&GOOD.replacen("junk", "zzzzz", 1)).unwrap_err();
        assert_eq!(e.name(), "E_VAULT_MNEMONIC");
        assert!(entropy(&GOOD.replacen("junk", "zoo", 1)).is_err(), "校验和不对也要拒");
    }

    #[test]
    fn a_fresh_phrase_reads_back() {
        let p = fresh().unwrap();
        assert_eq!(split(&p).len(), seam::WORDS);
        assert_eq!(entropy(&p).unwrap().len(), 16);
    }
}

pub fn verify<S: AsRef<str>>(phrase: &str, at: &[usize], given: &[S]) -> R<()> {
    let w: Vec<&str> = phrase.split_whitespace().collect();
    if w.len() != seam::WORDS {
        return Err(Fault::Mnemonic(format!("要恰 {} 个词", seam::WORDS)));
    }
    if at.len() != given.len() {
        return Err(Fault::Mnemonic("问了几位就要答几位".into()));
    }
    for (i, g) in at.iter().zip(given.iter()) {
        let want = w.get(*i).ok_or_else(|| Fault::Mnemonic(format!("第 {} 个词不在", i + 1)))?;
        if !g.as_ref().trim().eq_ignore_ascii_case(want) {
            return Err(Fault::Mnemonic(format!("第 {} 个词对不上", i + 1)));
        }
    }
    Ok(())
}

#[cfg(test)]
mod challenge_tests {

    #[test]
    fn a_word_not_in_the_list_is_marked_and_empty_cells_are_not() {
        let cells: Vec<String> = ["abandon", "abandn", "", "Zoo", "xyzzy"].map(String::from).to_vec();
        assert_eq!(super::strangers(&cells), vec![false, true, false, false, true]);
        let lent: Vec<&str> = vec!["ABANDON", " zoo ", "abandonabandon", "ábandon", "abandon about"];
        assert_eq!(super::strangers(&lent), vec![false, false, true, true, true], "borrowed text, any case, longer or not ASCII");
        for _ in 0..40 {
            let p = super::fresh().unwrap();
            let ws: Vec<&str> = p.split_whitespace().collect();
            assert!(super::strangers(&ws).iter().all(|b| !b), "{p}");
        }
    }

    use super::*;

    const GOOD: &str = "test test test test test test test test test test test junk";

    #[test]
    fn the_right_words_pass_and_a_wrong_one_says_which_place() {
        let at = [0usize, 5, 11];
        let w: Vec<String> = split(GOOD);
        let right: Vec<String> = at.iter().map(|i| w[*i].clone()).collect();
        assert!(verify(GOOD, &at, &right).is_ok());

        let loose: Vec<String> = at.iter().map(|i| format!("  {}  ", w[*i].to_uppercase())).collect();
        assert!(verify(GOOD, &at, &loose).is_ok());

        let mut bad = right.clone();
        bad[1] = "zoo".into();
        let e = verify(GOOD, &at, &bad).unwrap_err();
        assert_eq!(e.name(), "E_VAULT_MNEMONIC");
        assert!(e.detail().contains("助记词"), "{}", e.detail());
    }

    #[test]
    fn asking_three_and_answering_two_is_refused() {
        assert!(verify(GOOD, &[0, 5, 11], &["test".to_string(), "test".to_string()]).is_err());
    }
}
