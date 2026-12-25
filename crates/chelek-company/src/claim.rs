use chelek_chain::multi::Ask;
use chelek_chain::{At, Net};
use chelek_literals::gas;
use chelek_literals::u256::U256;
use chelek_rules::action::{Action, UpperAct};
use chelek_rules::read::Read;
use chelek_standard::act::{encode, Homes, Known};
use chelek_standard::ask::{Addr, Batch};
use chelek_standard::views::company as v;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Claimable {
    pub coin: Addr,
    pub booked_first: bool,
    pub rows: Vec<(Addr, Read<U256>)>,
}

fn booking(h: &Homes, coin: Addr) -> Option<Ask> {
    let k = Known { others: vec![*h], ..Known::default() };
    let c = encode(&Action::Upper { company: h.at, act: UpperAct::Book { token: coin } }, &k).ok()?;
    Some(Ask { to: c.to, data: c.data, gas: gas::BOOKING_CAPPED })
}

pub fn claimable(net: &Net, h: &Homes, coin: Addr, who: &[Addr], at: At) -> Claimable {
    crate::mark::mark(crate::mark::FEATURE);
    let mut b = Batch::default();
    let slots: Vec<_> = who.iter().map(|w| (*w, b.put(v::attributed(&h.at, *w, coin)))).collect();
    let first: Vec<Ask> = booking(h, coin).into_iter().collect();
    let (booked_first, a) = b.after(net, &first, at);
    Claimable { coin, booked_first, rows: slots.iter().map(|(w, s)| (*w, a.known(s))).collect() }
}
