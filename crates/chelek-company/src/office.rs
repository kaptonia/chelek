use chelek_chain::view::Said;
use chelek_chain::{At, Net};
use chelek_standard::ask::Addr;
use chelek_standard::succession;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Seen {
    Both { root: Addr, current: Addr },
    One,
    Unread,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Says {
    pub chain: u64,
    pub seen: Seen,
}

fn ask(net: &Net, who: &Addr, at: At) -> Seen {
    match (succession::root(net, who, at), succession::current(net, who, at)) {
        (Said::Yes(root, _), Said::Yes(current, _)) => Seen::Both { root, current },
        (Said::Unread(_) | Said::No(..), _) | (_, Said::Unread(_) | Said::No(..)) => Seen::Unread,
        _ => Seen::One,
    }
}

pub fn on(net: &Net, who: &Addr, registered_root: Option<&Addr>, at: At) -> Seen {
    crate::mark::mark(crate::mark::FEATURE);
    let first = ask(net, who, at);
    match (first, registered_root) {
        (Seen::Both { root, .. }, Some(registered)) if root == *who && registered != who => ask(net, registered, at),
        _ => first,
    }
}

pub fn everywhere(chains: &[(u64, Option<(&Net, At)>)], who: &Addr, registered_root: Option<&Addr>) -> Vec<Says> {
    chains
        .iter()
        .map(|(chain, open)| Says { chain: *chain, seen: open.map_or(Seen::Unread, |(net, at)| on(net, who, registered_root, at)) })
        .collect()
}
