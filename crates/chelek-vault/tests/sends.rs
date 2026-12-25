use std::sync::{Arc, Mutex};
use std::time::Duration;

use chelek_chain::act::{self, Given};
use chelek_chain::send::{self, Again, Deed, DeedKey, Sending, State};
use chelek_chain::{view, Net, Said};
use chelek_vault::sign::Hand;
use chelek_vault::testing::{fresh, one, open, NOW};
use chelek_vault::{pens, records};
use fakenode::{Broadcast, Node, World};

const TO: [u8; 20] = [0xc0; 20];

#[test]
fn the_vaults_one_hand_sends_under_the_identitys_pen_and_the_table_is_in_the_backup() {
    let data = fresh();
    let me = one(&data);
    let s = open(&data);
    let world = Arc::new(Mutex::new(World::new(10, 100)));
    world.lock().expect("alone").code.insert(TO, (0, vec![0x60]));
    let nodes: Vec<Arc<Node>> = (0..2).map(|_| Node::start(&world, 100)).collect();
    for n in &nodes {
        n.follows();
        n.on_broadcast(Broadcast::Mine);
    }
    chelek_chain::patience::set_waits(Some(Duration::ZERO));
    let net = Net::new(10, &[nodes[0].url(), nodes[1].named()], &[], Some(1)).expect("a net");
    let hand = Hand::of(&s, &me).expect("the key in office");
    let from = hand.address();
    let shelf = pens::shelf(&me).expect("the shelf");
    let grip = pens::grip(&records::home_of(&me).expect("its home"), "command line", NOW, false).expect("the writer");
    let machine = chelek_vault::home::machine_dir().expect("bound");
    let doing = act::open(Given { nets: vec![net.clone()], shelf: Some(shelf.clone()), now: NOW, ..Given::default() }).expect("opened");
    let deed = Deed { to: TO, value: 0, data: b"seats".to_vec(), strict: None, keys: vec![DeedKey::new(&from, 10, "transfer", &["1".into()])], again: Again::Another, urgent: false, by: "person".into() };
    let x = Sending { doing: &doing, net: &net, machine: &machine, grip: &grip, signer: &hand, wait: Duration::from_secs(4), results: &send::whole, step: &|_| {} };
    let (Said::Yes(price, _) | Said::One(price)) = send::price(&net, &from, &deed, view::height(&net).expect("a height")) else { panic!("unpriced") };
    let o = x.send(&deed, &price).expect("sent");
    assert!(matches!(o.state, State::Fell { ok: true, .. }) && o.unkept.is_none(), "{o:?}");
    assert_eq!(send::rows(&shelf).expect("kept").len(), 1);
    assert!(chelek_vault::local::all_files().expect("listed").iter().any(|f| f.rel == chelek_seal::rooms::store_rel(send::FILE)), "victim: one whose sends on their way are in no backup");
    let dir = std::env::temp_dir().join(format!("chelek-vault-sends-{}", std::process::id()));
    assert_eq!(chelek_vault::backup::export(&dir, "backup-pass", NOW).expect("a backup").unknown, Vec::<String>::new());
    let _ = std::fs::remove_dir_all(&dir);
}
