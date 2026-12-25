#![allow(dead_code)]

use chelek_store::record::Kind;
use chelek_store::seam::Box_;
use chelek_vault::roles::Role;
use chelek_vault::session::Session;
use chelek_vault::vault::Source;

pub const PIN: &str = "48261537";
pub const PIN2: &str = "71639482";
pub const PHRASE: &str = "legal winner thank year wave sausage worth useful legal winner thank yellow";
pub const NOW: u64 = 1_700_000_000;
pub const ID: &str = "k0";
pub const BODY: &[u8] = b"charter body bytes";

pub fn me() -> String {
    chelek_vault::identity::from_words(PHRASE).expect("a public phrase").address(Role::Person).expect("its first key").hex()
}

pub fn home(tag: &str) -> (String, Session) {
    let d = std::env::temp_dir().join(format!("chelek-vault-{tag}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).expect("the machine directory");
    let data = d.display().to_string();
    chelek_vault::kdf::set_light(None);
    chelek_vault::records::bind(&data).expect("the run binds its machine directory");
    chelek_vault::onboard::first(&data, "主钥", Source::Words(PHRASE), PIN, &chelek_vault::onboard::Landing::FACTORY, &[], NOW).expect("a first run");
    let mut s = Session::locked(&data);
    s.unlock(PIN).expect("unlocks");
    let st = chelek_vault::store::open_write(&data, &me(), "j", NOW).expect("writes");
    st.put(Kind::Company, ID, &[("name".to_string(), "海报".to_string())], &[("body".to_string(), BODY.to_vec())], NOW).expect("the record");
    drop(st);
    (data, s)
}

pub fn new_identity(s: &Session) -> String {
    chelek_vault::accounts::add(s, "新主钥", true, Source::Fresh, &[]).expect("a new key").id
}

pub fn restart(data: &str, pin: &str) -> Session {
    chelek_vault::keybox::lock();
    chelek_vault::tokens::forget(data);
    chelek_vault::local::forget_labels();
    let mut s = Session::locked(data);
    s.unlock(pin).expect("unlocks after the restart");
    s
}

pub fn reads_back(data: &str) {
    let st = chelek_vault::store::open_read(data, &me()).expect("reads");
    let rec = st.get(Box_::Companies, ID).expect("the record reads back");
    assert_eq!(rec.fields, vec![("name".to_string(), "海报".to_string())]);
    assert_eq!(st.part(Box_::Companies, ID, "body").expect("its part reads back"), BODY);
    let all = st.list(Box_::Companies).expect("the box lists");
    assert_eq!(all.len(), 1, "listed exactly once: {:?}", all.iter().map(|r| r.id.clone()).collect::<Vec<_>>());
}

pub fn record_dir(data: &str) -> (std::path::PathBuf, Vec<String>) {
    let _ = data;
    let dir = chelek_vault::records::record_dir(&me(), Box_::Companies, ID).expect("its directory");
    let boxed = dir.parent().expect("its box").to_path_buf();
    let mut names: Vec<String> = std::fs::read_dir(&boxed).expect("the box").flatten().map(|e| e.file_name().to_string_lossy().to_string()).collect();
    names.sort();
    (dir, names)
}
