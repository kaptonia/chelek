use chelek_vault::places::{self, Places, ACCOUNT};

fn at(dir: &std::path::Path) -> Places {
    Places { key_account: ACCOUNT.to_string(), machine_dir: Some(dir.to_path_buf()), user_home: None }
}

#[test]
fn in_a_test_build_a_read_before_any_place_lands_nowhere_real_and_a_second_place_is_refused() {
    // SAFETY: this test binary holds one test; nothing else reads the environment meanwhile.
    unsafe {
        std::env::set_var(chelek_os::HOME_VAR, "/chelek-no-such-home");
        std::env::remove_var(chelek_os::DATA_VAR);
    }
    let read = std::panic::catch_unwind(|| places::get().clone());
    assert!(read.is_err(), "victim: one whose real key box a test opens because it read the data place before setting one: {read:?}");
    let base = std::env::temp_dir().join(format!("chelek-place-guard-{}", std::process::id()));
    let (a, b) = (base.join("a"), base.join("b"));
    assert!(places::set(at(&a)), "the first place is taken");
    assert!(!places::set(at(&a)), "the same place again is no change and says so");
    assert!(chelek_vault::testing::same(places::get(), &at(&a)), "the place set is the place read");
    let other = std::panic::catch_unwind(|| places::set(at(&b)));
    assert!(other.is_err(), "victim: a test that set its own place and silently used another's");
    assert!(chelek_vault::testing::same(places::get(), &at(&a)), "the place stays");
}
