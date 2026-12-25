use chelek_chain::view::{self, Said};
use chelek_chain::{At, Net};
use chelek_literals::contract::{name_of, CALL_FAILED};
use chelek_literals::refusal::{entries, layer_at, sources, Door, House, Layer};
use chelek_literals::u256::U256;
use chelek_proposal::Call;
use chelek_rules::action::{Action, BookAct};
use chelek_rules::read::Read;
use chelek_rules::refusal::{Inner, Refusal};

use crate::abi::{self, Ty, Val};
use crate::act::{decode, Face, Known};
use crate::ask::{cell, known, one, Addr, Batch};
use crate::market::{bids, lock};
use crate::succession;
use crate::views::{company as v, token};
use crate::{call, sol};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Asked {
    pub from: Addr,
    pub to: Addr,
    pub data: Vec<u8>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Word {
    Named(&'static str),
    Silent,
    Panic(U256),
    Text(String),
    Bytes(Vec<u8>),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Step {
    pub call: Option<u64>,
    pub to: Addr,
    pub face: Face,
    pub entry: Option<Door>,
    pub word: Word,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Told {
    pub steps: Vec<Step>,
    pub sources: Vec<Door>,
    pub layer: Option<Layer>,
}

pub trait Eyes {
    fn calls(&self, company: &Addr, id: &U256) -> Option<Vec<Call>>;
    fn is_current(&self, who: &Addr) -> Option<bool>;
    fn holds(&self, company: &Addr, who: &Addr) -> Option<bool>;
    fn funders_ready(&self, company: &Addr, id: &U256) -> Option<bool>;
    fn coin_says(&self, _asked: &Asked, _known: &Known) -> Option<Vec<u8>> {
        None
    }
}

pub struct Chain<'a> {
    pub net: &'a Net,
    pub at: At,
}

impl Eyes for Chain<'_> {
    fn calls(&self, company: &Addr, id: &U256) -> Option<Vec<Call>> {
        known(one(self.net, v::calls_of(company, *id), self.at)).known().cloned()
    }

    fn is_current(&self, who: &Addr) -> Option<bool> {
        known(succession::current(self.net, who, self.at)).known().map(|c| c == who)
    }

    fn holds(&self, company: &Addr, who: &Addr) -> Option<bool> {
        known(one(self.net, v::holds(company, *who), self.at)).known().copied()
    }

    fn funders_ready(&self, company: &Addr, id: &U256) -> Option<bool> {
        let mut b = Batch::default();
        let (p, i, h) = (b.put(v::proposal_of(company, *id)), b.put(v::issue_of(company, *id)), b.put(v::holders(company)));
        let a = b.go(self.net, self.at);
        let (Read::Is(p), Read::Is(issue), Read::Is(holders)) = (a.known(&p), a.known(&i), a.known(&h)) else { return None };
        let mut b = Batch::default();
        let bound: Vec<_> = holders.iter().filter(|_| !p.record.share.is_zero()).map(|h| b.put(v::binding_of(company, *h))).collect();
        let agreed: Vec<_> = issue.iter().filter(|e| e.priced()).map(|e| b.put(v::issue_consented(company, *id, e.payer))).collect();
        let a = b.go(self.net, self.at);
        let all = bound.iter().map(|s| a.known(s).known().map(|(_, _, accepted)| *accepted)).chain(agreed.iter().map(|s| a.known(s).known().copied()));
        all.collect::<Option<Vec<bool>>>().map(|l| l.into_iter().all(|x| x))
    }

    fn coin_says(&self, asked: &Asked, known: &Known) -> Option<Vec<u8>> {
        let Action::UpperBook { company, act } = decode(&Call { to: asked.to, value: U256::ZERO, data: asked.data.clone() }, known) else { return None };
        let h = known.home(&company);
        let n = |x: &U256| if let [n, 0, 0, 0] = x.0 { Some(n) } else { None };
        let of_lock = |i: u64| lock(self.net, &h, i, self.at).known().cloned().flatten().map(|k| k.lock.token);
        let coin = match &act {
            BookAct::Bid { token, .. } | BookAct::Sell { token, .. } => Some(*token),
            BookAct::Withdraw { bid } => bids(self.net, &h, &[n(bid)?], self.at).pop()?.1.known().cloned().flatten().map(|b| b.token),
            BookAct::Collect { lock, .. } | BookAct::Unlock { lock } => of_lock(n(lock)?),
            BookAct::Release { freeze, .. } => {
                let slot = crate::ask::known(view::slot(self.net, &h.organs.book, h.generation.slots.tied(n(freeze)?), self.at));
                n(&U256::from_be(slot.known()?)).filter(|i| *i != 0).and_then(of_lock)
            }
            _ => None,
        }?;
        match one(self.net, token::balance(&coin, h.organs.book), self.at) {
            Said::No(r, _) => Some(r.data),
            _ => None,
        }
    }
}

pub fn house(f: Face) -> Option<House> {
    match f {
        Face::Company(_) => Some(House::Company),
        Face::Wallet(_) => Some(House::Wallet),
        Face::Ledger(_) => Some(House::Ledger),
        Face::Book(_) | Face::BookLogic => Some(House::Book),
        Face::Copies => Some(House::Copies),
        Face::Succession => Some(House::Succession),
        Face::Token | Face::Deployer | Face::Stranger => None,
    }
}

fn entry_of(h: House, data: &[u8]) -> Option<Door> {
    let four: [u8; 4] = data.get(..4)?.try_into().ok()?;
    let (_, f, _) = sol::FUNS.iter().find(|(of, f, _)| House::of(of) == Some(h) && f.selector() == four)?;
    Some(entries().iter().find(|e| e.door.house == h && e.door.entry == f.name).map_or(Door { house: h, entry: f.name }, |e| e.door))
}

const PANIC: &str = "Panic(uint256)";
const TEXT: &str = "Error(string)";

fn word(bytes: &[u8], names: bool) -> Word {
    let body = |sig: &'static str, ty: Ty| {
        let f = sol::Fun { name: sig, sig };
        (bytes.get(..4)? == f.selector()).then(|| abi::decode(&[ty], &bytes[4..]).ok())??.into_iter().next()
    };
    if bytes.is_empty() {
        return Word::Silent;
    }
    if let Some(Val::U256(n)) = body(PANIC, Ty::Uint) {
        return Word::Panic(U256::from_be(&n));
    }
    if let Some(Val::Str(s)) = body(TEXT, Ty::Str) {
        return Word::Text(s);
    }
    let four: Option<[u8; 4]> = bytes.get(..4).and_then(|b| b.try_into().ok());
    match four.and_then(|s| name_of(&s)).filter(|_| names) {
        Some(n) => Word::Named(n),
        None => Word::Bytes(bytes.to_vec()),
    }
}

fn shell(bytes: &[u8]) -> Option<(u64, Vec<u8>)> {
    let v = abi::decode(&[Ty::Uint, Ty::Bytes], bytes.get(4..)?).ok()?;
    Some((cell(&v, 0).ok()?, cell(&v, 1).ok()?))
}

fn proposal_run(face: Face, entry: Option<Door>, data: &[u8]) -> Option<(Addr, U256)> {
    let company = match (face, entry?.entry) {
        (Face::Company(c), "executeProposal") | (Face::Book(c), "mint") => c,
        _ => return None,
    };
    Some((company, U256::from_be(&data.get(4..36)?.try_into().ok()?)))
}

const DEPTH: usize = 8;

pub fn told(asked: &Asked, refused: &[u8], known: &Known, eyes: &dyn Eyes) -> Told {
    crate::mark::mark(crate::mark::FEATURE);
    let (mut now, mut bytes, mut call) = (asked.clone(), refused.to_vec(), None);
    let mut steps: Vec<Step> = Vec::new();
    loop {
        let face = known.face(&now.to);
        let entry = house(face).and_then(|h| entry_of(h, &now.data));
        let named = entry.is_some();
        let w = word(&bytes, named);
        steps.push(Step { call, to: now.to, face, entry, word: w.clone() });
        let inside = || -> Option<(u64, Asked, Vec<u8>)> {
            if w != Word::Named(CALL_FAILED) || steps.len() > DEPTH {
                return None;
            }
            let (company, id) = proposal_run(face, entry, &now.data)?;
            let (i, inner) = shell(&bytes)?;
            let c = eyes.calls(&company, &id)?.into_iter().nth(usize::try_from(i).ok()?)?;
            Some((i, Asked { from: company, to: c.to, data: c.data }, inner))
        };
        let Some((i, next, inner)) = inside() else { break };
        (now, bytes, call) = (next, inner, Some(i));
    }
    if let Some(end) = steps.last_mut() {
        let foreign = match (&end.word, end.entry) {
            (Word::Named(n), Some(door)) => sources(door.house, door.entry, n).is_empty() || (door.house == House::Book && eyes.coin_says(&now, known).is_some_and(|b| b == bytes)),
            _ => false,
        };
        if foreign {
            end.word = Word::Bytes(bytes.clone());
        }
    }
    let last = &steps[steps.len() - 1];
    let (sources, layer) = match (&last.word, last.entry) {
        (Word::Named(n), Some(door)) => {
            let from = settled(door, n, &now, last.face, eyes, sources(door.house, door.entry, n));
            let to_itself = call.is_some() && now.from == now.to;
            let layer = from.iter().filter_map(|d| layer_at(*d, n, to_itself)).min().or_else(|| layer_at(door, n, to_itself));
            (from, layer)
        }
        _ => (Vec::new(), None),
    };
    Told { steps, sources, layer }
}

fn settled(door: Door, name: &str, now: &Asked, face: Face, eyes: &dyn Eyes, from: Vec<Door>) -> Vec<Door> {
    if from.len() < 2 {
        return from;
    }
    if door.entry == "mint" {
        return in_a_minting(door, name, now, face, eyes, from);
    }
    if !from.contains(&door) {
        return from;
    }
    let mine = match name {
        "NotCurrent" => eyes.is_current(&now.from).map(|c| !c),
        "NotFounded" => Some(false),
        "NotHolder" if door.entry == "objectUpstream" => link_missing(now, eyes),
        "PullFailed" if door.entry == "executeProposal" => proposal_run(face, Some(door), &now.data).and_then(|(c, id)| eyes.funders_ready(&c, &id)).map(|r| !r),
        _ => None,
    };
    match mine {
        Some(true) => vec![door],
        Some(false) => from.into_iter().filter(|d| *d != door).collect(),
        None => from,
    }
}

fn in_a_minting(door: Door, name: &str, now: &Asked, face: Face, eyes: &dyn Eyes, from: Vec<Door>) -> Vec<Door> {
    let Some((company, id)) = proposal_run(face, Some(door), &now.data) else { return from };
    let only = |want: &dyn Fn(&Door) -> bool| from.iter().copied().filter(want).collect::<Vec<_>>();
    match name {
        "PullFailed" => match eyes.funders_ready(&company, &id) {
            Some(false) => only(&|d| d.house == House::Company),
            Some(true) => only(&|d| d.house == House::Wallet),
            None => from,
        },
        "TransferFailed" if eyes.calls(&company, &id).is_some_and(|c| c.len() == 1) => only(&|d| *d == door),
        _ => from,
    }
}

fn link_missing(now: &Asked, eyes: &dyn Eyes) -> Option<bool> {
    let v = abi::decode(&abi::args_of(sol::company::OBJECT_UPSTREAM.sig).ok()?, now.data.get(4..)?).ok()?;
    let path: Vec<Addr> = cell(&v, 2).ok()?;
    let mut at = now.to;
    for next in path.into_iter().chain([now.from]) {
        if !eyes.holds(&at, &next)? {
            return Some(true);
        }
        at = next;
    }
    Some(false)
}

impl Told {
    pub fn name(&self) -> Option<&'static str> {
        match self.steps.last()?.word {
            Word::Named(n) => Some(n),
            _ => None,
        }
    }

    pub fn refusal(&self) -> Option<Refusal> {
        fn of(steps: &[Step], bytes: &dyn Fn(&Word) -> Vec<u8>) -> Option<Refusal> {
            let (first, rest) = steps.split_first()?;
            let Word::Named(n) = first.word else { return None };
            let Some(next) = rest.first() else { return Refusal::named(n) };
            let inner = match of(rest, bytes) {
                Some(r) => Inner::Refused(Box::new(r)),
                None => Inner::Bytes(bytes(&next.word)),
            };
            Some(Refusal::of_call(next.call?, inner))
        }
        of(&self.steps, &raw)
    }
}

fn raw(w: &Word) -> Vec<u8> {
    let with = |sig: &'static str, v: Val| call::with(sol::Fun { name: sig, sig }, &[v]).unwrap_or_default();
    match w {
        Word::Named(_) | Word::Silent => Vec::new(),
        Word::Panic(n) => with(PANIC, Val::U256(n.to_be())),
        Word::Text(s) => with(TEXT, Val::Str(s.clone())),
        Word::Bytes(b) => b.clone(),
    }
}

pub fn tried_again(net: &Net, a: &Asked, at: At) -> Result<Option<Vec<u8>>, chelek_chain::fault::Fault> {
    if crate::receipts::shows(&a.to, &a.data) {
        return Err(chelek_chain::fault::Fault::Unread("receipt 带签收的调用不拿去试跑".into()));
    }
    let deed = chelek_chain::send::Deed { to: a.to, value: 0, data: a.data.clone(), strict: None, keys: Vec::new(), again: chelek_chain::send::Again::Same, urgent: false, by: String::new() };
    match view::preview(net, &a.from, &deed, at) {
        Said::No(r, _) => Ok(Some(r.data)),
        Said::Yes(..) | Said::One(_) => Ok(None),
        Said::Unread(f) => Err(f),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use chelek_literals::contract::selector_of;
    use chelek_literals::standard::CURRENT;

    use crate::act::{encode, Homes};
    use chelek_rules::action::{UpperAct, WalletAct};

    #[derive(Default)]
    struct Told4 {
        calls: Vec<Call>,
        current: Option<bool>,
        holds: Option<bool>,
        ready: Option<bool>,
        coin: Option<Vec<u8>>,
    }

    impl Eyes for Told4 {
        fn calls(&self, _: &Addr, _: &U256) -> Option<Vec<Call>> {
            Some(self.calls.clone())
        }
        fn is_current(&self, _: &Addr) -> Option<bool> {
            self.current
        }
        fn holds(&self, _: &Addr, _: &Addr) -> Option<bool> {
            self.holds
        }
        fn funders_ready(&self, _: &Addr, _: &U256) -> Option<bool> {
            self.ready
        }
        fn coin_says(&self, _: &Asked, _: &Known) -> Option<Vec<u8>> {
            self.coin.clone()
        }
    }

    const CO: Addr = [0xc0; 20];
    const UP: Addr = [0xc5; 20];
    const ME: Addr = [0x11; 20];
    const COIN: Addr = [0x70; 20];

    fn here() -> Known {
        Known { own: Some(Homes::of(&CO, CURRENT)), others: vec![Homes::of(&UP, CURRENT)], tokens: vec![COIN], ..Known::default() }
    }

    fn four(name: &str) -> Vec<u8> {
        selector_of(name).expect("a refusal").to_vec()
    }

    fn wrapped(i: u64, inner: &[u8]) -> Vec<u8> {
        [four(CALL_FAILED), abi::encode(&[Val::u64(i), Val::Bytes(inner.to_vec())])].concat()
    }

    fn ask(a: Action) -> Asked {
        let c = encode(&a, &here()).expect("a call");
        Asked { from: ME, to: c.to, data: c.data }
    }

    fn run(id: u64) -> Asked {
        ask(Action::Upper { company: CO, act: UpperAct::Execute { id: U256::from_u64(id) } })
    }

    #[test]
    fn a_refusal_is_peeled_to_the_contract_that_said_it() {
        let up = encode(&Action::Upper { company: UP, act: UpperAct::Execute { id: U256::from_u64(4) } }, &here()).expect("a call");
        let eyes = Told4 { calls: vec![encode(&Action::Wallet(WalletAct::Sweep { token: COIN }), &here()).expect("a call"), up], ..Told4::default() };
        let t = told(&run(9), &wrapped(1, &four("NoMajority")), &here(), &eyes);
        assert_eq!((t.name(), t.steps.len(), t.steps[1].call, t.steps[1].face), (Some("NoMajority"), 2, Some(1), Face::Company(UP)), "victim: one told his own company lacks a majority when it is the other's");
        assert_eq!((t.sources.clone(), t.layer), (vec![Door { house: House::Company, entry: "executeProposal" }], Some(Layer::Own)));
        assert_eq!(t.refusal().map(|r| r.path()), Some(vec!["CallFailed".to_string(), "1".into(), "NoMajority".into()]));
        let deep = told(&run(9), &wrapped(1, &wrapped(0, &four("TransferFailed"))), &here(), &eyes);
        assert_eq!((deep.steps.len(), deep.name()), (3, Some("TransferFailed")));
    }

    #[test]
    fn a_contract_nobody_knows_is_not_taken_at_its_word() {
        for (to, bytes) in [([0xee; 20], wrapped(0, &four("NotCurrent"))), ([0xee; 20], four("NotCurrent")), (COIN, four("PullFailed"))] {
            let eyes = Told4 { calls: vec![Call { to, value: U256::ZERO, data: vec![1, 2, 3, 4] }], ..Told4::default() };
            let t = told(&run(1), &wrapped(0, &bytes), &here(), &eyes);
            assert_eq!((t.steps.len(), t.name(), &t.steps[1].word), (2, None, &Word::Bytes(bytes.clone())), "victim: one sent to change keys by a contract that made the word up");
            assert_eq!(t.refusal().and_then(|r| r.inner().cloned()), Some((0, Inner::Bytes(bytes))));
        }
        let silent = Told4 { calls: vec![Call { to: COIN, value: U256::ZERO, data: vec![1, 2, 3, 4] }], ..Told4::default() };
        let t = told(&run(1), &wrapped(0, &[]), &here(), &silent);
        assert_eq!((&t.steps[1].word, t.refusal().map(|r| r.last())), (&Word::Silent, Some(None)), "a coin that refuses without a word");
        assert_eq!(told(&run(1), &[], &here(), &silent).refusal(), None, "no name on the outside is no reading of a refusal");
    }

    #[test]
    fn one_name_from_two_places_is_told_apart_by_what_is_read_and_left_open_otherwise() {
        let up = Action::Upper { company: CO, act: UpperAct::ObjectUpstream { upper: UP, id: U256::ZERO, path: vec![] } };
        let of = |name: &str, eyes: Told4| told(&ask(up.clone()), &four(name), &here(), &eyes).sources.iter().map(|d| d.entry).collect::<Vec<_>>();
        assert_eq!(of("NotCurrent", Told4 { current: Some(false), ..Told4::default() }), ["objectUpstream"], "the one who pressed has handed his key on");
        assert_eq!(of("NotCurrent", Told4 { current: Some(true), ..Told4::default() }), ["object"], "victim: a holder told to change keys, when it is the company below that has handed its record on");
        assert_eq!(of("NotCurrent", Told4::default()), ["object", "objectUpstream"]);
        assert_eq!(of("NotHolder", Told4 { holds: Some(false), ..Told4::default() }), ["objectUpstream"]);
        assert_eq!(of("NotHolder", Told4 { holds: Some(true), ..Told4::default() }), ["object"]);
        let pull = |ready| told(&run(0), &four("PullFailed"), &here(), &Told4 { ready, ..Told4::default() }).sources.iter().map(|d| d.house).collect::<Vec<_>>();
        assert_eq!((pull(Some(false)), pull(Some(true)), pull(None)), (vec![House::Company], vec![House::Wallet], vec![House::Company, House::Wallet]));
    }

    #[test]
    fn a_refused_minting_is_told_by_the_contract_that_refused_it() {
        let mint = ask(Action::UpperBook { company: CO, act: BookAct::Mint { proposal: U256::from_u64(3), sigs: vec![] } });
        let of = |name: &str, eyes: Told4| told(&mint, &four(name), &here(), &eyes).sources.iter().map(|d| (d.house, d.entry)).collect::<Vec<_>>();
        let pull = |ready| of("PullFailed", Told4 { ready, ..Told4::default() });
        let (company, wallet) = ((House::Company, "executeProposal"), (House::Wallet, "pull"));
        assert_eq!([pull(Some(false)), pull(Some(true)), pull(None)], [vec![company], vec![wallet], vec![company, wallet]], "victim: a subscriber told a holder's money is short when it is the coin that would not move");
        let one = Call { to: here().home(&CO).organs.book, value: U256::ZERO, data: vec![1] };
        let paid = |n: usize| of("TransferFailed", Told4 { calls: vec![one.clone(); n], ..Told4::default() });
        assert_eq!(paid(1), [(House::Book, "mint")], "with nothing but its note it books no income: the price is what did not move");
        assert_eq!(paid(2), [(House::Ledger, "pay"), (House::Book, "mint")]);
        assert_eq!(of("NoMajority", Told4::default()), [company]);
    }

    #[test]
    fn what_a_coin_says_of_a_balance_is_not_the_book_s_word() {
        let bid = ask(Action::UpperBook { company: CO, act: BookAct::Bid { subscribes: false, token: COIN, price: U256::ONE, seats: U256::ONE, payer: ME, until: U256::from_u64(9), terms: chelek_rules::action::Terms::Posted(U256::ZERO) } });
        let of = |name: &str, eyes: Told4| told(&bid, &four(name), &here(), &eyes);
        assert_eq!(of("NotAdmitted", Told4::default()).name(), Some("NotAdmitted"));
        let borrowed = of("NotAdmitted", Told4 { coin: Some(four("NotAdmitted")), ..Told4::default() });
        assert_eq!((borrowed.name(), borrowed.sources.len()), (None, 0), "victim: a buyer sent to bind a wallet by a coin that made the word up");
        assert_eq!(of("NoMajority", Told4::default()).name(), None, "a word this entry never says is not taken for its own");
    }

    #[test]
    fn a_proposal_that_calls_its_own_company_is_told_its_content_is_wrong() {
        let own = encode(&Action::Upper { company: CO, act: UpperAct::Affirm { id: U256::ZERO } }, &here()).expect("a call");
        let eyes = Told4 { calls: vec![own], ..Told4::default() };
        assert_eq!(told(&run(1), &wrapped(0, &four("Reentered")), &here(), &eyes).layer, Some(Layer::Proposal));
        assert_eq!(told(&run(1), &four("Reentered"), &here(), &eyes).layer, Some(Layer::Rest));
    }

    #[test]
    fn panics_and_a_token_s_own_words_are_kept() {
        let panic = [&[0x4e, 0x48, 0x7b, 0x71][..], &abi::encode(&[Val::u64(0x11)])].concat();
        let said = [&[0x08, 0xc3, 0x79, 0xa0][..], &abi::encode(&[Val::Str("Pausable: paused".into())])].concat();
        assert_eq!((word(&panic, true), word(&said, false)), (Word::Panic(U256::from_u64(17)), Word::Text("Pausable: paused".into())));
        assert_eq!((raw(&word(&panic, true)), raw(&word(&said, true))), (panic, said));
        assert_eq!(word(&[1, 2, 3], true), Word::Bytes(vec![1, 2, 3]));
    }
}
