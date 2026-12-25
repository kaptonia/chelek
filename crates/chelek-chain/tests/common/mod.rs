#![allow(dead_code)]

use std::sync::{Arc, Mutex, MutexGuard};
use std::time::Duration;

use chelek_chain::act::{self, Doing, Given};
use chelek_chain::kept::Shelf;
use chelek_chain::Net;
use fakenode::{Index, Node, Rules, World};

pub const OP: u64 = 10;
pub const COMPANY: [u8; 20] = [0xc0; 20];
pub const ME: [u8; 20] = [0xa1; 20];
pub const NOW: u64 = 1_700_000_500;

pub fn alone() -> MutexGuard<'static, ()> {
    static ONE: Mutex<()> = Mutex::new(());
    let g = ONE.lock().unwrap_or_else(|e| e.into_inner());
    chelek_chain::patience::set_waits(Some(Duration::ZERO));
    chelek_chain::endpoints::set_grace(Some(Duration::from_millis(200)));
    chelek_chain::endpoints::forget_limits();
    chelek_chain::endpoints::forget_lacks();
    chelek_chain::read::forget_checked();
    g
}

pub struct Scene {
    pub world: Arc<Mutex<World>>,
    pub nodes: Vec<Arc<Node>>,
    pub index: Option<Arc<Index>>,
}

impl Scene {
    pub fn new(chain: u64, heads: &[u64]) -> Scene {
        let world = Arc::new(Mutex::new(World::new(chain, heads.iter().copied().max().unwrap_or(0))));
        let nodes = heads.iter().map(|h| Node::start(&world, *h)).collect();
        Scene { world, nodes, index: None }
    }

    pub fn with_index(mut self, head: u64) -> Scene {
        self.index = Some(Index::start(&self.world, head, Rules::ours()));
        self
    }

    pub fn w(&self) -> MutexGuard<'_, World> {
        self.world.lock().unwrap()
    }

    pub fn urls(&self) -> Vec<String> {
        self.nodes.iter().enumerate().map(|(i, n)| if i % 2 == 0 { n.url() } else { n.named() }).collect()
    }

    pub fn net(&self) -> Net {
        self.net_of(&self.urls())
    }

    pub fn net_of(&self, urls: &[String]) -> Net {
        let chain = self.w().chain;
        let idx: Vec<String> = self.index.iter().map(|i| i.url()).collect();
        Net::new(chain, urls, &idx, Some(1)).expect("a net")
    }

    pub fn open(&self) -> Doing {
        open_on(&self.net(), None, NOW)
    }
}

pub fn open_on(net: &Net, shelf: Option<Shelf>, now: u64) -> Doing {
    act::open(Given { nets: vec![net.clone()], shelf, now, ..Given::default() }).expect("opened")
}

pub fn scratch(tag: &str) -> std::path::PathBuf {
    let d = std::env::temp_dir().join(format!("chelek-chain-test-{tag}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).expect("scratch");
    d
}

pub fn pen(dir: &std::path::Path) -> chelek_seal::pen::Pen {
    chelek_seal::pen::Pen::take(dir, &dir.join("machine"), "test", NOW).expect("the writer here")
}

pub fn shelf(dir: &std::path::Path) -> Shelf {
    chelek_seal::keybox::hold_master(&[5; 32]);
    Shelf::of(dir, chelek_seal::envelope::Owner::Home("0123456789abcdef0123456789abcdef".into()), chelek_seal::keybox::local_key().expect("held"))
}
