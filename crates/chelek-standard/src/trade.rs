use chelek_chain::act::Doing;
use chelek_chain::send::{Again, DeedKey};
use chelek_chain::txs::Receipt;
use chelek_chain::view;
use chelek_chain::{At, Net};
use chelek_literals::gas;
use chelek_literals::trace::{mark, Feature};
use chelek_literals::u256::U256;
use chelek_rules::action::{Action, BookAct, Terms, TokenAct, UpperAct};
use chelek_rules::motion::Recorded;
use chelek_rules::read::Read;

use crate::act::{encode, Homes, Known};
use crate::ask::{by_two, firm, known, one};
use crate::fault::{Fault, R};
use crate::hexes::hex_of;
use crate::market::{lock, OpenBook, Side};
use crate::plan::{says, Proof, Way};
use crate::sol::{book as b, Ev};
use crate::views::{book, company as v};

pub const GATE_MARKET: &str = "market";
pub const GATE_RECORDS: &str = "records";
pub const GATE_RECEIPT: &str = "receipt";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Once {
    Release(u64),
    Thaw(u64),
    Collect(u64),
    Unlock(u64),
    Withdraw(u64),
    Mint(u64),
}

impl Once {
    pub fn of(a: &BookAct) -> Option<Once> {
        let n = |x: &U256| if let [n, 0, 0, 0] = x.0 { Some(n) } else { None };
        Some(match a {
            BookAct::Release { freeze, .. } => Once::Release(n(freeze)?),
            BookAct::Thaw { freeze } => Once::Thaw(n(freeze)?),
            BookAct::Collect { lock, .. } => Once::Collect(n(lock)?),
            BookAct::Unlock { lock } => Once::Unlock(n(lock)?),
            BookAct::Withdraw { bid } => Once::Withdraw(n(bid)?),
            BookAct::Mint { proposal, .. } => Once::Mint(n(proposal)?),
            _ => return None,
        })
    }

    fn word(self) -> &'static str {
        match self {
            Once::Release(_) => "release",
            Once::Thaw(_) => "thaw",
            Once::Collect(_) => "collect",
            Once::Unlock(_) => "unlock",
            Once::Withdraw(_) => "take-back",
            Once::Mint(_) => "mint",
        }
    }

    fn event(self) -> (Ev, u64) {
        match self {
            Once::Release(n) => (b::EV_RELEASED, n),
            Once::Thaw(n) => (b::EV_THAWED, n),
            Once::Collect(n) => (b::EV_COLLECTED, n),
            Once::Unlock(n) => (b::EV_UNLOCKED, n),
            Once::Withdraw(n) => (b::EV_WITHDRAWN, n),
            Once::Mint(n) => (b::EV_MINT_FIRED, n),
        }
    }

    pub fn told(self, net: &Net, h: &Homes, r: &Receipt, later: &dyn Fn() -> Option<At>) -> Option<bool> {
        let seen = |ev: Ev, n: u64| r.logs.iter().any(|l| l.address == h.organs.book && l.topics.first() == Some(&ev.topic0()) && l.topics.get(1) == Some(&U256::from_u64(n).to_be()));
        let (ev, n) = self.event();
        if !r.ok || !seen(ev, n) {
            return Some(false);
        }
        let Once::Release(freeze) = self else { return Some(true) };
        let slot = firm(view::slot(net, &h.organs.book, h.generation.slots.tied(freeze), later()?));
        match U256::from_be(slot.known()?).0 {
            [0, 0, 0, 0] => Some(true),
            [n, 0, 0, 0] => Some(seen(b::EV_COLLECTED, n)),
            _ => None,
        }
    }

    pub fn stood(self, doing: &Doing, net: &Net, h: &Homes, at: At) -> Option<bool> {
        let side = Side { net, doing, homes: *h, at };
        let ended = |i: u64, moved: bool| match side.freeze(i) {
            Read::Is(None) => Some(false),
            Read::Is(Some(f)) if f.live => Some(false),
            Read::Is(Some(f)) => f.moved.known().map(|m| *m == moved),
            _ => None,
        };
        let of_lock = |i: u64, paid: bool| match lock(net, h, i, at) {
            Read::Is(None) => Some(false),
            Read::Is(Some(k)) => Some(!k.lock.live && k.lock.paid == paid),
            _ => None,
        };
        match self {
            Once::Release(i) => ended(i, true),
            Once::Thaw(i) => ended(i, false),
            Once::Collect(i) => of_lock(i, true),
            Once::Unlock(i) => of_lock(i, false),
            Once::Withdraw(i) => match known(one(net, book::bid_of(&h.organs.book, U256::from_u64(i)), at)) {
                Read::Is((who, ..)) if who != [0; 20] => Some(false),
                Read::Is(_) => side.withdrawn(i).known().copied(),
                _ => None,
            },
            Once::Mint(i) => known(one(net, v::proposal_of(&h.at, U256::from_u64(i)), at)).known().map(|p| p.record.state == Recorded::Executed),
        }
    }

    pub fn by_two(self, net: &Net, h: &Homes, at: At) -> bool {
        let (o, id) = (&h.organs.book, U256::from_u64(self.event().1));
        match self {
            Once::Release(_) | Once::Thaw(_) => by_two(&one(net, book::freeze_of(o, id), at)),
            Once::Collect(_) | Once::Unlock(_) => by_two(&one(net, book::lock_of(o, id), at)),
            Once::Withdraw(_) => by_two(&one(net, book::bid_of(o, id), at)),
            Once::Mint(_) => by_two(&one(net, v::proposal_of(&h.at, id), at)),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Table {
    Booking,
    Release { signers: u64 },
    Mint { signers: u64 },
    Collect { signers: u64 },
}

impl Table {
    pub fn gas(self, pays: bool) -> u64 {
        match self {
            Table::Booking => gas::BOOKING_CAPPED,
            Table::Release { signers } => gas::receipt(if pays { gas::Receipt::ReleasePaying } else { gas::Receipt::Release }, signers),
            Table::Mint { signers } => gas::receipt(if pays { gas::Receipt::MintPaying } else { gas::Receipt::Mint }, signers),
            Table::Collect { signers } => gas::receipt(gas::Receipt::Collect, signers),
        }
    }
}

pub fn table(a: &Action) -> Option<Table> {
    match a {
        Action::Upper { act: UpperAct::Book { .. }, .. } => Some(Table::Booking),
        Action::UpperBook { act, .. } => match act {
            BookAct::Release { sigs, .. } => Some(Table::Release { signers: sigs.len() as u64 }),
            BookAct::Mint { sigs, .. } => Some(Table::Mint { signers: sigs.len() as u64 }),
            BookAct::Collect { sigs, .. } => Some(Table::Collect { signers: sigs.len() as u64 }),
            _ => None,
        },
        _ => None,
    }
}

const BLANK: u8 = 0xff;

pub fn blank(a: &Action) -> Option<Action> {
    let Action::UpperBook { company, act } = a else { return None };
    let hidden = |sigs: &[Vec<u8>]| (!sigs.is_empty()).then(|| sigs.iter().map(|s| vec![BLANK; s.len()]).collect::<Vec<_>>());
    let act = match act {
        BookAct::Release { freeze, sigs } => BookAct::Release { freeze: *freeze, sigs: hidden(sigs)? },
        BookAct::Collect { lock, sigs } => BookAct::Collect { lock: *lock, sigs: hidden(sigs)? },
        BookAct::Mint { proposal, sigs } => BookAct::Mint { proposal: *proposal, sigs: hidden(sigs)? },
        _ => return None,
    };
    Some(Action::UpperBook { company: *company, act })
}

pub(crate) fn in_hand(a: &Action, at: &Known, key: &DeedKey) -> R<Option<Action>> {
    let Action::UpperBook { company, act: act @ (BookAct::Release { sigs, .. } | BookAct::Collect { sigs, .. } | BookAct::Mint { sigs, .. }) } = a else { return Ok(None) };
    let Some(named) = Once::of(act).and_then(|what| at.named.iter().find(|n| n.is_of(company, what))) else {
        if sigs.is_empty() {
            return Ok(None);
        }
        return Err(Fault::Precheck { gate: GATE_RECEIPT, why: "这一件的签收人名单还没有读到:签收先不给节点看".into() });
    };
    let causes = named.wrong(sigs);
    if causes.is_empty() {
        let bare = |act: BookAct| Action::UpperBook { company: *company, act };
        return Ok(match act {
            BookAct::Mint { proposal, .. } if named.asks_none() => Some(bare(BookAct::Mint { proposal: *proposal, sigs: Vec::new() })),
            _ => None,
        });
    }
    let hidden = blank(a);
    if named.done() {
        return Ok(hidden);
    }
    Err(Fault::Receipt { key: key.clone(), blank: encode(hidden.as_ref().unwrap_or(a), at)?, causes })
}

pub fn shut() -> Fault {
    Fault::Precheck { gate: GATE_MARKET, why: "这家公司在这条链上的交易簿没有开着:先开簿,再发款与授权".into() }
}

pub(crate) fn surely(book: &OpenBook) -> R<&OpenBook> {
    if book.sure() { Ok(book) } else { Err(by_one()) }
}

fn by_one() -> Fault {
    Fault::Precheck { gate: GATE_MARKET, why: "这家公司在这条链上的交易簿只有一处答:钱与席位先不放进去".into() }
}

pub(crate) fn hold(book: &OpenBook, a: &BookAct) -> Way {
    let deal = if let BookAct::Freeze { deal, .. } = a { hex_of(deal) } else { String::new() };
    Way { act: "hold", rest: vec![says(&book.at()), deal], again: Again::Same, urgent: false, proof: Proof::Whole }
}

pub(crate) fn way(h: &Homes, a: &BookAct, book: Option<&OpenBook>) -> R<Way> {
    mark(Feature::A5);
    let book = book.filter(|b| b.at() == h.organs.book).ok_or_else(shut)?;
    let at = says(&book.at());
    let again = |act, rest: Vec<String>| Way { act, rest: [vec![at.clone()], rest].concat(), again: Again::Another, urgent: false, proof: Proof::Whole };
    if let Some(what) = Once::of(a) {
        let (_, n) = what.event();
        return Ok(Way { act: what.word(), rest: vec![at, n.to_string()], again: Again::Same, urgent: false, proof: Proof::Once { homes: *h, what } });
    }
    surely(book)?;
    Ok(match a {
        BookAct::Bid { subscribes, token, price, seats, payer, terms, .. } => {
            let signers = match terms {
                Terms::Posted(_) if book.alone() != Some(true) => {
                    let why = if book.alone().is_some() { "公司登记着别的链:没有签收人的单收得进款而成交不了" } else { "公司登记着哪几条链没有读到" };
                    return Err(Fault::Precheck { gate: GATE_RECORDS, why: why.into() });
                }
                Terms::Posted(_) => String::new(),
                Terms::Signers(s) => s.iter().map(says).collect::<Vec<_>>().join(","),
            };
            let (seats, price) = (seats.to_dec(), price.to_dec());
            again(if *subscribes { "subscribe" } else { "bid" }, vec![says(token), says(payer), seats, price, signers])
        }
        BookAct::Sell { bids, .. } => {
            let mut ids = bids.clone();
            ids.sort_by(U256::cmp_u);
            ids.dedup();
            again("sell", vec![ids.iter().map(U256::to_dec).collect::<Vec<_>>().join(",")])
        }
        BookAct::SellAcross { bid, .. } => again("sell-across", vec![bid.to_dec()]),
        BookAct::Freeze { .. } => return Err(Fault::Form("seats of another chain go on hold only for a trade whose money is final".into())),
        _ => return Err(Fault::Form("a number no order, lock, hold or proposal has".into())),
    })
}

pub fn first(book: &OpenBook, a: &BookAct) -> Option<Action> {
    if !book.sure() {
        return None;
    }
    let (company, spender) = (book.company(), book.at());
    let seats = |seats: &U256| Some(Action::Upper { company, act: UpperAct::ApproveSeats { operator: spender, seats: *seats } });
    match a {
        BookAct::Bid { token, price, seats, .. } => Some(Action::Token { token: *token, act: TokenAct::Approve { spender, amount: price.mul_wide(seats).narrow()? } }),
        BookAct::Sell { seats: n, .. } | BookAct::SellAcross { seats: n, .. } | BookAct::Freeze { seats: n, .. } => seats(n),
        _ => None,
    }
}
