use chelek_chain::act::Doing;
use chelek_chain::fault::Fault as Unread;
use chelek_chain::multi;
use chelek_chain::send::{Again, Deed, DeedKey, Veiled};
use chelek_chain::txs::Receipt;
use chelek_chain::view::{self, Said};
use chelek_chain::{deploy, At, Net};
use chelek_literals::law;
use chelek_literals::standard::{CURRENT, SUCCESSION};
use chelek_literals::u256::U256;
use chelek_proposal::Call;
use chelek_rules::action::{Action, BookAct, CopiesAct, SuccessionAct, TokenAct, UpperAct, WalletAct};
use chelek_rules::motion::Recorded;
use chelek_rules::read::Read;

use crate::act::{encode, Homes, Known};
use crate::ask::{by_two, firm, known, one, Addr, Question};
use crate::fault::{Fault, R};
use crate::hexes::hex_of;
use crate::market::Settled;
use crate::present::code_hash;
use crate::sol::{self, Ev};
use crate::succession;
use crate::trade::{self, Once, Table};
use crate::views::{company as v, copies, token};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Told {
    pub at: Addr,
    pub event: Ev,
    pub topics: Vec<[u8; 32]>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Quiet {
    NothingOwed { company: Addr, ledger: Addr, holder: Addr, token: Addr },
    NothingStray { company: Addr, token: Addr },
    NothingToBook { company: Addr, ledger: Addr, token: Addr },
}

impl Quiet {
    fn is_so(&self, net: &Net, at: At) -> Option<bool> {
        let n = |q: Question<U256>| known(one(net, q, at)).known().copied();
        let booked = |company: &Addr, ledger: &Addr, t: &Addr| Some(!n(token::balance(t, *ledger))?.cmp_u(&n(v::owed(company, *t))?).is_gt());
        match self {
            Quiet::NothingOwed { company, ledger, holder, token: t } => Some(n(v::attributed(company, *holder, *t))?.is_zero() && booked(company, ledger, t)?),
            Quiet::NothingStray { company, token: t } => Some(n(token::balance(t, *company))?.is_zero()),
            Quiet::NothingToBook { company, ledger, token: t } => booked(company, ledger, t),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Stands {
    State { company: Addr, id: U256, is: Recorded },
    Affirmed { company: Addr, id: U256, by: Addr },
    Consented { company: Addr, id: U256, by: Addr },
}

impl Stands {
    fn now(&self, net: &Net, at: At) -> Option<Recorded> {
        let Stands::State { company, id, .. } = self else { return None };
        known(one(net, v::proposal_of(company, *id), at)).known().map(|p| p.record.state)
    }

    fn is_so(&self, net: &Net, at: At) -> Option<bool> {
        match self {
            Stands::State { is, .. } => self.now(net, at).map(|state| state == *is),
            Stands::Affirmed { company, id, by } => known(one(net, v::has_affirmed(company, *id, *by), at)).known().copied(),
            Stands::Consented { company, id, by } => known(one(net, v::issue_consented(company, *id, *by), at)).known().copied(),
        }
    }

    fn by_two(&self, net: &Net, at: At) -> bool {
        match self {
            Stands::State { company, id, .. } => by_two(&one(net, v::proposal_of(company, *id), at)),
            Stands::Affirmed { company, id, by } => by_two(&one(net, v::has_affirmed(company, *id, *by), at)),
            Stands::Consented { company, id, by } => by_two(&one(net, v::issue_consented(company, *id, *by), at)),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Proof {
    Whole,
    Event(Told),
    EventOrStands { event: Told, stands: Stands },
    EventOrQuiet { event: Told, quiet: Quiet },
    Code { at: Addr, hash: Option<&'static str> },
    Once { homes: Homes, what: Once },
    Founded { company: Addr, salt: [u8; 32], charter: [u8; 32] },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Piece {
    pub to: Addr,
    pub data: Vec<u8>,
    pub may_fail: bool,
    pub key: DeedKey,
    pub proof: Proof,
    pub blank: Option<Vec<u8>>,
    pub table: Option<Table>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Weighed {
    AsSent,
    NoneMayFail,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Plan {
    pub pieces: Vec<Piece>,
    pub again: Again,
    pub urgent: bool,
    pub weighed: Weighed,
    pub by: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Sender {
    pub from: Addr,
    pub chain: u64,
    pub by: String,
}

impl Sender {
    pub fn key(&self, act: &str, rest: &[String]) -> DeedKey {
        DeedKey::new(&self.from, self.chain, act, rest)
    }
}

fn topic(a: &Addr) -> [u8; 32] {
    chelek_chain::logs::indexed(a)
}

fn number(n: U256) -> [u8; 32] {
    n.to_be()
}

impl Told {
    pub fn is_in(&self, r: &Receipt) -> bool {
        r.logs.iter().any(|l| l.address == self.at && l.topics.first() == Some(&self.event.topic0()) && l.topics.get(1..).is_some_and(|t| t.starts_with(&self.topics)))
    }
}

impl Proof {
    fn stood(&self, doing: &Doing, net: &Net, at: At) -> Option<bool> {
        match self {
            Proof::Once { homes, what } => what.stood(doing, net, homes, at),
            Proof::EventOrStands { stands, .. } => stands.is_so(net, at),
            _ => Some(false),
        }
    }

    fn settled(&self, doing: &Doing, net: &Net, at: At) -> Option<bool> {
        self.stood(doing, net, at).filter(|done| {
            *done
                || match self {
                    Proof::Once { homes, what } => what.by_two(net, homes, at),
                    Proof::EventOrStands { stands, .. } => stands.by_two(net, at),
                    _ => true,
                }
        })
    }
}

impl Plan {
    fn gathered(&self, loose: Option<bool>, blank: bool) -> Vec<u8> {
        let data = |p: &Piece| if blank { p.blank.clone().unwrap_or_else(|| p.data.clone()) } else { p.data.clone() };
        multi::aggregate3(&self.pieces.iter().map(|p| multi::Piece { to: p.to, may_fail: loose.unwrap_or(p.may_fail), data: data(p) }).collect::<Vec<_>>())
    }

    pub fn shows_a_receipt(&self) -> bool {
        self.pieces.iter().any(|p| p.blank.is_some())
    }

    pub fn deed(&self) -> R<Deed> {
        if self.shows_a_receipt() {
            return Err(Fault::Form("this carries a receipt: it is quoted from the table and shown to no node until it is confirmed".into()));
        }
        self.whole()
    }

    pub fn veiled(&self, pays: bool) -> R<Veiled> {
        let blank = match self.pieces.as_slice() {
            [one] => one.blank.clone().unwrap_or_default(),
            _ => self.gathered(None, true),
        };
        let weights: Option<Vec<u64>> = self.pieces.iter().map(|p| p.table.map(|t| t.gas(pays))).collect();
        let weights = weights.ok_or_else(|| Fault::Form("one of these is in no table of what a receipt's transaction costs".into()))?;
        Ok(Veiled::new(self.whole()?, blank, weights.iter().sum())?)
    }

    fn whole(&self) -> R<Deed> {
        let (to, data, strict) = match self.pieces.as_slice() {
            [] => return Err(Fault::Form("nothing to send".into())),
            [one] => (one.to, one.data.clone(), None),
            _ => {
                let mc = deploy::multicall3().ok_or_else(|| Fault::Form("no contract gathers calls on this chain".into()))?;
                (mc, self.gathered(None, false), (self.weighed == Weighed::NoneMayFail).then(|| self.gathered(Some(false), false)))
            }
        };
        Ok(Deed { to, value: 0, data, strict, keys: self.pieces.iter().map(|p| p.key.clone()).collect(), again: self.again, urgent: self.urgent, by: self.by.clone() })
    }

    pub fn apart(&self) -> Vec<Plan> {
        self.pieces.iter().map(|p| Plan { pieces: vec![p.clone()], ..self.clone() }).collect()
    }

    pub fn already(&self, doing: &Doing, net: &Net, at: At) -> Option<bool> {
        self.pieces.iter().map(|p| p.proof.settled(doing, net, at)).try_fold(true, |all, x| Some(all && x?))
    }

    pub fn stands(&self, net: &Net, at: At) -> Vec<(DeedKey, Recorded)> {
        self.pieces.iter().filter_map(|p| if let Proof::EventOrStands { stands, .. } = &p.proof { Some((p.key.clone(), stands.now(net, at)?)) } else { None }).collect()
    }

    pub fn left(&self, doing: &Doing, net: &Net, at: At) -> Option<(Plan, Vec<DeedKey>)> {
        let (mut pieces, mut done) = (Vec::new(), Vec::new());
        for p in &self.pieces {
            if p.proof.stood(doing, net, at)? { done.push(p.key.clone()) } else { pieces.push(p.clone()) }
        }
        Some((Plan { pieces, ..self.clone() }, done))
    }

    pub fn did(&self, doing: &Doing, net: &Net, r: &Receipt, key: &DeedKey) -> Option<bool> {
        let p = self.pieces.iter().find(|p| p.key == *key)?;
        let later = || view::height(net).ok().filter(|at| at.block() >= r.block);
        if let Proof::Once { homes, what } = &p.proof {
            return match what.told(net, homes, r, &later) {
                Some(true) => Some(true),
                Some(false) => p.proof.settled(doing, net, later()?),
                None => None,
            };
        }
        if let Proof::EventOrStands { event, .. } = &p.proof {
            return if r.ok && event.is_in(r) { Some(true) } else { p.proof.settled(doing, net, later()?) };
        }
        if !r.ok {
            return Some(false);
        }
        match &p.proof {
            Proof::Once { .. } | Proof::EventOrStands { .. } => None,
            Proof::Whole => (r.to == Some(p.to)).then_some(true),
            Proof::Event(e) => Some(e.is_in(r)),
            Proof::EventOrQuiet { event, .. } if event.is_in(r) => Some(true),
            Proof::EventOrQuiet { quiet, .. } => quiet.is_so(net, later()?),
            Proof::Code { at, hash } => match view::code(net, at, later()?) {
                Said::Yes(c, _) | Said::One(c) => Some(hash.is_none_or(|h| code_hash(&c) == h)),
                Said::No(..) => Some(false),
                Said::Unread(_) => None,
            },
            Proof::Founded { company, salt, charter } => {
                let at = later()?;
                let (Read::Is(s), Read::Is(c)) = (firm(one(net, v::founding_salt(company), at)), firm(one(net, v::charter_hash(company), at))) else { return None };
                Some(s == *salt && c == *charter)
            }
        }
    }

    pub fn each_tried(&self, net: &Net, from: &Addr, at: At) -> Vec<(DeedKey, Result<Tried, Unread>)> {
        if self.shows_a_receipt() {
            return self.pieces.iter().map(|p| (p.key.clone(), Err(unshown()))).collect();
        }
        let whole = |got: Result<Vec<Tried>, Unread>| self.pieces.iter().enumerate().map(|(i, p)| (p.key.clone(), got.clone().and_then(|g| g.get(i).cloned().ok_or_else(short)))).collect();
        if let [p] = self.pieces.as_slice() {
            let deed = Deed { to: p.to, value: 0, data: p.data.clone(), strict: None, keys: Vec::new(), again: self.again, urgent: false, by: String::new() };
            return whole(match view::preview(net, from, &deed, at) {
                Said::Yes(..) | Said::One(_) => Ok(vec![Tried::Goes]),
                Said::No(r, _) => Ok(vec![Tried::Refused(r.data)]),
                Said::Unread(f) => Err(f),
            });
        }
        let Some(mc) = deploy::multicall3() else { return whole(Err(Unread::Usage("no contract gathers calls on this chain".into()))) };
        whole(match view::call(net, &mc, &self.gathered(Some(true), false), at) {
            Said::Yes(b, _) | Said::One(b) => tried(&b).ok_or_else(short),
            Said::No(r, _) => Err(Unread::Execution(format!("reverted {}", r.said))),
            Said::Unread(f) => Err(f),
        })
    }

    pub fn why_undone(&self, net: &Net, from: &Addr, landed: u64) -> Vec<(DeedKey, Result<Vec<u8>, Unread>)> {
        let all = |got: Result<Vec<Tried>, Unread>| {
            let of = |i: usize| match got.as_ref().map(|g| g.get(i)) {
                Ok(Some(Tried::Refused(data))) => Ok(data.clone()),
                Ok(Some(Tried::Goes)) => Err(Unread::Unread("landed 照上一块末了的状态它是成的:原因未读到".into())),
                Ok(None) => Err(short()),
                Err(f) => Err(f.clone()),
            };
            self.pieces.iter().enumerate().map(|(i, p)| (p.key.clone(), of(i))).collect()
        };
        if self.shows_a_receipt() {
            return all(Err(unshown()));
        }
        let ask = |to: Addr, data: Vec<u8>| Deed { to, value: 0, data, strict: None, keys: Vec::new(), again: self.again, urgent: false, by: String::new() };
        if let [p] = self.pieces.as_slice() {
            return all(match view::preview_before(net, from, &ask(p.to, p.data.clone()), landed) {
                Said::Yes(..) | Said::One(_) => Ok(vec![Tried::Goes]),
                Said::No(r, _) => Ok(vec![Tried::Refused(r.data)]),
                Said::Unread(f) => Err(f),
            });
        }
        let Some(mc) = deploy::multicall3() else { return all(Err(Unread::Usage("no contract gathers calls on this chain".into()))) };
        all(match view::preview_before(net, from, &ask(mc, self.gathered(Some(true), false)), landed) {
            Said::Yes(b, _) | Said::One(b) => tried(&b).ok_or_else(short),
            Said::No(r, _) => Err(Unread::Execution(format!("reverted {}", r.said))),
            Said::Unread(f) => Err(f),
        })
    }
}

fn unshown() -> Unread {
    Unread::Unread("receipt 带签收的调用不拿去试跑".into())
}

fn short() -> Unread {
    Unread::Endpoint("malformed 合笔的试跑答不全".into())
}

fn tried(b: &[u8]) -> Option<Vec<Tried>> {
    Some(multi::results(b)?.into_iter().map(|(ok, data)| if ok { Tried::Goes } else { Tried::Refused(data) }).collect())
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Tried {
    Goes,
    Refused(Vec<u8>),
}

pub(crate) fn says(a: &Addr) -> String {
    hex_of(a)
}

pub(crate) struct Way {
    pub act: &'static str,
    pub rest: Vec<String>,
    pub again: Again,
    pub urgent: bool,
    pub proof: Proof,
}

fn event(at: Addr, event: Ev, topics: Vec<[u8; 32]>) -> Proof {
    Proof::Event(Told { at, event, topics })
}

fn stood(company: &Addr, ev: Ev, topics: Vec<[u8; 32]>, stands: Stands) -> Proof {
    Proof::EventOrStands { event: Told { at: *company, event: ev, topics }, stands }
}

fn or(at: Addr, ev: Ev, topics: Vec<[u8; 32]>, quiet: Quiet) -> Proof {
    Proof::EventOrQuiet { event: Told { at, event: ev, topics }, quiet }
}

fn of_upper(h: &Homes, a: &UpperAct, from: &Addr) -> Way {
    use sol::company as s;
    let (c, company) = (h.at, &h.at);
    let once = |act, id: &U256, proof| Way { act, rest: vec![says(company), id.to_dec()], again: Again::Same, urgent: false, proof };
    let state = |ev, id: &U256, is| stood(company, ev, vec![number(*id)], Stands::State { company: c, id: *id, is });
    let more = |act, rest: Vec<String>, proof| Way { act, rest: [vec![says(company)], rest].concat(), again: Again::Another, urgent: false, proof };
    let owed = |act, whose: &Addr, t: &Addr| more(act, vec![says(t), says(whose)], or(c, s::EV_WITHDRAWN, vec![topic(whose), topic(t)], Quiet::NothingOwed { company: c, ledger: h.organs.ledger, holder: *whose, token: *t }));
    match a {
        UpperAct::Propose(p) => more("propose", vec![hex_of(&p.file_hash)], Proof::Whole),
        UpperAct::Affirm { id } => once("affirm", id, stood(company, s::EV_AFFIRMED, vec![number(*id), topic(from)], Stands::Affirmed { company: c, id: *id, by: *from })),
        UpperAct::Object { id } => Way { urgent: true, ..once("object", id, state(s::EV_OBJECTED, id, Recorded::Objected)) },
        UpperAct::ObjectUpstream { upper, id, .. } => Way { act: "object", rest: vec![says(upper), id.to_dec()], again: Again::Same, urgent: true, proof: stood(upper, s::EV_OBJECTED, vec![number(*id)], Stands::State { company: *upper, id: *id, is: Recorded::Objected }) },
        UpperAct::Execute { id } => once("execute", id, state(s::EV_EXECUTED, id, Recorded::Executed)),
        UpperAct::Finalize { id } => once("finalize", id, state(s::EV_FINALIZED, id, Recorded::Final)),
        UpperAct::ConsentIssue { id } => once("consent", id, stood(company, s::EV_ISSUE_CONSENTED, vec![number(*id), topic(from)], Stands::Consented { company: c, id: *id, by: *from })),
        UpperAct::Dismiss { manager } => more("dismiss", vec![says(manager)], Proof::Whole),
        UpperAct::BindWallet { .. } => more("bind", Vec::new(), Proof::Whole),
        UpperAct::AcceptFunding { holder } => more("accept", vec![says(holder)], Proof::Whole),
        UpperAct::ApproveSeats { operator, .. } => more("approve-seats", vec![says(operator)], Proof::Whole),
        UpperAct::TransferSeats { to, .. } => more("transfer-seats", vec![says(to)], Proof::Whole),
        UpperAct::TransferSeatsFrom { from: whose, to, .. } if to == from => more("take-over", vec![says(whose)], Proof::Whole),
        UpperAct::TransferSeatsFrom { from: whose, to, .. } => more("transfer-seats", vec![says(whose), says(to)], Proof::Whole),
        UpperAct::HoldSeats { from: whose, .. } => more("hold-seats", vec![says(whose)], Proof::Whole),
        UpperAct::ReleaseSeats { from: whose, to, .. } => more("release-seats", vec![says(whose), says(to)], Proof::Whole),
        UpperAct::Book { token: t } => more("book", vec![says(t)], or(c, s::EV_BOOKED, vec![topic(t)], Quiet::NothingToBook { company: c, ledger: h.organs.ledger, token: *t })),
        UpperAct::Rescue { token: t } => more("rescue", vec![says(t)], or(c, s::EV_RESCUED, vec![topic(t)], Quiet::NothingStray { company: c, token: *t })),
        UpperAct::Withdraw { token: t } => owed("withdraw", from, t),
        UpperAct::WithdrawFor { holder, token: t } => owed("withdraw", holder, t),
        UpperAct::WithdrawUpTo { holder, token: t, .. } => more("withdraw-steps", vec![says(t), says(holder)], Proof::Whole),
    }
}

fn of(a: &Action, who: &Sender, at: &Known) -> R<Way> {
    let no = || Fault::Form("a key of a person sends no such call by itself".into());
    let more = |act, rest, proof| Way { act, rest, again: Again::Another, urgent: false, proof };
    let once = |act, rest, proof| Way { act, rest, again: Again::Same, urgent: false, proof };
    Ok(match a {
        Action::Upper { company, act } => of_upper(&at.home(company), act, &who.from),
        Action::UpperSweep { company, token: t } => more("sweep", vec![says(company), says(t)], event(at.home(company).organs.wallet, sol::wallet::EV_SWEPT, vec![topic(&who.from), topic(t)])),
        Action::Wallet(WalletAct::Sweep { token: t }) => {
            let own = at.own.ok_or_else(no)?;
            more("sweep", vec![says(&own.at), says(t)], event(own.organs.wallet, sol::wallet::EV_SWEPT, vec![topic(&who.from), topic(t)]))
        }
        Action::Succession(SuccessionAct::Declare { to }) => more("declare", vec![says(&SUCCESSION.at), says(to)], event(SUCCESSION.at, sol::succession::EV_DECLARED, vec![topic(&who.from), topic(to)])),
        Action::Succession(SuccessionAct::Accede { from }) => once("accede", vec![says(&SUCCESSION.at), says(from)], event(SUCCESSION.at, sol::succession::EV_ACCEDED, vec![topic(from), topic(&who.from)])),
        Action::UpperBook { company, act: BookAct::Open } => {
            let h = at.home(company);
            once("open", vec![says(company)], opened(&h))
        }
        Action::UpperBook { company, act } => trade::way(&at.home(company), act, at.book(company, who.chain))?,
        Action::Token { token: t, act: TokenAct::Approve { spender, .. } } => more("approve", vec![says(t), says(spender)], Proof::Whole),
        Action::Token { token: t, act: TokenAct::Transfer { to, .. } } => more("transfer", vec![says(t), says(to)], Proof::Whole),
        Action::Deploy { salt, initcode } => {
            let at = chelek_literals::standard::create2(&law::PUBLIC_DEPLOYER_BYTES, salt, &chelek::seam::keccak256(initcode));
            once("deploy", vec![says(&at)], Proof::Code { at, hash: None })
        }
        _ => return Err(no()),
    })
}

pub(crate) fn opened(h: &Homes) -> Proof {
    Proof::Code { at: h.organs.book, hash: h.generation.book.proxy_code_hash }
}

pub fn single(a: &Action, who: &Sender, at: &Known) -> R<Plan> {
    let w = of(a, who, at)?;
    let key = who.key(w.act, &w.rest);
    let in_hand = trade::in_hand(a, at, &key)?;
    let a = in_hand.as_ref().unwrap_or(a);
    let Call { to, data, .. } = encode(a, at)?;
    let blank = trade::blank(a).map(|b| encode(&b, at)).transpose()?.map(|c| c.data);
    let piece = Piece { to, data, may_fail: false, key, proof: w.proof, blank, table: trade::table(a) };
    Ok(Plan { pieces: vec![piece], again: w.again, urgent: w.urgent, weighed: Weighed::AsSent, by: who.by.clone() })
}

pub fn frozen(settled: &Settled, a: &Action, who: &Sender, at: &Known) -> R<Plan> {
    let Action::UpperBook { company, act: act @ BookAct::Freeze { deal, .. } } = a else { return Err(Fault::Form("not a hold".into())) };
    if !settled.is_of(deal) {
        return Err(Fault::Form("the money of this trade is not final: no seats of another chain go on hold for it".into()));
    }
    let book = at.book(company, who.chain).ok_or_else(trade::shut).and_then(trade::surely)?;
    let Call { to, data, .. } = encode(a, at)?;
    let w = trade::hold(book, act);
    Ok(Plan { pieces: vec![Piece { to, data, may_fail: false, key: who.key(w.act, &w.rest), proof: w.proof, blank: None, table: None }], again: w.again, urgent: false, weighed: Weighed::AsSent, by: who.by.clone() })
}

pub fn takes_anyone(a: &Action) -> bool {
    matches!(
        a,
        Action::Upper { act: UpperAct::Book { .. } | UpperAct::Rescue { .. } | UpperAct::WithdrawFor { .. } | UpperAct::WithdrawUpTo { .. } | UpperAct::Finalize { .. } | UpperAct::Execute { .. }, .. } | Action::UpperBook { act: BookAct::Open | BookAct::Release { .. } | BookAct::Thaw { .. } | BookAct::Collect { .. } | BookAct::Unlock { .. } | BookAct::Withdraw { .. } | BookAct::Mint { .. }, .. } | Action::Deploy { .. }
    )
}

pub fn gathered(acts: &[Action], who: &Sender, at: &Known) -> R<Plan> {
    if let Some(a) = acts.iter().find(|a| !takes_anyone(a)) {
        return Err(Fault::Form(format!("the contract asks who calls: this cannot go with others in one transaction: {a:?}")));
    }
    let mut pieces = Vec::new();
    for a in acts {
        let one = single(a, who, at)?;
        if one.pieces.iter().any(|p| p.proof == Proof::Whole) {
            return Err(Fault::Form(format!("nothing on the chain tells whether this one was done when the rest was: it goes in a transaction of its own: {a:?}")));
        }
        pieces.extend(one.pieces.into_iter().map(|p| Piece { may_fail: true, ..p }));
    }
    Ok(Plan { pieces, again: Again::Another, urgent: false, weighed: Weighed::NoneMayFail, by: who.by.clone() })
}

pub fn echoed(net: &Net, a: &Action, by: &Addr, at: At) -> Read<bool> {
    let read = |chain: U256| firm(one(net, copies::copy_of(&CURRENT.copies.at, *by, chain), at));
    let same = |r: Read<Addr>, want: Addr| match r {
        Read::Is(x) => Read::Is(x == want),
        _ => Read::Unread,
    };
    match a {
        Action::Copies(CopiesAct::Record { chain, copy }) => same(read(*chain), *copy),
        Action::Copies(CopiesAct::Strike { chain }) => same(read(*chain), [0; 20]),
        Action::Succession(SuccessionAct::Declare { to }) => succession::handing(net, by, to, at).declared(to),
        Action::Succession(SuccessionAct::Accede { from }) => succession::handing(net, from, by, at).acceded(by),
        _ => Read::Moot,
    }
}
