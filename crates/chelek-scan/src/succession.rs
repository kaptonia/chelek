use std::collections::BTreeSet;

use chelek_chain::act::Doing;
use chelek_chain::logs::indexed;
use chelek_chain::view::Said;
use chelek_chain::{At, Net};
use chelek_literals::standard::SUCCESSION;
use chelek_standard::ask::Addr;
use chelek_standard::{sol, succession};

use crate::history::{read, Asked, Span};

pub struct Line {
    pub root: Addr,
    pub keys: Vec<Addr>,
    pub span: Span,
}

pub fn line(doing: &Doing, net: &Net, who: &Addr, at: At) -> Option<Line> {
    let root = match succession::root(net, who, at) {
        Said::Yes(r, _) | Said::One(r) => r,
        _ => return None,
    };
    let from = net.standard_from().unwrap_or(0);
    let told = read(doing, net, &Asked { who: &[SUCCESSION.at], kinds: &[sol::succession::EV_ACCEDED], named: Some((3, vec![indexed(&root)])), from }, at);
    let mut seen = BTreeSet::from([root]);
    let mut keys = vec![root];
    for l in &told.logs {
        let Some(Ok(to)) = l.topics.get(2).map(|w| <Addr>::try_from(&w[12..])) else { continue };
        if seen.insert(to) {
            keys.push(to);
        }
    }
    Some(Line { root, keys, span: told.span })
}
