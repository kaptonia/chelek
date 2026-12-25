use chelek_seal::names::{is_home_name, Logical, NameKey};

fn key() -> NameKey {
    NameKey::new(std::array::from_fn(|i| i as u8))
}

#[test]
fn a_name_on_disk_is_a_keyed_digest_of_its_kind_and_value() {
    let (address, hash) = ("ab".repeat(20), "cd".repeat(32));
    let home = "11".repeat(20);
    let company = format!("1-{address}");
    let room = format!("room-1-{address}");
    for (l, want) in [
        (Logical::Home(&home), "0e211a001b745e31b8cf398bdd4a42f25b7971ef"),
        (Logical::Slot("master"), "92030c56543d17b9ce2c4e46616c01f4217bb36a9f490293a8b9d54eb0d56919"),
        (Logical::Companies(&company), "69913ad175ff39e13fee94a7e4421c8bf35d2e2b995f107a99f50f8c3844113e"),
        (Logical::Proposals(&hash), "9763d1107857009fbd61cd953f1d3cc25cb2f0887577efeb3bea53ed6883be2f"),
        (Logical::Originals(&"ef".repeat(32)), "4d950168261e0e8b591df9cc08ce3621bb97df0f8a9b57556598f6bf8dd2b466"),
        (Logical::Trades(&"12".repeat(32)), "9a204a2c36a47eef100e57a0853f0c60bff9f828bc36c5a9b21ac8c5dabd3fea"),
        (Logical::Cases(&room), "e8041bed5e35f53bcc9711f5739c31c3d8761c7546f08a414485a197234c1c57"),
        (Logical::Staging("x"), "02715e1e2b573998173d2b502f4115b82c45ac57f0a69a2e3b3e1f7f5e49844f"),
    ] {
        assert_eq!(key().name(l), want, "{l:?}");
    }
    assert!(is_home_name(&key().name(Logical::Home(&home))));
    assert_eq!(key().name(Logical::Home(&format!("0x{}", home.to_ascii_uppercase()))), key().name(Logical::Home(&home)), "one identity, one folder, however its address is written");
}

#[test]
fn the_same_value_has_another_name_under_another_key() {
    let other = NameKey::new([9; 32]);
    let hash = "cd".repeat(32);
    assert_ne!(key().name(Logical::Proposals(&hash)), other.name(Logical::Proposals(&hash)), "victim: a holder whose disk is matched against another's by the names of the files alone");
    assert_ne!(key().name(Logical::Proposals(&hash)), key().name(Logical::Originals(&hash)));
}
