use chelek_chain::txs::Receipt;
use chelek_literals::u256::U256;
use chelek_proposal::{Call, Propose};
use chelek_rules::action::{Action, BookAct, OwnAct, UpperAct};
use chelek_rules::motion::Organs;

use crate::act::{decode, encode, Homes, Known};
use crate::ask::Addr;
use crate::fault::Fault;
use crate::sol;
use crate::trade;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Unfit {
    OwnContract { place: usize, holder: Addr },
    Nested { call: usize, place: usize, holder: Addr },
    Unwritten { call: usize, why: Fault },
}

fn into_its_own(p: &Propose, at: &Addr, o: &Organs) -> Option<(usize, Addr)> {
    p.act.issue.iter().enumerate().find(|(_, e)| [*at, o.wallet, o.ledger].contains(&e.holder)).map(|(i, e)| (i, e.holder))
}

fn sells_nothing_blind(call: usize, company: &Addr, act: &BookAct, known: &Known) -> Result<(), Unfit> {
    let book = known.books.iter().find(|b| b.company() == *company);
    let why = match act {
        BookAct::Bid { .. } | BookAct::Sell { .. } | BookAct::SellAcross { .. } => trade::way(&known.home(company), act, book).err(),
        BookAct::Freeze { .. } => book.ok_or_else(trade::shut).and_then(trade::surely).err(),
        _ => None,
    };
    why.map_or(Ok(()), |why| Err(Unfit::Unwritten { call, why }))
}

fn fits(call: usize, a: &Action, known: &Known) -> Result<(), Unfit> {
    if let Action::UpperBook { company, act } = a {
        return sells_nothing_blind(call, company, act, known);
    }
    let (company, act) = match a {
        Action::Upper { company, act } => (*company, act),
        Action::Own(OwnAct::Locked(act)) => (known.own.map(|h| h.at).unwrap_or_default(), &**act),
        _ => return Ok(()),
    };
    let UpperAct::Propose(p) = act else { return Ok(()) };
    match into_its_own(p, &company, &known.home(&company).organs) {
        Some((place, holder)) => Err(Unfit::Nested { call, place, holder }),
        None => Ok(()),
    }
}

pub fn drafted(actions: &[Action], known: &Known) -> Result<Vec<Call>, Unfit> {
    actions
        .iter()
        .enumerate()
        .map(|(i, a)| {
            fits(i, a, known)?;
            encode(a, known).map_err(|why| Unfit::Unwritten { call: i, why })
        })
        .collect()
}

pub fn post(homes: &Homes, p: &Propose, known: &Known) -> Result<Action, Unfit> {
    if let Some((place, holder)) = into_its_own(p, &homes.at, &homes.organs) {
        return Err(Unfit::OwnContract { place, holder });
    }
    for (i, c) in p.act.calls.iter().enumerate() {
        fits(i, &decode(c, known), known)?;
    }
    Ok(Action::Upper { company: homes.at, act: UpperAct::Propose(Box::new(p.clone())) })
}

pub fn posted(homes: &Homes, r: &Receipt) -> Option<U256> {
    let l = r.logs.iter().find(|l| l.address == homes.at && l.topics.first() == Some(&sol::company::EV_PROPOSED.topic0()))?;
    l.topics.get(1).map(U256::from_be)
}
