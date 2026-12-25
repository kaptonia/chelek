use chelek_charter::address::book;
use chelek_literals::law;
use chelek_literals::standard::{create2, proxy_initcode_hash, Generation, CURRENT, GENERATIONS, SUCCESSION};
use chelek_literals::u256::U256;
use chelek_proposal::{Act, Call, Minted, Propose};
use chelek_rules::action::{Action, BookAct, CopiesAct, Keep, OwnAct, SuccessionAct, Terms, TokenAct, UpperAct, WalletAct};
use chelek_rules::motion::Organs;
use chelek_rules::note::Note;

use crate::abi::{self, Val};
use crate::ask::{cell, Addr, Given};
use crate::call;
use crate::fault::{Fault, R};
use crate::market::OpenBook;
use crate::sol::{self, Fun};
use crate::undone::Named;

#[derive(Clone, Copy, Debug)]
pub struct Homes {
    pub at: Addr,
    pub organs: Organs,
    pub generation: &'static Generation,
}

impl PartialEq for Homes {
    fn eq(&self, o: &Homes) -> bool {
        self.at == o.at && self.organs == o.organs
    }
}

impl Eq for Homes {}

impl Homes {
    pub fn of(company: &Addr, generation: &'static Generation) -> Homes {
        let organ = |n: u64, logic: &Addr| create2(company, &U256::from_u64(n).to_be(), &proxy_initcode_hash(logic));
        let organs = Organs { wallet: organ(0, &generation.wallet.at), ledger: organ(1, &generation.ledger.at), book: book(company, generation) };
        Homes { at: *company, organs, generation }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Face {
    Company(Addr),
    Wallet(Addr),
    Ledger(Addr),
    Book(Addr),
    BookLogic,
    Copies,
    Succession,
    Token,
    Deployer,
    Stranger,
}

#[derive(Clone, Debug, Default)]
pub struct Known {
    pub own: Option<Homes>,
    pub others: Vec<Homes>,
    pub tokens: Vec<Addr>,
    pub books: Vec<OpenBook>,
    pub named: Vec<Named>,
}

impl Known {
    fn homes(&self) -> impl Iterator<Item = &Homes> {
        self.own.iter().chain(&self.others)
    }

    pub fn home(&self, company: &Addr) -> Homes {
        self.homes().find(|h| h.at == *company).copied().unwrap_or_else(|| Homes::of(company, CURRENT))
    }

    pub fn book(&self, company: &Addr, chain: u64) -> Option<&OpenBook> {
        self.books.iter().find(|b| b.company() == *company && b.chain() == chain)
    }

    pub fn is_own(&self, company: &Addr) -> bool {
        self.own.is_some_and(|h| h.at == *company)
    }

    pub fn face(&self, at: &Addr) -> Face {
        for h in self.homes() {
            for (is, face) in [(h.at, Face::Company(h.at)), (h.organs.wallet, Face::Wallet(h.at)), (h.organs.ledger, Face::Ledger(h.at)), (h.organs.book, Face::Book(h.at))] {
                if is == *at {
                    return face;
                }
            }
        }
        if GENERATIONS.iter().any(|g| g.book.at == *at) {
            Face::BookLogic
        } else if GENERATIONS.iter().any(|g| g.copies.at == *at) {
            Face::Copies
        } else if SUCCESSION.at == *at {
            Face::Succession
        } else if self.tokens.contains(at) {
            Face::Token
        } else if law::PUBLIC_DEPLOYER_BYTES == *at {
            Face::Deployer
        } else {
            Face::Stranger
        }
    }
}

type Parts = (Fun, Vec<Val>);

fn args(f: Fun, data: &[u8]) -> Option<Vec<Val>> {
    if data.get(..4)? != f.selector() {
        return None;
    }
    abi::decode(&abi::args_of(f.sig).ok()?, &data[4..]).ok()
}

macro_rules! table {
    ($parts:ident, $read:ident, $ty:ident in $house:ident { $($fun:ident => $member:ident { $($f:ident),+ }),+ $(,)? }) => {
        fn $parts(a: &$ty) -> Option<Parts> {
            #[allow(unreachable_patterns)]
            match a {
                $($ty::$member { $($f),+ } => Some((sol::$house::$fun, vec![$(Given::val($f.clone())),+])),)+
                _ => None,
            }
        }

        fn $read(data: &[u8]) -> Option<$ty> {
            $(
                if let Some(v) = args(sol::$house::$fun, data) {
                    let mut places = 0..;
                    return Some($ty::$member { $($f: cell(&v, places.next()?).ok()?),+ });
                }
            )+
            None
        }
    };
}

table!(plain_upper, read_upper, UpperAct in company {
    AFFIRM => Affirm { id },
    TRANSFER_SEATS => TransferSeats { to, seats },
    APPROVE_SEATS => ApproveSeats { operator, seats },
    BIND_WALLET => BindWallet { funding, payout },
    TRANSFER_SEATS_FROM => TransferSeatsFrom { from, to, seats },
    OBJECT => Object { id },
    OBJECT_UPSTREAM => ObjectUpstream { upper, id, path },
    CONSENT_ISSUE => ConsentIssue { id },
    DISMISS => Dismiss { manager },
    EXECUTE_PROPOSAL => Execute { id },
    FINALIZE => Finalize { id },
    BOOK => Book { token },
    WITHDRAW => Withdraw { token },
    WITHDRAW_FOR => WithdrawFor { holder, token },
    WITHDRAW_UP_TO => WithdrawUpTo { holder, token, checkpoints },
    RESCUE => Rescue { token },
    ACCEPT_FUNDING => AcceptFunding { holder },
    HOLD_SEATS => HoldSeats { from, seats },
    RELEASE_SEATS => ReleaseSeats { from, to, seats },
});

table!(wallet_parts, read_wallet, WalletAct in wallet {
    PAY => Pay { token, to, amount },
    ALLOW => Allow { token, spender, amount },
    FUND => Fund { company },
    SWEEP => Sweep { token },
});

table!(copies_parts, read_copies, CopiesAct in copies {
    RECORD => Record { chain, copy },
    STRIKE => Strike { chain },
});

table!(succession_parts, read_succession, SuccessionAct in succession {
    DECLARE => Declare { to },
    ACCEDE => Accede { from },
});

table!(plain_book, read_plain_book, BookAct in book {
    SELL => Sell { token, seats, at_least, buyers, bids, to },
    SELL_ACROSS => SellAcross { bid, seats, to, until },
    FREEZE => Freeze { deal, to, seats, signers, until },
    RELEASE => Release { freeze, sigs },
    THAW => Thaw { freeze },
    COLLECT => Collect { lock, sigs },
    UNLOCK => Unlock { lock },
    WITHDRAW => Withdraw { bid },
    MINT => Mint { proposal, sigs },
});

pub(crate) fn propose_parts(p: &Propose) -> Parts {
    let a = &p.act;
    (sol::company::PROPOSE, vec![p.window.val(), a.calls.clone().val(), a.token.val(), a.share.val(), a.issue.clone().val(), p.file_hash.val()])
}

fn read_propose(data: &[u8]) -> Option<Propose> {
    let v = args(sol::company::PROPOSE, data)?;
    let act = Act { calls: cell::<Vec<Call>>(&v, 1).ok()?, token: cell(&v, 2).ok()?, share: cell(&v, 3).ok()?, issue: cell::<Vec<Minted>>(&v, 4).ok()? };
    Some(Propose { window: cell(&v, 0).ok()?, act, file_hash: cell(&v, 5).ok()? })
}

pub(crate) fn upper_parts(a: &UpperAct) -> Parts {
    match a {
        UpperAct::Propose(p) => propose_parts(p),
        other => plain_upper(other).unwrap_or((sol::company::PROPOSE, Vec::new())),
    }
}

fn upper_of(data: &[u8]) -> Option<UpperAct> {
    read_upper(data).or_else(|| read_propose(data).map(|p| UpperAct::Propose(Box::new(p))))
}

fn own_parts(a: &OwnAct) -> Parts {
    use sol::company as c;
    match a {
        OwnAct::SetSchedule { window, offset, mask } => (c::SET_SCHEDULE, vec![window.val(), offset.val(), mask.val()]),
        OwnAct::SetSuccessor { to } => (c::SET_SUCCESSOR, vec![to.val()]),
        OwnAct::Appoint { who, tags } => (c::APPOINT, vec![who.val(), tags.clone().val()]),
        OwnAct::SetRetention(k) => (c::SET_RETENTION, vec![k.token().val(), k.bps().val(), k.cap().val(), k.period().val()]),
        OwnAct::Locked(u) => upper_parts(u),
    }
}

fn own_of(data: &[u8]) -> Option<OwnAct> {
    use sol::company as c;
    if let Some(v) = args(c::SET_SCHEDULE, data) {
        return Some(OwnAct::SetSchedule { window: cell(&v, 0).ok()?, offset: cell(&v, 1).ok()?, mask: Box::new(cell(&v, 2).ok()?) });
    }
    if let Some(v) = args(c::SET_SUCCESSOR, data) {
        return Some(OwnAct::SetSuccessor { to: cell(&v, 0).ok()? });
    }
    if let Some(v) = args(c::APPOINT, data) {
        return Some(OwnAct::Appoint { who: cell(&v, 0).ok()?, tags: cell(&v, 1).ok()? });
    }
    if let Some(v) = args(c::SET_RETENTION, data) {
        return Keep::of(cell(&v, 0).ok()?, cell(&v, 1).ok()?, cell(&v, 2).ok()?, cell(&v, 3).ok()?).map(OwnAct::SetRetention);
    }
    upper_of(data).map(|u| OwnAct::Locked(Box::new(u)))
}

fn book_parts(company: &Addr, a: &BookAct) -> Parts {
    use sol::book as b;
    match a {
        BookAct::Bid { subscribes, token, price, seats, payer, until, terms } => {
            let head = vec![token.val(), price.val(), seats.val(), payer.val()];
            let (fun, tail) = match terms {
                Terms::Posted(n) => (if *subscribes { b::SUBSCRIBE } else { b::BID }, vec![until.val(), n.val()]),
                Terms::Signers(s) => (if *subscribes { b::SUBSCRIBE_ACROSS } else { b::BID_ACROSS }, vec![s.clone().val(), until.val()]),
            };
            (fun, [head, tail].concat())
        }
        BookAct::Open => (b::OPEN, vec![company.val()]),
        other => plain_book(other).unwrap_or((b::OPEN, Vec::new())),
    }
}

fn book_of(data: &[u8]) -> Option<BookAct> {
    use sol::book as b;
    for (fun, subscribes, across) in [(b::BID, false, false), (b::SUBSCRIBE, true, false), (b::BID_ACROSS, false, true), (b::SUBSCRIBE_ACROSS, true, true)] {
        let Some(v) = args(fun, data) else { continue };
        let (until, terms) = if across { (5, Terms::Signers(cell(&v, 4).ok()?)) } else { (4, Terms::Posted(cell(&v, 5).ok()?)) };
        return Some(BookAct::Bid { subscribes, token: cell(&v, 0).ok()?, price: cell(&v, 1).ok()?, seats: cell(&v, 2).ok()?, payer: cell(&v, 3).ok()?, until: cell(&v, until).ok()?, terms });
    }
    read_plain_book(data)
}

fn made(to: Addr, (fun, vals): Parts) -> R<Call> {
    Ok(Call { to, value: U256::ZERO, data: call::with(fun, &vals)? })
}

pub fn encode(a: &Action, known: &Known) -> R<Call> {
    let own = || known.own.ok_or_else(|| Fault::Form("which company acts is not said".into()));
    match a {
        Action::Own(o) => made(own()?.at, own_parts(o)),
        Action::Wallet(w) => made(own()?.organs.wallet, wallet_parts(w).unwrap_or((sol::wallet::PAY, Vec::new()))),
        Action::Note(n) => Ok(Call { to: own()?.organs.book, value: U256::ZERO, data: n.bytes() }),
        Action::Copies(c) => made(own().map_or(CURRENT, |h| h.generation).copies.at, copies_parts(c).unwrap_or((sol::copies::RECORD, Vec::new()))),
        Action::Succession(s) => made(SUCCESSION.at, succession_parts(s).unwrap_or((sol::succession::DECLARE, Vec::new()))),
        Action::Upper { company, act } => made(*company, upper_parts(act)),
        Action::UpperSweep { company, token } => made(known.home(company).organs.wallet, (sol::wallet::SWEEP, vec![token.val()])),
        Action::UpperBook { company, act } => {
            let h = known.home(company);
            made(if *act == BookAct::Open { h.generation.book.at } else { h.organs.book }, book_parts(company, act))
        }
        Action::Token { token, act } => {
            let (fun, who, amount) = match act {
                TokenAct::Transfer { to, amount } => (sol::ERC20_TRANSFER, to, amount),
                TokenAct::Approve { spender, amount } => (sol::ERC20_APPROVE, spender, amount),
            };
            made(*token, (fun, vec![who.val(), amount.val()]))
        }
        Action::Deploy { salt, initcode } => Ok(Call { to: law::PUBLIC_DEPLOYER_BYTES, value: U256::ZERO, data: [&salt[..], initcode].concat() }),
        Action::Venue { .. } | Action::Unrecognised => Err(Fault::Form("this product writes no such call".into())),
    }
}

fn guess(c: &Call, known: &Known) -> Option<Action> {
    let d = &c.data[..];
    Some(match known.face(&c.to) {
        Face::Company(company) if known.is_own(&company) => Action::Own(own_of(d)?),
        Face::Company(company) => Action::Upper { company, act: upper_of(d)? },
        Face::Wallet(company) if known.is_own(&company) => Action::Wallet(read_wallet(d)?),
        Face::Wallet(company) => match read_wallet(d)? {
            WalletAct::Sweep { token } => Action::UpperSweep { company, token },
            _ => return None,
        },
        Face::Book(company) => match Note::as_written(c, &c.to).filter(|_| known.is_own(&company)) {
            Some(n) => Action::Note(n),
            None => Action::UpperBook { company, act: book_of(d)? },
        },
        Face::BookLogic => Action::UpperBook { company: cell(&args(sol::book::OPEN, d)?, 0).ok()?, act: BookAct::Open },
        Face::Copies => Action::Copies(read_copies(d)?),
        Face::Succession => Action::Succession(read_succession(d)?),
        Face::Token => {
            let act = match (args(sol::ERC20_TRANSFER, d), args(sol::ERC20_APPROVE, d)) {
                (Some(v), _) => TokenAct::Transfer { to: cell(&v, 0).ok()?, amount: cell(&v, 1).ok()? },
                (_, Some(v)) => TokenAct::Approve { spender: cell(&v, 0).ok()?, amount: cell(&v, 1).ok()? },
                _ => return None,
            };
            Action::Token { token: c.to, act }
        }
        Face::Deployer if d.len() > 32 => Action::Deploy { salt: d[..32].try_into().ok()?, initcode: d[32..].to_vec() },
        Face::Ledger(_) | Face::Deployer | Face::Stranger => return None,
    })
}

pub fn decode(c: &Call, known: &Known) -> Action {
    guess(c, known).filter(|a| encode(a, known).is_ok_and(|back| back == *c)).unwrap_or(Action::Unrecognised)
}
