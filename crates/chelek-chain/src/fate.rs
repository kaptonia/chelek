use zikaron_anchor::send::Earlier;
use zikaron_anchor::{endpoints, node, send};

use crate::fault::Fault;
use crate::nodes::Net;
use crate::said;
use crate::view::{self, Said};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Fate {
    Included { tx: [u8; 32], block: u64 },
    Reverted { tx: [u8; 32], block: u64 },
    Held { tx: [u8; 32] },
    Unused { nonce: u64 },
    Void,
}

fn of(e: &Earlier) -> Option<Fate> {
    match *e {
        Earlier::Included { tx, status: 1, block_number } => Some(Fate::Included { tx, block: block_number }),
        Earlier::Included { tx, block_number, .. } => Some(Fate::Reverted { tx, block: block_number }),
        Earlier::Held { tx } => Some(Fate::Held { tx }),
        Earlier::Unused { nonce } => Some(Fate::Unused { nonce }),
        Earlier::Void => Some(Fate::Void),
        Earlier::Unread { .. } => None,
    }
}

pub fn judged(heard: &[(String, Earlier)]) -> Said<Fate> {
    let said: Vec<(&str, Fate)> = heard.iter().filter_map(|(u, e)| Some((u.as_str(), of(e)?))).collect();
    let places = |f: &dyn Fn(&Fate) -> bool| endpoints::distinct_places(said.iter().filter(|(_, x)| f(x)).map(|(u, _)| *u));
    let mined: Vec<Fate> = said.iter().map(|(_, f)| *f).filter(|f| matches!(f, Fate::Included { .. } | Fate::Reverted { .. })).collect();
    if let Some(first) = mined.first() {
        if mined.iter().any(|f| f != first) {
            return Said::Unread(Fault::Disagree(format!("disagree {} 对这一笔落在哪一块说法不同", said.iter().map(|(u, _)| zikaron_net::sayable(u)).collect::<Vec<_>>().join(" ≠ "))));
        }
        return Said::held(*first, places(&|f| f == first));
    }
    if let Some((_, held)) = said.iter().find(|(_, f)| matches!(f, Fate::Held { .. })) {
        return Said::held(*held, places(&|f| matches!(f, Fate::Held { .. })));
    }
    let Some((_, first)) = said.first() else {
        let why = heard.iter().find_map(|(u, e)| if let Earlier::Unread { said, .. } = e { Some(format!("{} {said}", zikaron_net::sayable(u))) } else { None });
        return Said::Unread(Fault::Transport(format!("no-answer {}", why.unwrap_or_else(|| "没有一台节点答".into()))));
    };
    if said.iter().any(|(_, f)| f != first) {
        return Said::Unread(Fault::Unread("unsettled 几台节点对这一笔的去向说法不同".into()));
    }
    match places(&|_| true) {
        n if n >= 2 => Said::held(*first, n),
        _ => Said::Unread(view::alone("这一笔没有上链")),
    }
}

pub fn ask(net: &Net, from: &[u8; 20], sent: &[(u64, [u8; 32])]) -> Said<Fate> {
    let (nodes, _) = match node::open_each(net.eps(), net.chain()) {
        Ok(x) => x,
        Err(t) => return Said::Unread(said::fault_of(&t)),
    };
    let names: Vec<String> = nodes.iter().map(|(u, _)| u.clone()).collect();
    let (from, sent) = (*from, sent.to_vec());
    let got = endpoints::until_enough(nodes, move |(_, ep)| Some(send::earlier(node::one_ask(ep).as_mut(), &from, &sent)), || None, endpoints::every, |e: &Option<Earlier>| matches!(e, Some(x) if of(x).is_some()));
    let heard: Vec<(String, Earlier)> = names.into_iter().zip(got).filter_map(|(u, e)| Some((u, e.flatten()?))).collect();
    judged(&heard)
}

#[cfg(test)]
mod tests {
    use super::*;

    const TX: [u8; 32] = [7; 32];

    fn at(list: &[Earlier]) -> Said<Fate> {
        judged(&list.iter().enumerate().map(|(i, e)| (format!("https://n{i}.example"), e.clone())).collect::<Vec<_>>())
    }

    #[test]
    fn where_a_transaction_went_is_said_by_two_places_or_not_at_all() {
        let unread = || Earlier::Unread { tx: TX, said: "x".into() };
        let included = |status| Earlier::Included { tx: TX, status, block_number: 9 };
        assert!(matches!(at(&[included(1), included(1)]), Said::Yes(Fate::Included { block: 9, .. }, _)));
        assert!(matches!(at(&[included(1), Earlier::Unused { nonce: 3 }]), Said::One(Fate::Included { .. })), "one node has the receipt, the other is behind");
        assert!(matches!(at(&[included(0), included(0)]), Said::Yes(Fate::Reverted { .. }, _)));
        assert!(matches!(at(&[included(0), included(1)]), Said::Unread(Fault::Disagree(_))));
        assert!(matches!(at(&[Earlier::Unused { nonce: 3 }, Earlier::Held { tx: TX }]), Said::One(Fate::Held { .. })), "any one that holds it");
        assert!(matches!(at(&[Earlier::Unused { nonce: 3 }, Earlier::Unused { nonce: 3 }, unread()]), Said::Yes(Fate::Unused { nonce: 3 }, _)));
        assert!(matches!(at(&[Earlier::Void, Earlier::Void]), Said::Yes(Fate::Void, _)));
        for few in [vec![Earlier::Void, unread()], vec![Earlier::Unused { nonce: 3 }], vec![Earlier::Void, Earlier::Unused { nonce: 3 }], vec![unread(), unread()], Vec::new()] {
            assert!(matches!(at(&few), Said::Unread(_)), "victim: a seller whose transfer is signed again under a new number because one node had not heard of it: {few:?}");
        }
    }
}
