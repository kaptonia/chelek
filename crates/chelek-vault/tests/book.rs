use chelek_chain::send::{Signer, Unsigned};
use chelek_rules::receipt::DealName;
use chelek_vault::accounts::{self, add};
use chelek_vault::enrol::Done;
use chelek_vault::key::{self, Address};
use chelek_vault::office::{ChainSays, Judged, Seen};
use chelek_vault::onboard::{first, Landing};
use chelek_vault::sign::Hand;
use chelek_vault::testing::{fresh, one, open, NOW, PIN, WORDS};
use chelek_vault::vault::{self, Recovery, Source};
use chelek_vault::vfault::Fault;
use chelek_vault::{keyset, restore};

const OTHER: &str = "0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d";
const THIRD: &str = "0x8b3a350cf5c34c9194ca85829a2df0ec3153be0318b5e2d3348e872092edffba";
const NEXT: &str = "0xb6be3aa80db1ae71fc8d392906960f8cd45b6608103ae054877bcffb7a62cbfc";
const PIN2: &str = "71639482";
const FILE_PASS: &str = "file-pass-8";

fn secret(hex: &str) -> key::Secret {
    key::from_hex(hex).expect("a public test key")
}

fn addr(hex: &str) -> Address {
    secret(hex).address().expect("its address")
}

fn at(data: &str, g: u32) -> Address {
    let s = open(data);
    Address::parse(&accounts::derived(&s, &accounts::who(data).expect("an identity"), g).expect("derived").0).expect("an address")
}

fn both(chain: u64, root: Address, current: Address) -> ChainSays {
    ChainSays { chain, seen: Seen::Both { root, current } }
}

fn nth(g: u32) -> Address {
    let words = chelek_vault::identity::from_words(WORDS).expect("the phrase");
    if g == 0 {
        return words.address(chelek_vault::roles::Role::Person).expect("a key");
    }
    let hex = match g {
        1 => NEXT,
        _ => panic!("no vector for {g}"),
    };
    addr(hex)
}

fn who(data: &str) -> String {
    accounts::who(data).expect("an identity")
}

#[test]
fn a_first_identity_may_be_new_words_words_a_private_key_or_a_key_file() {
    let data = fresh();
    let made = first(&data, "", Source::Fresh, PIN, &Landing::FACTORY, &[], NOW).expect("new words");
    let phrase = made.phrase.expect("shown once");
    assert_eq!(phrase.split(' ').count(), 12);
    assert_eq!(restore::show_words(&open(&data), PIN, &made.address).expect("again behind the passcode"), phrase);

    let data = fresh();
    let k = secret(OTHER);
    let made = first(&data, "", Source::Key(&k), PIN, &Landing::FACTORY, &[], NOW).expect("victim: one who brings the key of a holder they already are, turned away because it is not words");
    assert_eq!(made.address, addr(OTHER).hex());
    let s = open(&data);
    let (name, bytes) = restore::key_file(&s, PIN, &made.address, FILE_PASS, FILE_PASS).expect("a key file");
    assert!(name.contains(&made.address[2..]), "{name}");
    assert_eq!(restore::show_words(&s, PIN, &made.address).unwrap_err().name(), "NO_WORDS");
    assert_eq!(restore::show_key(&s, PIN, &made.address).expect("the key"), OTHER);
    drop(s);

    let data = fresh();
    let made = first(&data, "", Source::KeyFile { bytes: &bytes, file_passcode: FILE_PASS }, PIN, &Landing::FACTORY, &[], NOW).expect("a key file");
    assert_eq!(made.address, addr(OTHER).hex());
    vault::lock_now();
    vault::recover(&data, Recovery::KeyFile { bytes: &bytes, file_passcode: FILE_PASS }, PIN2, PIN2).expect("the key file opens the book again");
    let mut s = chelek_vault::session::Session::locked(&data);
    s.unlock(PIN2).expect("the new passcode");
}

#[test]
fn words_whose_key_was_changed_on_chain_come_in_at_the_generation_in_office() {
    let data = fresh();
    let says = [both(10, nth(0), nth(1)), both(1, nth(0), nth(1)), both(8453, nth(0), nth(0))];
    let made = first(&data, "", Source::Words(WORDS), PIN, &Landing::FACTORY, &says, NOW).expect("brought in");
    assert_eq!(made.address, nth(1).hex(), "victim: one restoring on a new computer, given the key they replaced a year ago and refused by every company");
    let row = &open(&data).vault().expect("the book").identities[0];
    assert_eq!((row.root.clone(), row.derived, row.former.len(), row.away, row.unchecked), (nth(0).hex(), Some(1), 0, false, false));
    let Judged::Found(f) = &made.landed.judged else { panic!("{:?}", made.landed.judged) };
    assert_eq!(f.behind, [(8453, nth(0))]);
    let s = open(&data);
    assert_eq!(keyset::mine(&s, &made.address).expect("its keys").keys(), [nth(1).hex(), nth(0).hex()]);
    let (_, now) = restore::key_file(&s, PIN, &nth(1).hex(), FILE_PASS, FILE_PASS).expect("the key in office");
    let (_, old) = restore::key_file(&s, PIN, &nth(0).hex(), FILE_PASS, FILE_PASS).expect("the one before");
    drop(s);
    vault::lock_now();
    let no = vault::recover(&data, Recovery::KeyFile { bytes: &old, file_passcode: FILE_PASS }, PIN2, PIN2).expect_err("the replaced key opens nothing");
    assert_eq!(no.name(), "E_VAULT_NO_IDENTITY", "victim: one whose old key leaked, and who changed it for that reason: {no:?}");
    vault::recover(&data, Recovery::KeyFile { bytes: &now, file_passcode: FILE_PASS }, PIN2, PIN2).expect("the key in office does");
    vault::recover(&data, Recovery::Words(WORDS), PIN, PIN).expect("and so do the words");
}

#[test]
fn the_same_words_again_bring_an_identity_up_to_date_and_say_here_already_only_when_nothing_moved() {
    let data = fresh();
    one(&data);
    let s = open(&data);
    let same = add(&s, "", false, Source::Words(WORDS), &[both(10, nth(0), nth(0))]).map(|_| ()).unwrap_err();
    assert_eq!(same.name(), "IDENTITY_EXISTS", "{same:?}");
    let up = add(&s, "", false, Source::Words(WORDS), &[both(10, nth(0), nth(1))]).expect("victim: one who changed their key on another computer, told they are here already while this one signs with the old key");
    assert_eq!((up.landed.done, up.address.clone(), up.id.clone()), (Done::Updated, nth(1).hex(), nth(0).hex()));
    assert_eq!(s.vault().expect("the book").identities.len(), 1);
    assert_eq!(add(&s, "", false, Source::Words(WORDS), &[both(10, nth(0), nth(1))]).map(|_| ()).unwrap_err().name(), "IDENTITY_EXISTS");
    let quiet = accounts::check(&data, &nth(1).hex(), &[ChainSays { chain: 10, seen: Seen::One }]).expect("checked");
    assert_eq!((quiet.1.done, quiet.0.office(chelek_vault::roles::Role::Person).map(|o| o.current)), (Done::Same, Some(nth(1).0)), "one place's word changes nothing");
    let (row, landed) = accounts::check(&data, &nth(1).hex(), &[both(10, nth(0), addr(THIRD))]).expect("checked");
    assert_eq!((landed.done, row.away(chelek_vault::roles::Role::Person)), (Done::Updated, true), "taken over by a key this computer does not hold");
}

#[test]
fn an_identity_whose_key_in_office_is_not_here_is_kept_and_signs_nothing_and_its_key_completes_it() {
    let data = fresh();
    let away = addr(OTHER);
    let made = first(&data, "", Source::Words(WORDS), PIN, &Landing::FACTORY, &[both(10, nth(0), away)], NOW).expect("victim: one who took new words elsewhere and types the old ones here, given no identity at all");
    assert_eq!(made.address, away.hex());
    let s = open(&data);
    let row = s.vault().expect("the book").identities[0].clone();
    assert_eq!((row.away, row.derived, row.root), (true, None, nth(0).hex()));
    for key in [away, nth(0)] {
        let no = Hand::of(&s, &key.hex()).map(|_| ()).unwrap_err();
        assert!(no.name() == "E_V_PRECHECK" && no.detail().contains("current"), "{no:?}");
    }
    assert_eq!(restore::key_file(&s, PIN, &away.hex(), FILE_PASS, FILE_PASS).unwrap_err().name(), "E_V_PRECHECK");
    let folder = std::env::temp_dir().join(format!("chelek-away-{}", std::process::id()));
    let out = chelek_vault::backup::export(&folder, "backup-pass", NOW).expect("victim: one whose whole backup fails because one key is on another computer");
    assert_eq!(out.summary.identities, 1);
    let _ = std::fs::remove_dir_all(&folder);
    let up = add(&s, "", false, Source::Key(&secret(OTHER)), &[]).expect("the key itself");
    assert_eq!((up.landed.done, up.address), (Done::Updated, away.hex()));
    let row = s.vault().expect("the book").identities[0].clone();
    assert_eq!((row.away, row.id, row.root), (false, nth(0).hex(), nth(0).hex()));
    assert_eq!(Hand::of(&s, &away.hex()).expect("signs now").address(), away.0);
}

#[test]
fn two_chains_that_name_two_other_roots_are_told_and_not_chosen_between() {
    let data = fresh();
    let says = [both(10, addr(OTHER), nth(0)), both(1, addr(THIRD), nth(0))];
    let made = first(&data, "", Source::Words(WORDS), PIN, &Landing::FACTORY, &says, NOW).expect("made all the same");
    assert_eq!(made.landed.judged, Judged::Split { one: (10, addr(OTHER)), other: (1, addr(THIRD)) });
    let row = open(&data).vault().expect("the book").identities[0].clone();
    assert_eq!((row.address, row.root, row.derived, row.unchecked), (nth(0).hex(), nth(0).hex(), Some(0), true));
}

#[test]
fn new_words_taking_over_an_older_root_keep_that_root() {
    let data = fresh();
    let made = first(&data, "", Source::Words(WORDS), PIN, &Landing::FACTORY, &[both(10, addr(OTHER), nth(0)), both(1, nth(0), nth(0))], NOW).expect("made");
    let row = open(&data).vault().expect("the book").identities[0].clone();
    assert_eq!((made.address, row.root, row.derived), (nth(0).hex(), addr(OTHER).hex(), Some(0)), "victim: one whose seats are held under the first key of all");
}

#[test]
fn the_next_key_is_the_next_generation_no_one_has_used_and_is_not_in_office_until_it_is_handed_over() {
    let data = fresh();
    let me = one(&data);
    let s = open(&data);
    let (next, g) = accounts::next_key(&s, &me, &[nth(1)]).expect("a key");
    assert_eq!(g, 2, "one already used on chain is passed over");
    assert_eq!(accounts::next_key(&s, &me, &[]).expect("the same one again"), (next.clone(), 2), "victim: one whose change was cut half way, and who gets a third key while the second is on chain");
    assert_eq!(who(&data), me);
    assert_eq!(accounts::remove(&s, &me).unwrap_err().name(), "E_V_PRECHECK", "not deleted half way through");
    assert_eq!(chelek_vault::backed::unbacked().expect("judged"), [nth(0).hex()]);
    let row = accounts::hand_over(&data, &me).expect("in office");
    let o = row.office(chelek_vault::roles::Role::Person).expect("an office");
    assert_eq!((Address(o.current).hex(), o.derived, o.next, row.keys.addr), (next.clone(), Some(2), None, nth(0)));
    assert_eq!(who(&data), next);
    let (_, old) = restore::key_file(&s, PIN, &nth(0).hex(), FILE_PASS, FILE_PASS).expect("still here to read what it received");
    drop(s);
    vault::lock_now();
    assert!(vault::recover(&data, Recovery::KeyFile { bytes: &old, file_passcode: FILE_PASS }, PIN2, PIN2).is_err(), "the seal was made anew");
}

#[test]
fn new_words_take_the_place_of_the_old_ones_only_once_their_key_is_in_office() {
    let data = fresh();
    let me = one(&data);
    let s = open(&data);
    let (next, phrase) = accounts::next_words(&s, &me).expect("new words");
    assert_eq!(accounts::next_words(&s, &me).expect("the same again"), (next.clone(), phrase.clone()));
    assert_eq!(restore::show_words(&s, PIN, &me).expect("the old ones"), WORDS);
    accounts::hand_over(&data, &me).expect("in office");
    assert_eq!(restore::show_words(&s, PIN, &next).expect("the new ones"), phrase, "victim: one who writes down words that open nothing they hold");
    let row = s.vault().expect("the book").identities[0].clone();
    assert_eq!((row.derived, row.root, row.address), (Some(0), nth(0).hex(), next.clone()), "generation 0 of the new words, under the first root");
    assert_eq!(Hand::of(&s, &nth(0).hex()).expect("the old key still signs what is its own").address(), nth(0).0);
    drop(s);
    vault::lock_now();
    assert!(vault::recover(&data, Recovery::Words(WORDS), PIN2, PIN2).is_err());
    vault::recover(&data, Recovery::Words(&phrase), PIN2, PIN2).expect("the new words open it");
}

#[test]
fn past_the_sixty_fourth_generation_there_is_a_named_no() {
    let data = fresh();
    let me = one(&data);
    let s = open(&data);
    let used: Vec<Address> = (1..=64).map(|g| Address::parse(&accounts::derived(&s, &me, g).expect("derived").0).expect("an address")).collect();
    assert_eq!(at(&data, 1), nth(1));
    let s = open(&data);
    let no = accounts::next_key(&s, &me, &used).unwrap_err();
    assert!(no.detail().contains("65"), "victim: one handed a key no words lead back to: {no:?}");
    assert_eq!(accounts::derived(&s, &me, 65).unwrap_err().name(), "E_VAULT_PATH");
}

#[test]
fn one_place_signs_three_things_and_each_is_the_keys_own() {
    let data = fresh();
    let me = one(&data);
    let s = open(&data);
    let hand = Hand::of(&s, &me).expect("the key in office");
    let u = Unsigned { chain_id: 10, nonce: 3, max_priority_fee: 1, max_fee: 9, gas: 21_000, to: [7; 20], value: 5, data: Vec::new() };
    let (raw, tx) = hand.sign(&u).expect("a transaction");
    assert_eq!(chelek::cryptox::keccak256(&raw), tx);
    assert_eq!(hand.from(), Some(nth(0).0));
    let deal = DealName::of(10, &[8; 20], 4);
    assert_eq!(deal.signed_by(&hand.receipt(&deal).expect("a receipt")), Some(nth(0).0));
    let c = hand.consent(&nth(0).0, "chelek-holder").expect("consent");
    assert_eq!((c.root, c.address, c.role.as_str()), (nth(0).0, nth(0).0, "chelek-holder"));
    assert_eq!(hand.consent(&nth(0).0, "someone else's role").map(|_| ()).unwrap_err().name(), "SIGN_FAILED");
    assert_eq!(Hand::of(&s, &addr(THIRD).hex()).map(|_| ()).unwrap_err().name(), "E_VAULT_NO_IDENTITY", "a key not on this computer's list");
    vault::lock_now();
    assert!(Hand::of(&s, &me).is_err(), "locked: nothing is signed");
}

#[test]
fn five_wrong_passcodes_lock_the_book_and_only_the_first_identity_opens_it() {
    let data = fresh();
    one(&data);
    let s = open(&data);
    let second = add(&s, "second", true, Source::Fresh, &[]).expect("a second");
    let phrase = second.phrase.expect("its words");
    drop(s);
    let mut left = Vec::new();
    for _ in 0..5 {
        let mut s = chelek_vault::session::Session::locked(&data);
        left.push(s.unlock("00000001").unwrap_err());
    }
    assert!(matches!(left[3], Fault::WrongPasscode { wrong: 4, max: 5 }), "{left:?}");
    assert!(matches!(left[4], Fault::Dead { .. }), "{left:?}");
    assert!(chelek_vault::session::Session::locked(&data).unlock(PIN).is_err(), "the right one too");
    assert!(vault::recover(&data, Recovery::Words(&phrase), PIN2, PIN2).is_err(), "another identity's words");
    vault::recover(&data, Recovery::Words(WORDS), PIN2, PIN2).expect("the first identity's");
}

#[test]
fn an_identity_is_switched_to_renamed_and_removed_with_nothing_left_of_the_other() {
    let data = fresh();
    let me = one(&data);
    let s = open(&data);
    let second = add(&s, "second", true, Source::Key(&secret(OTHER)), &[]).expect("a second");
    assert_eq!(who(&data), second.address);
    assert_eq!(accounts::switch(&data, &me).expect("switched"), me);
    accounts::rename(&s, &second.address, "二号").expect("renamed");
    assert_eq!(accounts::remove(&s, &second.address).unwrap_err().name(), "DELETE_UNBACKED", "not before it is written down");
    let at = std::env::temp_dir().join(format!("chelek-key-{}.json", std::process::id()));
    let _ = std::fs::remove_file(&at);
    restore::key_file_to(&s, PIN, &second.address, FILE_PASS, FILE_PASS, &at.display().to_string()).expect("written out");
    assert_eq!(accounts::remove(&s, &second.address).expect("removed"), Some(me));
    assert_eq!(s.vault().expect("the book").identities.len(), 1);
    let _ = std::fs::remove_file(&at);
}

const NEWER: &str = "letter advice cage absurd amount doctor acoustic avoid letter advice cage above";

fn first_of(phrase: &str) -> Address {
    chelek_vault::identity::from_words(phrase).expect("a public phrase").address(chelek_vault::roles::Role::Person).expect("a key")
}

fn backs_up(tag: &str) {
    let folder = std::env::temp_dir().join(format!("chelek-book-{tag}-{}", std::process::id()));
    chelek_vault::backup::export(&folder, "backup-pass", NOW).expect("victim: one whose whole backup fails after an identity is removed");
    let _ = std::fs::remove_dir_all(&folder);
}

fn keyed(data: &str) -> Vec<(String, String, Vec<String>, bool)> {
    open(data).vault().expect("the book").identities.into_iter().map(|i| (i.address, i.root, i.former, i.unchecked)).collect()
}

#[test]
fn an_identity_found_to_be_another_on_the_list_is_said_and_left_and_removing_it_keeps_the_others_key() {
    let data = fresh();
    one(&data);
    let s = open(&data);
    add(&s, "key", true, Source::Key(&secret(OTHER)), &[]).expect("a key brought in with no network");
    let before = keyed(&data);
    let s = open(&data);
    let (row, landed) = accounts::check(&data, &addr(OTHER).hex(), &[both(10, nth(0), addr(OTHER))]).expect("asked");
    assert_eq!(landed.done, Done::Twin(nth(0).hex()));
    assert!(row.office(chelek_vault::roles::Role::Person).is_some_and(|o| o.unchecked));
    let bare = |k: Vec<(String, String, Vec<String>, bool)>| k.into_iter().map(|(a, r, f, _)| (a, r, f)).collect::<Vec<_>>();
    assert_eq!(bare(keyed(&data)), bare(before), "nothing is joined of itself");
    let s = { drop(s); open(&data) };
    let at = std::env::temp_dir().join(format!("chelek-twin-{}.json", std::process::id()));
    let _ = std::fs::remove_file(&at);
    restore::key_file_to(&s, PIN, &addr(OTHER).hex(), FILE_PASS, FILE_PASS, &at.display().to_string()).expect("written out");
    accounts::remove(&s, &addr(OTHER).hex()).expect("removed");
    assert_eq!(Hand::of(&s, &nth(0).hex()).expect("victim: one whose first identity signs nothing any more").address(), nth(0).0);
    backs_up("root");
    let (row, landed) = accounts::check(&data, &nth(0).hex(), &[both(10, nth(0), addr(OTHER))]).expect("asked again");
    assert_eq!((landed.done, row.away(chelek_vault::roles::Role::Person)), (Done::Updated, true));
    let bytes = std::fs::read(&at).expect("the key file");
    add(&s, "", false, Source::KeyFile { bytes: &bytes, file_passcode: FILE_PASS }, &[]).expect("the key completes it");
    assert_eq!(Hand::of(&s, &addr(OTHER).hex()).expect("signs").address(), addr(OTHER).0);
    let _ = std::fs::remove_file(&at);
}

#[test]
fn a_key_of_the_same_words_on_its_own_row_is_told_from_either_side_and_taken_by_no_second_row() {
    let data = fresh();
    let me = one(&data);
    let s = open(&data);
    add(&s, "key", true, Source::Key(&secret(NEXT)), &[]).expect("its next key, brought in with no network");
    let says = [both(10, nth(0), nth(1))];
    let done = |who: &str| accounts::check(&data, who, &says).expect("asked").1.done;
    assert_eq!((done(&me), done(&nth(1).hex())), (Done::Twin(nth(1).hex()), Done::Twin(nth(0).hex())), "victim: one with two folders written under one key");
    let up = add(&s, "again", true, Source::Words(WORDS), &says).expect("answered");
    assert_eq!(up.landed.done, Done::Twin(nth(1).hex()));
    assert_eq!(keyed(&data).iter().map(|k| k.0.clone()).collect::<Vec<_>>(), [nth(0).hex(), nth(1).hex()]);
    let (next, g) = accounts::next_key(&s, &me, &[]).expect("a next key");
    assert_eq!(g, 2, "not the one another identity holds: {next}");
}

#[test]
fn an_old_private_key_brought_in_part_way_through_a_change_goes_with_the_old_ones() {
    let data = fresh();
    let says = [both(10, addr(OTHER), nth(0)), both(1, addr(OTHER), addr(OTHER))];
    first(&data, "", Source::Words(WORDS), PIN, &Landing::FACTORY, &says, NOW).expect("new words");
    let s = open(&data);
    let up = add(&s, "", false, Source::Key(&secret(OTHER)), &says).expect("the old key");
    assert_eq!((up.landed.done.clone(), up.address), (Done::Updated, nth(0).hex()), "victim: one who keeps the old key as they were told to, and who then signs with it where it is refused");
    let Judged::Found(f) = &up.landed.judged else { panic!("{:?}", up.landed.judged) };
    assert_eq!(f.behind, [(1, addr(OTHER))]);
    let row = s.vault().expect("the book").identities[0].clone();
    assert_eq!((row.derived, row.root.clone(), row.away), (Some(0), addr(OTHER).hex(), false));
    assert_eq!(Hand::of(&s, &addr(OTHER).hex()).expect("the old key is here too").address(), addr(OTHER).0);
    for again in [&says[..], &[ChainSays { chain: 10, seen: Seen::Unread }, both(1, addr(OTHER), addr(OTHER))], &[both(10, addr(OTHER), nth(0)), both(1, nth(0), nth(0))]] {
        let (row, _) = accounts::check(&data, &nth(0).hex(), again).expect("asked");
        let o = row.office(chelek_vault::roles::Role::Person).expect("an office");
        assert_eq!((o.current, o.derived, o.away, row.keys.addr), (nth(0).0, Some(0), false, addr(OTHER)), "{again:?}");
    }
}

#[test]
fn old_words_brought_in_part_way_through_a_change_leave_the_new_words_where_they_are() {
    let data = fresh();
    let new = first_of(NEWER);
    let says = [both(10, nth(0), new), both(1, nth(0), nth(1))];
    first(&data, "", Source::Words(NEWER), PIN, &Landing::FACTORY, &says, NOW).expect("new words");
    let s = open(&data);
    let up = add(&s, "", false, Source::Words(WORDS), &says).expect("the old words");
    assert_eq!((up.landed.done, up.address), (Done::Updated, new.hex()));
    assert_eq!(restore::show_words(&s, PIN, &new.hex()).expect("the new ones"), NEWER, "victim: one whose new words are gone from the only computer that had them");
    let row = s.vault().expect("the book").identities[0].clone();
    assert_eq!((row.root, row.former, row.derived), (nth(0).hex(), vec![nth(1).hex()], Some(0)));
    for old in [nth(0), nth(1)] {
        assert_eq!(Hand::of(&s, &old.hex()).expect("an old key signs what is its own").address(), old.0);
    }
}

#[test]
fn nothing_brought_in_moves_the_key_in_office_while_a_change_begun_here_is_under_way() {
    let data = fresh();
    let me = one(&data);
    let s = open(&data);
    let (next, _) = accounts::next_words(&s, &me).expect("new words");
    let next = Address::parse(&next).expect("an address");
    let _ = add(&s, "", false, Source::Words(WORDS), &[both(10, nth(0), next), both(1, nth(0), nth(0))]).map(|_| ());
    let row = chelek_vault::records::seat_of(&me).expect("listed").0;
    let o = row.office(chelek_vault::roles::Role::Person).expect("an office");
    assert_eq!((o.current, o.next, o.away), (nth(0).0, Some(next.0), false), "it is the change that moves it");
}

#[test]
fn an_identity_brought_in_with_no_chain_asked_is_marked_as_not_checked_and_one_made_here_is_not() {
    let k = secret(OTHER);
    for (source, unchecked) in [(Source::Words(WORDS), true), (Source::Key(&k), true), (Source::Fresh, false)] {
        let data = fresh();
        let made = first(&data, "", source, PIN, &Landing::FACTORY, &[], NOW).expect("made");
        assert_eq!(keyed(&data)[0].3, unchecked, "victim: one whose words were replaced last year, and who is not told that nobody looked");
        if unchecked {
            let s = open(&data);
            let own = Address::parse(&made.address).expect("an address");
            accounts::check(&data, &made.address, &[both(10, own, own)]).expect("asked");
            assert!(!s.vault().expect("the book").identities[0].unchecked);
        }
    }
}

#[test]
fn a_plain_file_that_cannot_be_listed_is_not_written_and_one_not_written_is_not_listed() {
    let data = fresh();
    let me = one(&data);
    let s = open(&data);
    let dir = std::env::temp_dir().join(format!("chelek-listed-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).expect("a folder");
    let at = dir.join("words.txt").display().to_string();
    let mark = std::path::Path::new(&data).join(chelek_seal::writer::MARK_FILE);
    let own = std::fs::read(&mark).expect("this computer's mark");
    std::fs::write(&mark, format!("{}\n", "ab".repeat(16))).expect("another device's");
    assert_eq!(restore::words_to(&s, PIN, &me, &at, NOW).unwrap_err().name(), "E_STORE_OTHER_MACHINE");
    assert!(!std::path::Path::new(&at).exists(), "victim: one whose words lie on the disk and are in no list to clear");
    std::fs::write(&mark, own).expect("back");
    std::fs::write(dir.join("file"), b"x").expect("a file where a folder should be");
    assert!(restore::words_to(&s, PIN, &me, &dir.join("file").join("words.txt").display().to_string(), NOW).is_err());
    let listed = || chelek_store::exports::list(&chelek_vault::home::machine_dir().expect("bound"), &chelek_vault::keybox::local_key().expect("open")).expect("the list").len();
    assert_eq!(listed(), 0);
    restore::words_to(&s, PIN, &me, &at, NOW).expect("written");
    assert_eq!(listed(), 1);
    assert!(restore::words_to(&s, PIN, &me, &at, NOW + 9).is_err(), "one there is kept");
    assert_eq!(listed(), 1, "and stays listed");
    let _ = std::fs::remove_dir_all(&dir);
}
