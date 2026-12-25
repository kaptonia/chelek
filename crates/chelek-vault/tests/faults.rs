use std::collections::HashSet;

use chelek_vault::fault::Known;
use chelek_vault::vfault::Fault;

#[test]
fn every_refusal_has_a_word_of_its_own_and_is_read_back_by_it() {
    let mut words = HashSet::new();
    for k in Known::ALL {
        assert!(words.insert(k.as_str()), "victim: one told to change the clock when the wrong thing is a passcode, two refusals under one word: {}", k.as_str());
        assert_eq!(Known::of_str(k.as_str()), Some(k));
    }
    assert_eq!(words.len(), 203);
}

#[test]
fn what_the_vault_refuses_keeps_its_word_when_it_is_said_by_the_app() {
    let s = String::new;
    let all = [
        Fault::Rule(chelek_vault::seam::RULE_RUN),
        Fault::WrongPasscode { wrong: 1, max: 5 },
        Fault::Dead { wrong: 5 },
        Fault::Locked,
        Fault::Mnemonic(s()),
        Fault::Sealed,
        Fault::Vault(s()),
        Fault::KdfBound(s()),
        Fault::Path(s()),
        Fault::Store(s()),
        Fault::KeyFileBroken(s()),
        Fault::Exists(s()),
        Fault::NoIdentity(s()),
        Fault::Address(s()),
        Fault::NotBackup(s()),
        Fault::BackupPassword,
        Fault::BackupVersion(s()),
        Fault::KeystoreParams(s()),
        Fault::PasswordLong(s()),
        Fault::BackupNotLanded(s()),
        Fault::KdfFloor(s()),
        Fault::BackupShape(s()),
    ];
    let lost: Vec<&str> = all.into_iter().filter_map(|f| { let n = f.name(); chelek_vault::fault::Fault::from(f).which().is_none().then_some(n) }).collect();
    assert_eq!(lost, Vec::<&str>::new(), "victim: one whose wrong passcode is said as an unknown error");
}
