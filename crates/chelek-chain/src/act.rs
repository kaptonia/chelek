use std::sync::Arc;

use zikaron_anchor::settled::Keep;

use crate::fault::{Fault, R};
use crate::floor;
use crate::kept::Shelf;
use crate::nodes::{self, Net};

pub mod shell {
    pub use zikaron_anchor::action::{after_a_beat, asks_within, enter, keep_in, keeper, open, open_behind, step_aside, take_asks_cap, Action, Opened, ASKS_DEFAULT};
    pub use zikaron_anchor::node::read_index_table;

    pub(crate) fn current_is_open() -> bool {
        zikaron_anchor::action::current().is_some()
    }
}

#[derive(Clone, Default)]
pub struct Given {
    pub nets: Vec<Net>,
    pub shelf: Option<Shelf>,
    pub keep: Option<Arc<dyn Keep>>,
    pub now: u64,
    pub behind: bool,
}

#[must_use]
pub struct Doing {
    given: Given,
    unread: Option<Fault>,
    _open: shell::Opened,
}

impl Doing {
    pub fn floor_unread(&self) -> Option<&Fault> {
        self.unread.as_ref()
    }

    pub fn shelf(&self) -> Option<&Shelf> {
        self.given.shelf.as_ref()
    }

    pub fn now(&self) -> u64 {
        self.given.now
    }

    pub fn trip<X>(&self, keeps: bool, run: impl FnOnce() -> X) -> X {
        let keep = self.given.keep.clone().filter(|_| keeps);
        let (_open, _) = begin(&self.given, keep);
        run()
    }
}

fn begin(g: &Given, keep: Option<Arc<dyn Keep>>) -> (shell::Opened, Option<Fault>) {
    let open = if g.behind { shell::open_behind(keep) } else { shell::open(keep) };
    shell::read_index_table(nodes::indexes_of(&g.nets));
    let unread = match g.shelf.as_ref().map(|s| floor::held(s, g.now)) {
        Some(Ok(rows)) => {
            for row in rows {
                for net in g.nets.iter().filter(|n| n.chain() == row.chain) {
                    floor::raise(net, row.block);
                }
            }
            None
        }
        Some(Err(f)) => Some(f),
        None => None,
    };
    (open, unread)
}

pub fn open(given: Given) -> R<Doing> {
    crate::mark::mark(crate::mark::FEATURE);
    nodes::wire()?;
    let keep = given.keep.clone();
    let (open, unread) = begin(&given, keep);
    Ok(Doing { given, unread, _open: open })
}

pub fn entry<X>(run: impl FnOnce() -> X) -> X {
    let _open = shell::open(None);
    run()
}

pub fn each_chain<X: Send + 'static>(nets: Vec<Net>, within: Option<std::time::Duration>, work: impl Fn(&Net) -> R<X> + Send + Sync + 'static, mut land: impl FnMut(u64, Result<&X, &Fault>)) -> Vec<(u64, R<X>)> {
    use zikaron_together::{Each, Got};
    let late = |chain: u64| Fault::Transport(format!("late 链 {chain} 在时限内没有读成"));
    let all = nets.into_iter().map(|n| Each::new(n.chain(), n, within)).collect();
    let said = |chain: u64, g: Got<X, Fault>| match g {
        Got::Read(x) => Ok(x),
        Got::Failed(f) => Err(f),
        Got::Late | Got::Lost => Err(late(chain)),
    };
    zikaron_anchor::endpoints::each_chain(all, move |_, net| work(&net), |chain, got| match got {
        Got::Read(x) => land(chain, Ok(x)),
        Got::Failed(f) => land(chain, Err(f)),
        Got::Late | Got::Lost => land(chain, Err(&late(chain))),
    })
    .into_iter()
    .map(|(c, g)| (c, said(c, g)))
    .collect()
}
