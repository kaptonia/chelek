use chelek_store::record::Kind;
use chelek_vault::accounts::{self, add, Cut};
use chelek_vault::fault::{Fault as F, Known};
use chelek_vault::key::{self, Address};
use chelek_vault::office::{ChainSays, Seen};
use chelek_vault::roles::Role;
use chelek_vault::testing::{fresh, one, open, NOW, PIN, WORDS};
use chelek_vault::vault::{self, Recovery, Source};
use chelek_vault::{pens, records, restore, store};

const OTHER: &str = "0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d";
const NEWER: &str = "letter advice cage absurd amount doctor acoustic avoid letter advice cage above";
const PIN2: &str = "71639482";
const FILE_PASS: &str = "file-pass-8";

fn secret(hex: &str) -> key::Secret {
    key::from_hex(hex).expect("a public test key")
}

fn first_of(phrase: &str) -> Address {
    chelek_vault::identity::from_words(phrase).expect("a public phrase").address(Role::Person).expect("a key")
}

fn listed(data: &str) -> Vec<(String, bool)> {
    open(data).vault().expect("the book").identities.into_iter().map(|i| (i.address, i.primary)).collect()
}

#[test]
fn words_that_are_an_identity_here_make_no_new_first_one_and_nothing_moves() {
    let data = fresh();
    one(&data);
    let mut s = open(&data);
    let x = add(&s, "x", true, Source::Key(&secret(OTHER)), &[]).expect("a second").address;
    accounts::switch(&data, &x).expect("switched");
    let (before, was) = (listed(&data), chelek_vault::register::read().expect("read"));
    let root = secret(OTHER).address().expect("its address");
    let says = [ChainSays { chain: 10, seen: Seen::Both { root, current: first_of(NEWER) } }];
    let no = accounts::new_primary(&mut s, "", false, Some(NEWER), PIN, &says).map(|a| a.id).expect_err("already here");
    assert_eq!(no.name(), "E_V_EXISTS", "{no:?}");
    assert_eq!((listed(&data), chelek_vault::register::read().expect("read")), (before, was), "victim: one whose key, held nowhere else, went with a new first identity that could not be made");
    assert_eq!(restore::show_key(&open(&data), PIN, &x).expect("still here"), OTHER);
    assert_eq!(accounts::new_primary(&mut s, "", false, Some(WORDS), PIN, &[]).map(|a| a.id).expect_err("the first one's own").name(), "E_V_EXISTS");
    let made = accounts::new_primary(&mut s, "新", true, Some(NEWER), PIN, &[]).expect("words nobody here has");
    assert_eq!((made.address.clone(), listed(&data).iter().filter(|(_, p)| *p).count(), listed(&data).len()), (first_of(NEWER).hex(), 1, 3));
}

fn cut_at(at: Cut) -> impl FnMut(Cut) -> Result<(), F> {
    move |c| if c == at { Err(F::unknown("cut")) } else { Ok(()) }
}

#[test]
fn a_key_that_was_changed_opens_nothing_from_the_first_step_of_the_change_on() {
    for words in [false, true] {
        for at in [Cut::Sealed, Cut::Listed] {
            let data = fresh();
            let me = one(&data);
            let s = open(&data);
            let (_, old) = restore::key_file(&s, PIN, &me, FILE_PASS, FILE_PASS).expect("the one in office");
            let (next, phrase) = if words { accounts::next_words(&s, &me).expect("new words") } else { (accounts::next_key(&s, &me, &[]).expect("the next").0, WORDS.to_string()) };
            assert!(accounts::hand_over_with(&data, &me, &mut cut_at(at)).is_err(), "{words} {at:?}");
            drop(s);
            vault::lock_now();
            let by = |bytes: &[u8]| vault::recover(&data, Recovery::KeyFile { bytes, file_passcode: FILE_PASS }, PIN2, PIN2);
            assert!(by(&old).is_err(), "{words} {at:?}: victim: one who changed a leaked key, and whose power went a moment too soon");
            if words {
                assert!(vault::recover(&data, Recovery::Words(WORDS), PIN2, PIN2).is_err(), "{at:?}: nor do the old words");
            }
            let s = open(&data);
            if at == Cut::Sealed {
                accounts::hand_over(&data, &me).expect("asked again");
            }
            assert_eq!(accounts::who(&data).expect("in office"), next, "{words} {at:?}");
            assert_eq!(restore::show_words(&s, PIN, &next).expect("its words"), phrase, "{words} {at:?}: made whole when it is opened again");
            let (_, now) = restore::key_file(&s, PIN, &next, FILE_PASS, FILE_PASS).expect("the one in office now");
            drop(s);
            vault::lock_now();
            by(&now).expect("the key in office opens it");
            vault::recover(&data, Recovery::Words(&phrase), PIN, PIN).expect("and so do its words");
        }
    }
}

#[test]
fn a_change_of_key_under_way_is_not_replaced_by_one_of_the_other_kind() {
    let data = fresh();
    let me = one(&data);
    let s = open(&data);
    let (next, _) = accounts::next_key(&s, &me, &[]).expect("the next");
    assert_eq!(accounts::next_words(&s, &me).map(|_| ()).expect_err("one is under way").name(), "E_V_PRECHECK", "victim: one whose chain knows a key this computer no longer means to use");
    accounts::hand_over(&data, &me).expect("in office");
    assert_eq!(accounts::who(&data).expect("in office"), next);

    let (told, phrase) = accounts::next_words(&s, &next).expect("new words");
    assert_eq!(accounts::next_key(&s, &next, &[]).map(|_| ()).expect_err("one is under way").name(), "E_V_PRECHECK");
    chelek_vault::accounts::settle_all().expect("what another process does when it opens the book");
    accounts::hand_over(&data, &next).expect("in office");
    assert_eq!((accounts::who(&data).expect("in office"), restore::show_words(&s, PIN, &told).expect("its words")), (told.clone(), phrase), "victim: one whose new words are gone from the only computer that made them");
}

#[test]
fn a_data_folder_that_is_not_where_it_was_is_said_to_be_missing_and_none_is_made_in_its_place() {
    for unplugged in [false, true] {
        let data = fresh();
        let me = one(&data);
        let s = open(&data);
        let second = add(&s, "second", true, Source::Words(NEWER), &[]).expect("a second");
        let up = std::env::temp_dir().join(format!("chelek-disk-{unplugged}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&up);
        let there = up.join("chelek-data");
        chelek_vault::moving::move_home(&me, &there.display().to_string(), "test", NOW).expect("moved");
        store::open_write(&data, &me, "test", NOW).expect("written there").put(Kind::Company, "10-ab", &[("name".into(), "海报".into())], &[], NOW).expect("kept");
        let (from, away) = if unplugged { (up.clone(), up.with_extension("unplugged")) } else { (there.clone(), there.with_file_name("renamed")) };
        let _ = std::fs::remove_dir_all(&away);
        std::fs::rename(&from, &away).expect("gone from there");
        let gone = |f: &F| assert_eq!(f.which(), Some(Known::HomeUnreachable), "{unplugged}: {f:?}");
        let said = |f: chelek_store::fault::Fault, what: &str| assert!(f.detail().contains("HOME_UNREACHABLE"), "{unplugged} {what}: {f:?}");
        said(store::open_read(&data, &me).map(|_| ()).expect_err("victim: one who renamed a folder and is shown that he has no company"), "read");
        said(store::open_write(&data, &me, "test", NOW).map(|_| ()).expect_err("nothing to write into"), "write");
        said(store::endpoints(&data, &me, 10).map(|_| ()).expect_err("its nodes"), "nodes");
        said(store::change_identity(&data, &me, |_| {}).map(|_| ()).expect_err("its settings"), "settings");
        gone(&pens::shelf(&me).map(|_| ()).expect_err("its sends"));
        gone(&pens::take(&there, "test", NOW).map(|_| ()).expect_err("no pen"));
        gone(&chelek_vault::backup::export(&up.with_extension("backup"), "backup-pass", NOW).map(|_| ()).expect_err("victim: one whose backup holds none of what was in it"));
        gone(&chelek_vault::rekey::set_primary(&second.id, PIN).expect_err("not sealed anew without it"));
        assert!(!there.exists(), "{unplugged}: victim: one who writes on into an empty folder that took the place of his own");
        std::fs::rename(&away, &from).expect("back");
        assert_eq!(store::open_read(&data, &me).expect("read again").list(Kind::Company.home()).expect("listed").len(), 1);
        assert!(records::home_of(&me).is_ok());
        drop(s);
        let _ = std::fs::remove_dir_all(&up);
    }
}
