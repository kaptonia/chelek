use chelek_chain::act::Doing;
use chelek_chain::fault::Fault as Unread;
use chelek_chain::logs::{self, Log, Topics};
use chelek_chain::{At, Net};
use chelek_standard::ask::Addr;
use chelek_standard::sol;

use crate::history::{read, Asked};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Founding {
    pub block: u64,
    pub tx: [u8; 32],
}

fn one(logs: &[Log], who: &Addr) -> Option<Founding> {
    let is = |l: &&Log| l.address == *who && l.topics.first() == Some(&sol::FOUNDED.topic0());
    logs.iter().find(is).map(|l| Founding { block: l.block, tx: l.tx })
}

pub fn find(doing: &Doing, net: &Net, who: &Addr, linked: Option<u64>, at: At) -> Result<Founding, Unread> {
    if let Some(block) = linked {
        let got = Topics::of(&[sol::FOUNDED.topic0()]).and_then(|t| logs::in_block(net, who, &t, block, at));
        if let Some(f) = got.ok().and_then(|l| one(&l, who)) {
            return Ok(f);
        }
    }
    let told = read(doing, net, &Asked { who: &[*who], kinds: &[sol::FOUNDED], named: None, from: net.standard_from()? }, at);
    match one(&told.logs, who) {
        Some(f) => Ok(f),
        None => Err(told.span.why.unwrap_or_else(|| Unread::Unread("logs 创立的那一条日志没有读到".into()))),
    }
}
