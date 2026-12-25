use chelek_charter::Charter;
use chelek_chain::fault::Fault as Unread;
use chelek_chain::send::Again;
use chelek_chain::view::{self, Said};
use chelek_chain::{At, Net};
use chelek_literals::law;
use chelek_literals::standard::{proxy_initcode, salt as salt_of, CURRENT};
use chelek_rules::read::Read;

use crate::abi::Val;
use crate::act::Homes;
use crate::ask::{Addr, Batch, Given};
use crate::company::expected;
use crate::fault::R;
use crate::hexes::hex_of;
use crate::plan::{opened, Piece, Plan, Proof, Sender, Weighed};
use crate::present::{Checked, Contract, Presence, Short};
use crate::views::company as v;
use crate::{call, sol};

pub fn missing(ground: &Presence, only: &[Contract], who: &Sender) -> Result<Plan, Short> {
    ground.need(&[Contract::Deployer])?;
    let mut pieces = Vec::new();
    for c in only {
        let Some(p) = c.part() else { continue };
        match ground.of(*c) {
            Some(Checked::Lacks(crate::present::Lack::NoCode)) => {}
            Some(Checked::Lacks(_)) => return Err(Short::Lacks(vec![*c])),
            Some(Checked::Unread(f)) => return Err(Short::Unread(f.clone())),
            Some(Checked::There) | None => continue,
        }
        let data = [&salt_of(p.salt)[..], p.initcode].concat();
        pieces.push(Piece { to: law::PUBLIC_DEPLOYER_BYTES, data, may_fail: true, key: who.key("deploy", &[hex_of(&p.at)]), proof: Proof::Code { at: p.at, hash: Some(p.code_hash) }, blank: None, table: None });
    }
    Ok(Plan { pieces, again: Again::Same, urgent: false, weighed: Weighed::NoneMayFail, by: who.by.clone() })
}

pub const NEEDED: [Contract; 6] = [Contract::Deployer, Contract::Clock, Contract::Wallet, Contract::Ledger, Contract::Company, Contract::Book];

pub fn homes(charter: &Charter) -> Homes {
    expected(charter, CURRENT)
}

pub fn calldata(charter: &Charter) -> R<Vec<u8>> {
    let s = &charter.said.schedule;
    let holders = charter.said.holders.iter().map(|h| Val::Tuple(vec![h.holder.val(), h.seats.val()])).collect();
    call::with(sol::company::FOUND, &[charter.hash.val(), charter.seats.val(), s.window().val(), s.offset().val(), (&s.words()).val(), Val::Arr(holders)])
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Standing {
    pub proxy: bool,
    pub founded: bool,
    pub book: bool,
}

impl Standing {
    pub fn whole(&self) -> bool {
        self.founded && self.book
    }
}

pub fn standing(net: &Net, charter: &Charter, at: At) -> Result<Standing, Unread> {
    let h = homes(charter);
    let has = |who: &Addr| match view::code(net, who, at) {
        Said::Yes(..) | Said::One(_) => Ok(true),
        Said::No(..) => Ok(false),
        Said::Unread(f) => Err(f),
    };
    let proxy = has(&h.at)?;
    if !proxy {
        return Ok(Standing { proxy, founded: false, book: false });
    }
    let mut b = Batch::default();
    let (salt, hash) = (b.put(v::founding_salt(&h.at)), b.put(v::charter_hash(&h.at)));
    let a = b.go(net, at);
    let founded = match (a.firm(&salt), a.firm(&hash)) {
        (Read::Is(s), Read::Is(c)) => s == charter.founding() && c == charter.hash,
        _ => return Err(Unread::Endpoint("malformed 代理在而读不出它的创立盐".into())),
    };
    Ok(Standing { proxy, founded, book: has(&h.organs.book)? })
}

#[derive(Clone, Debug, PartialEq)]
pub enum Next {
    Stands(Homes),
    Send(Plan),
    Short(Short),
    OtherChain,
}

pub fn next(net: &Net, ground: &Presence, charter: &Charter, who: &Sender, at: At) -> R<Next> {
    crate::mark::mark(crate::mark::FEATURE);
    if charter.said.chain != net.chain() || who.chain != net.chain() {
        return Ok(Next::OtherChain);
    }
    let h = homes(charter);
    if let Err(short) = ground.need(&NEEDED) {
        return Ok(Next::Short(short));
    }
    let s = match standing(net, charter, at) {
        Ok(s) if s.whole() => return Ok(Next::Stands(h)),
        Ok(s) => s,
        Err(f) => return Ok(Next::Short(Short::Unread(f))),
    };
    let founding = charter.founding();
    let mut pieces = Vec::new();
    let mut put = |to: Addr, data: Vec<u8>, may_fail, act: &str, proof| pieces.push(Piece { to, data, may_fail, key: who.key(act, &[hex_of(&h.at)]), proof, blank: None, table: None });
    if !s.proxy {
        put(law::PUBLIC_DEPLOYER_BYTES, [&founding[..], &proxy_initcode(&h.generation.company.at)].concat(), false, "place", Proof::Code { at: h.at, hash: h.generation.company.proxy_code_hash });
    }
    if !s.founded {
        put(h.at, calldata(charter)?, true, "found", Proof::Founded { company: h.at, salt: founding, charter: charter.hash });
    }
    if !s.book {
        put(h.generation.book.at, call::with(sol::book::OPEN, &[h.at.val()])?, false, "open", opened(&h));
    }
    let plan = Plan { pieces, again: Again::Same, urgent: false, weighed: Weighed::AsSent, by: who.by.clone() };
    let together = ground.there(Contract::Multicall);
    Ok(Next::Send(if together { plan } else { Plan { pieces: plan.pieces[..1].to_vec(), ..plan } }))
}

pub fn goes_on(before: &Plan, after: &Next) -> bool {
    matches!(after, Next::Send(p) if p.pieces.len() < before.pieces.len() || p.pieces[0].key != before.pieces[0].key)
}

pub fn is_told(charter: &Charter, r: &chelek_chain::txs::Receipt) -> bool {
    let h = homes(charter);
    crate::plan::Told { at: h.at, event: sol::FOUNDED, topics: vec![charter.hash] }.is_in(r)
}
