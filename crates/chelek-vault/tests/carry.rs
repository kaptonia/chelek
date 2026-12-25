use std::path::{Path, PathBuf};

use chelek_seal::envelope::Doc;
use chelek_store::exports::{self, What};
use chelek_store::record::Kind;
use chelek_store::{cells, seam};
use chelek_vault::accounts::{self, add};
use chelek_vault::moving::{move_home, move_home_with, Cut};
use chelek_vault::testing::{fresh, one, open, NOW, PIN};
use chelek_vault::vault::Source;
use chelek_vault::{backed, backup, keybox, local, pens, records, restore, store};

const PASSWORD: &str = "备份的密码八个字";
const PIN2: &str = "71639482";

fn out(tag: &str) -> PathBuf {
    let d = std::env::temp_dir().join(format!("chelek-carry-{tag}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).expect("a folder");
    d
}

fn machine() -> PathBuf {
    chelek_vault::home::machine_dir().expect("bound")
}

fn home(me: &str) -> PathBuf {
    records::home_of(me).expect("its home")
}

fn doc_of(k: Kind) -> Doc {
    k.doc()
}

fn text(k: &str) -> Vec<u8> {
    format!("the plain bytes of {k}").into_bytes()
}

fn lay_one_of_each(data: &str, me: &str) {
    let st = store::open_write(data, me, "test", NOW).expect("the writer");
    for k in Kind::ALL {
        st.put(k, &format!("no-{}", k.word()), &[("name".into(), "林昭有限公司".into())], &[("part".into(), text(k.word()))], NOW).expect("a record");
    }
    st.put_whole(Kind::Original, b"an attachment", &[("name".into(), "采购合同.pdf".into())], NOW).expect("by its hash");
    chelek_vault::reading::put(data, me, br#"{"v":"chelek.store.reading/3"}"#).expect("the last readings");
    store::change_identity(data, me, |t| t.company = "10-0xabc".into()).expect("the identity's settings");
    let shelf = pens::shelf(me).expect("the shelf");
    let pen = st.pen().expect("held");
    shelf.change(pen, Doc::TxReceipt, chelek_chain::send::FILE, |_| Ok((br#"{"rows":[],"v":"chelek.sends/1"}"#.to_vec(), ()))).expect("the sends on their way");
    chelek_chain::floor::keep(&shelf, pen, 10, 101, NOW).expect("the read floor");
    let key = keybox::local_key().expect("open");
    cells::change(&machine(), Doc::Label, seam::F_LABELS, &key, |_| Ok((br#"{"rows":[],"v":"chelek.store.labels/1"}"#.to_vec(), ()))).expect("the address book");
    store::change_global(data, |g| g.export_dir = "/somewhere".into()).expect("this computer's settings");
    exports::note(&machine(), &key, "/out/提案.json", What::Proposal, b"{}", NOW).expect("a plain file written out");
}

fn reads_all(data: &str, me: &str, carried_only: bool) {
    let st = store::open_read(data, me).expect("reads");
    for k in Kind::ALL {
        assert_eq!(st.part(k.home(), &format!("no-{}", k.word()), "part").unwrap_or_else(|e| panic!("{k:?}: {e:?}")), text(k.word()));
    }
    let id = store::whole_id(Kind::Original, b"an attachment").expect("a hash");
    assert_eq!(st.whole(Kind::Original, &id).expect("the attachment"), b"an attachment");
    assert_eq!(store::read_identity(data, me).expect("its settings").company, "10-0xabc");
    assert_eq!(store::read_global(data).expect("this computer's").export_dir, "/somewhere");
    let key = keybox::local_key().expect("open");
    assert!(cells::read(&machine(), Doc::Label, seam::F_LABELS, &key).expect("reads").is_some(), "the address book");
    let shelf = pens::shelf(me).expect("the shelf");
    assert!(shelf.read(Doc::TxReceipt, chelek_chain::send::FILE).expect("reads").is_some(), "victim: one whose sends on their way are gone after a restore, and who sends them again");
    assert_eq!(chelek_chain::floor::held(&shelf, NOW).expect("reads").is_empty(), carried_only);
    assert_eq!(chelek_vault::reading::get(data, me).is_none(), carried_only);
    assert_eq!(exports::list(&machine(), &key).expect("reads").is_empty(), carried_only);
}

#[test]
fn every_kind_of_local_data_is_listed_opens_after_the_first_identity_changes_and_travels_or_is_said_not_to() {
    let data = fresh();
    let me = one(&data);
    let mut s = open(&data);
    lay_one_of_each(&data, &me);
    let found = local::all_files().expect("listed");
    for d in Kind::ALL.map(doc_of).into_iter().chain([Doc::Label, Doc::IdentitySettings, Doc::Reading, Doc::ReadFloor, Doc::GlobalSettings, Doc::Settings, Doc::HomeLabel, Doc::Registry]) {
        assert!(found.iter().any(|f| f.doc == d), "victim: one whose backup leaves out {d:?} without a word");
    }
    for name in [chelek_chain::send::FILE, chelek_chain::floor::FILE] {
        let f = found.iter().find(|f| f.rel.ends_with(name)).expect("listed");
        assert_eq!(f.rel, chelek_seal::rooms::store_rel(name), "one name for its place, on both sides");
    }
    assert_eq!(backed::unknown().expect("judged"), Vec::<String>::new());
    reads_all(&data, &me, false);

    let second = add(&s, "second", true, Source::Fresh, &[]).expect("a second");
    restore::fresh_words_to(second.phrase.as_deref().expect("its words"), &out("words").join("words.txt").display().to_string(), NOW).expect("written down");
    chelek_vault::register::change(|r| chelek_vault::identity::mark(r, &second.id, true, false, None)).expect("backed");
    accounts::set_primary(&mut s, &second.address, PIN).expect("the second is the first now");
    reads_all(&data, &me, false);

    let there = out("backup");
    let made = backup::export(&there, PASSWORD, NOW).expect("a backup");
    assert_eq!((made.summary.identities, made.unknown.len()), (2, 0));
    assert_eq!(backed::unbacked().expect("judged"), Vec::<String>::new());
    assert!(made.path.file_name().is_some_and(|n| n == "chelek-backup-2023-11-14.chelek"), "{:?}", made.path);
    drop(s);

    let data = fresh();
    let done = restore::first_from_backup(&data, &made.path.display().to_string(), PASSWORD, PIN2).expect("a new computer");
    assert_eq!((done.summary.identities, done.summary.records), (2, made.summary.records));
    let mut s = chelek_vault::session::Session::locked(&data);
    s.unlock(PIN2).expect("opens");
    reads_all(&data, &me, true);
    assert_eq!(backed::unbacked().expect("judged"), Vec::<String>::new(), "victim: one told to back up what they have just restored from a backup");
    assert!(chelek_vault::machine::read().expect("reads").cli_alone.is_none());
    let st = store::open_write(&data, &me, "test", NOW).expect("this computer writes it");
    drop(st);
    let _ = accounts::next_key(&s, &me, &[]).expect("a change begun");
    assert_eq!(backed::unbacked().expect("judged").len(), 1);
    assert_eq!(restore::from_backup(&mut s, PIN2, &made.path.display().to_string(), PASSWORD).map(|_| ()).unwrap_err().name(), "E_V_PRECHECK", "not while a key change is half way");
}

#[test]
fn a_file_no_one_knows_is_named_when_a_backup_is_made() {
    let data = fresh();
    let me = one(&data);
    let _s = open(&data);
    let odd = home(&me).join("store").join("later.json");
    std::fs::write(&odd, b"written by a newer version").expect("laid");
    let there = out("unknown");
    let made = backup::export(&there, PASSWORD, NOW).expect("made all the same");
    assert_eq!(made.unknown, [odd.canonicalize().expect("there").display().to_string()], "victim: one who moves to a new computer and finds out there what the backup left behind");
    assert!(backup::export(&there, PASSWORD, NOW).expect("a second the same day").path.display().to_string().ends_with("-2.chelek"));
}

#[test]
fn a_change_of_words_under_way_travels_with_both_sets() {
    let data = fresh();
    let me = one(&data);
    let s = open(&data);
    let (next, phrase) = accounts::next_words(&s, &me).expect("new words");
    let made = backup::export(&out("rotating"), PASSWORD, NOW).expect("a backup half way through");
    drop(s);
    let data = fresh();
    restore::first_from_backup(&data, &made.path.display().to_string(), PASSWORD, PIN).expect("restored");
    let s = open(&data);
    assert_eq!(accounts::next_words(&s, &me).expect("the same set goes on"), (next.clone(), phrase.clone()), "victim: one whose new key is in office on one chain, and whose backup holds only the old words");
    accounts::hand_over(&data, &me).expect("in office");
    assert_eq!(restore::show_words(&s, PIN, &next).expect("the new words"), phrase);
}

#[test]
fn a_wrong_backup_password_changes_nothing_and_a_restore_from_the_lock_screen_puts_the_old_data_aside() {
    let data = fresh();
    let me = one(&data);
    let s = open(&data);
    lay_one_of_each(&data, &me);
    let made = backup::export(&out("locked"), PASSWORD, NOW).expect("a backup");
    let file = made.path.display().to_string();
    let st = store::open_write(&data, &me, "test", NOW + 1).expect("the writer");
    st.put(Kind::Draft, "after", &[], &[], NOW + 1).expect("written after the backup");
    drop(st);
    let was = home(&me);
    drop(s);
    assert_eq!(restore::from_backup_locked(&data, &file, "not the password", PIN2, PIN2).unwrap_err().name(), "E_VAULT_BACKUP_PASSWORD");
    drop(open(&data));
    restore::from_backup_locked(&data, &file, PASSWORD, PIN2, PIN2).expect("restored");
    let mut s = chelek_vault::session::Session::locked(&data);
    s.unlock(PIN2).expect("the new passcode");
    reads_all(&data, &me, true);
    assert_eq!(store::open_read(&data, &me).expect("reads").get(Kind::Draft.home(), "after").unwrap_err().name(), "E_STORE_MISSING");
    let kept = walk(&machine());
    assert_ne!(home(&me), was);
    assert!(kept.iter().any(|p| p.to_string_lossy().contains("aside")), "what was here is beside, not gone: {kept:?}");
}

fn walk(d: &Path) -> Vec<PathBuf> {
    let mut out = Vec::new();
    for e in std::fs::read_dir(d).into_iter().flatten().flatten() {
        if e.path().is_dir() {
            out.extend(walk(&e.path()));
        } else {
            out.push(e.path());
        }
    }
    out
}

#[test]
fn a_home_moved_and_cut_at_any_step_is_in_one_place_only_and_goes_on_from_there() {
    let data = fresh();
    let me = one(&data);
    let _s = open(&data);
    lay_one_of_each(&data, &me);
    let first = home(&me);
    let files = walk(&first).into_iter().filter(|p| !p.to_string_lossy().contains("/.") && !p.extension().is_some_and(|e| e == "lock")).count();
    let away = out("moved");
    let no = |_: Cut| -> Result<(), chelek_vault::fault::Fault> { Err(chelek_vault::fault::Fault::unknown("cut")) };
    for (n, cut) in [Cut::Copied(1), Cut::Copied(files / 2), Cut::Whole, Cut::Listed].into_iter().enumerate() {
        let from = home(&me);
        let to = away.join(format!("place-{n}"));
        let e = move_home_with(&me, &to.display().to_string(), "test", NOW, &mut |at| if at == cut { no(at) } else { Ok(()) }).expect_err("cut");
        assert_eq!(e.which(), None, "{e:?}");
        let there = home(&me);
        assert_eq!(chelek_vault::home::same_place(&there, &to), cut == Cut::Listed, "{cut:?}: one of the two counts");
        reads_all(&data, &me, false);
        let done = move_home(&me, &to.display().to_string(), "test", NOW).expect("asked again");
        assert!(chelek_vault::home::same_place(&done.to, &to) && chelek_vault::home::same_place(&home(&me), &to), "{cut:?}");
        reads_all(&data, &me, false);
        assert!(from.join("settings").is_dir(), "victim: one whose only copy went with a move that failed: the old folder stays");
        assert!(!to.join(chelek_seal::rooms::MOVING).exists());
        store::open_write(&data, &me, "test", NOW).expect("written in its new place").put(Kind::Draft, &format!("d{n}"), &[], &[], NOW).expect("lands there");
        assert!(chelek_vault::home::where_is().is_ok_and(|h| chelek_vault::home::same_place(&h, &to)));
    }
    let full = away.join("full");
    std::fs::create_dir_all(&full).expect("laid");
    std::fs::write(full.join("mine.txt"), b"someone's").expect("laid");
    assert_eq!(move_home(&me, &full.display().to_string(), "test", NOW).unwrap_err().which(), Some(chelek_vault::fault::Known::Occupied));
    assert_eq!(std::fs::read(full.join("mine.txt")).expect("untouched"), b"someone's");
    let inside = home(&me).join("store").join("inner");
    assert_eq!(move_home(&me, &inside.display().to_string(), "test", NOW).unwrap_err().which(), Some(chelek_vault::fault::Known::InsideHome));
}

#[test]
fn what_is_read_by_its_hash_is_checked_against_it_and_a_store_opened_to_read_writes_nothing() {
    let data = fresh();
    let me = one(&data);
    let _s = open(&data);
    let st = store::open_write(&data, &me, "test", NOW).expect("the writer");
    let id = st.put_whole(Kind::Proposal, b"{\"v\":1}", &[], NOW).expect("kept");
    assert_eq!(st.whole(Kind::Proposal, &id).expect("read"), b"{\"v\":1}");
    st.put(Kind::Proposal, &id, &[], &[(store::WHOLE.into(), b"{\"v\":2}".to_vec())], NOW).expect("other bytes under that name");
    assert_eq!(st.whole(Kind::Proposal, &id).unwrap_err().name(), "E_STORE_SEALED", "victim: one shown a proposal that is not the one its hash names");
    let charter = b"the charter's own bytes";
    st.put(Kind::Company, "10-ab", &[("name".into(), "林昭有限公司".into())], &[], NOW).expect("the company");
    st.put_charter("10-ab", 10, charter, NOW).expect("its charter");
    assert_eq!(st.charter("10-ab", 10, &chelek::cryptox::sha256(charter)).expect("read"), charter);
    assert_eq!(st.charter("10-ab", 10, &[1; 32]).unwrap_err().name(), "E_STORE_SEALED", "victim: one shown rules the company never took");
    assert_eq!(st.get(Kind::Company.home(), "10-ab").expect("kept").fields.len(), 1, "its name stays");
    drop(st);
    let r = store::open_read(&data, &me).expect("reads");
    assert_eq!(r.put(Kind::Draft, "d", &[], &[], NOW).unwrap_err().name(), "E_STORE_LOCKED");
    let kept = store::change_identity(&data, &me, |t| t.company = "x".into()).unwrap_err();
    assert_eq!(kept.name(), "E_STORE_LOCKED", "no pen held: {kept:?}");
}

fn files_in(dir: &Path) -> Vec<(String, Vec<u8>)> {
    let mut all: Vec<_> = std::fs::read_dir(dir).expect("listed").flatten().filter(|e| e.path().is_file()).map(|e| (e.file_name().to_string_lossy().to_string(), std::fs::read(e.path()).expect("read"))).collect();
    all.sort();
    all
}

#[test]
fn a_record_is_written_whole_or_not_at_all_and_a_half_is_in_no_reading_and_no_backup() {
    let data = fresh();
    let me = one(&data);
    let s = open(&data);
    let k = Kind::Draft;
    let st = store::open_write(&data, &me, "test", NOW).expect("the writer");
    let body = |b: &str| ("body".to_string(), b.as_bytes().to_vec());
    let bad = ("a/b".to_string(), b"x".to_vec());
    let reads = |id: &str| st.part(k.home(), id, "body").map(|b| String::from_utf8(b).expect("text"));
    let dir = records::record_dir(&me, k.home(), "old").expect("its folder");
    let new = records::record_dir(&me, k.home(), "new").expect("its folder");
    st.put(k, "old", &[("n".into(), "1".into())], &[body("first"), ("note".into(), b"kept".to_vec())], NOW).expect("written");
    let was = files_in(&dir);

    for wrong in [bad, ("record".into(), Vec::new()), ("Record".into(), Vec::new())] {
        for id in ["old", "new"] {
            assert_eq!(st.put(k, id, &[], &[body("second"), wrong.clone()], NOW + 1).unwrap_err().name(), "E_STORE_NAME");
        }
        assert_eq!(files_in(&dir), was, "victim: one told nothing was written, whose own text is gone");
        assert!(!new.exists(), "victim: one whose backup fails ever after for a part of nothing: {wrong:?}");
    }

    std::fs::create_dir_all(dir.join("zz.draft")).expect("in its way");
    st.put(k, "old", &[], &[body("second"), ("zz".into(), b"x".to_vec())], NOW + 1).expect_err("the second part cannot be laid");
    assert_eq!(files_in(&dir), was, "victim: one whose disk filled up half way through a save");
    std::fs::remove_dir(dir.join("zz.draft")).expect("out of the way");

    st.put(k, "old", &[("n".into(), "2".into())], &[body("second")], NOW + 2).expect("written again");
    assert_eq!((reads("old").expect("read"), st.part(k.home(), "old", "note").expect("kept")), ("second".into(), b"kept".to_vec()));
    let names = |d: &Path| files_in(d).into_iter().map(|(n, _)| n).collect::<Vec<_>>();
    assert_eq!(names(&dir), ["body~.draft", "note.draft", "record.draft"], "the one before is not left lying");
    let landed = files_in(&dir);
    let stands_as = |all: &[&[(String, Vec<u8>)]]| {
        for (n, b) in all.iter().flat_map(|l| l.iter()) {
            std::fs::write(dir.join(n), b).expect("laid");
        }
    };
    stands_as(&[&landed, &was]);
    assert_eq!(names(&dir), ["body.draft", "body~.draft", "note.draft", "record.draft"]);
    let old = st.get(k.home(), "old").expect("read");
    assert_eq!((reads("old").expect("read").as_str(), old.updated, old.field("n")), ("first", NOW, Some("1")), "cut before the head was written: the old one, whole");

    std::fs::create_dir_all(&new).expect("a folder");
    std::fs::write(new.join("body.draft"), &landed[0].1).expect("a part of a record that was never written");
    std::fs::write(dir.join("later.draft"), &landed[0].1).expect("a part its head never named");
    assert_eq!(reads("new").unwrap_err().name(), "E_STORE_MISSING");
    assert_eq!(st.part(k.home(), "old", "later").unwrap_err().name(), "E_STORE_MISSING");
    assert_eq!(st.list(k.home()).expect("listed").len(), 1);
    let halves = [dir.join("body~.draft"), dir.join("later.draft"), new.join("body.draft")];
    let all = local::all_files().expect("listed");
    assert!(halves.iter().all(|h| all.iter().all(|f| f.at != *h)) && all.iter().any(|f| f.at == dir.join("body.draft")));
    let named = backed::unknown().expect("told");
    assert!(halves.iter().all(|h| named.contains(&h.display().to_string())), "what is left out is named: {named:?}");
    let made = backup::export(&out("half"), PASSWORD, NOW).expect("victim: one who can make no backup any more");

    st.put(k, "old", &[], &[body("third")], NOW + 3).expect("written over the half");
    st.put(k, "new", &[], &[body("mine")], NOW + 3).expect("written over the half");
    assert_eq!((reads("old").expect("read").as_str(), reads("new").expect("read").as_str()), ("third", "mine"));
    assert_eq!((names(&dir), names(&new)), (vec!["body~.draft".into(), "note.draft".into(), "record.draft".into()], vec!["body.draft".to_string(), "record.draft".into()]));
    let again = backup::export(&out("other"), PASSWORD, NOW).expect("a backup");
    drop((st, s));

    for (from, want) in [(made, "first"), (again, "third")] {
        let data = fresh();
        restore::first_from_backup(&data, &from.path.display().to_string(), PASSWORD, PIN).expect("restored");
        let _s = open(&data);
        let st = store::open_read(&data, &me).expect("reads");
        assert_eq!((st.part(k.home(), "old", "body").expect("read"), st.part(k.home(), "old", "note").expect("read")), (want.as_bytes().to_vec(), b"kept".to_vec()));
        assert!(backed::unknown().expect("told").is_empty());
    }
}

#[test]
fn a_part_not_written_again_keeps_the_name_it_lies_under_and_every_way_the_data_goes_takes_it_along() {
    let data = fresh();
    let me = one(&data);
    let mut s = open(&data);
    let k = Kind::Draft;
    let st = store::open_write(&data, &me, "test", NOW).expect("the writer");
    let put = |id: &str, parts: &[(&str, &str)], n: u64| st.put(k, id, &[], &parts.iter().map(|(n, b)| (n.to_string(), b.as_bytes().to_vec())).collect::<Vec<_>>(), NOW + n).map(|_| ()).expect("written");
    for id in ["none", "once", "twice"] {
        put(id, &[("one", "1a"), ("two", "2a")], 0);
    }
    put("once", &[("one", "1b")], 1);
    put("twice", &[("one", "1b")], 1);
    put("twice", &[("two", "2b")], 2);
    let long = "x".repeat(64);
    put("long", &[(long.as_str(), "a")], 0);
    put("long", &[(long.as_str(), "b")], 1);
    drop(st);
    let want = [("none", "one", "1a"), ("none", "two", "2a"), ("once", "one", "1b"), ("once", "two", "2a"), ("twice", "one", "1b"), ("twice", "two", "2b"), ("long", long.as_str(), "b")];
    let stands = |data: &str, way: &str| {
        let st = store::open_read(data, &me).expect("reads");
        for (id, part, text) in want {
            assert_eq!(st.part(k.home(), id, part).map(|b| String::from_utf8(b).expect("text")).unwrap_or_else(|e| format!("{e:?}")), text, "{way}: victim: one whose other part is gone after they changed only the one: {id} {part}");
        }
        assert_eq!(st.list(k.home()).expect("listed").len(), 4, "{way}");
        assert_eq!(backed::unknown().expect("told"), Vec::<String>::new(), "{way}");
        let dir = records::record_dir(&me, k.home(), "twice").expect("its folder");
        assert_eq!(files_in(&dir).into_iter().map(|(n, _)| n).collect::<Vec<_>>(), ["one~.draft", "record.draft", "two~.draft"], "{way}");
    };
    stands(&data, "written");

    let second = add(&s, "second", true, Source::Fresh, &[]).expect("a second");
    restore::fresh_words_to(second.phrase.as_deref().expect("its words"), &out("words-other").join("words.txt").display().to_string(), NOW).expect("written down");
    chelek_vault::register::change(|r| chelek_vault::identity::mark(r, &second.id, true, false, None)).expect("backed");
    accounts::set_primary(&mut s, &second.address, PIN).expect("the second is the first now");
    stands(&data, "sealed again under another master key");

    move_home(&me, &out("moved-other").join("place").display().to_string(), "test", NOW).expect("moved");
    stands(&data, "the folder moved");

    let made = backup::export(&out("backup-other"), PASSWORD, NOW).expect("a backup");
    assert!(made.unknown.is_empty());
    drop(s);
    let data = fresh();
    restore::first_from_backup(&data, &made.path.display().to_string(), PASSWORD, PIN).expect("restored");
    let _s = open(&data);
    stands(&data, "restored from a backup");
}
