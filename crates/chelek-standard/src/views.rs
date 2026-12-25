use chelek_literals::gas::View;
use chelek_literals::u256::U256;
use chelek_proposal::{Call, Minted};
use chelek_rules::motion::{Record, Recorded, Retention};
use chelek_rules::read::Word;

use crate::abi::Val;
use crate::ask::{Addr, Given, Question, Row};
use crate::fault::{Fault, R};
use crate::sol;

type Mask = [[u8; 32]; 40];

enum Weight {
    Gas(u64),
    View(View, u64),
}

impl From<u64> for Weight {
    fn from(gas: u64) -> Weight {
        Weight::Gas(gas)
    }
}

impl From<(View, u64)> for Weight {
    fn from((v, n): (View, u64)) -> Weight {
        Weight::View(v, n)
    }
}

impl Weight {
    fn on<T>(self, q: Question<T>) -> Question<T> {
        match self {
            Weight::Gas(gas) => q.weighing(gas),
            Weight::View(v, n) => q.of(v, n),
        }
    }
}

macro_rules! views {
    ($($house:ident { $($name:ident($($arg:ident: $ty:ty),*) -> $told:ty = $fun:ident, $out:ident $(, $gas:expr)?;)* })+) => {
        $(
            pub mod $house {
                use super::*;
                $(
                    pub fn $name(at: &Addr $(, $arg: $ty)*) -> Question<$told> {
                        let q = Question::new(at, sol::$house::$fun, sol::$house::$out, vec![$(Given::val($arg)),*]);
                        $(let q = Weight::from($gas).on(q);)?
                        q
                    }
                )*
            }
        )+

        pub const ASKED: &[(&str, sol::Fun)] = &[$($((stringify!($house), sol::$house::$fun),)*)+];
    };
}

views! {
    company {
        seat_count() -> U256 = SEAT_COUNT, SEAT_COUNT_OUT;
        holds(who: Addr) -> bool = HOLDS, HOLDS_OUT;
        seats_of(who: Addr) -> U256 = SEATS_OF, SEATS_OF_OUT;
        holders() -> Vec<Addr> = HOLDERS, HOLDERS_OUT, (View::Holders, 550);
        wallet() -> Addr = WALLET, WALLET_OUT;
        ledger() -> Addr = LEDGER, LEDGER_OUT;
        charter_hash() -> [u8; 32] = CHARTER_HASH, CHARTER_HASH_OUT;
        window() -> U256 = WINDOW, WINDOW_OUT;
        schedule() -> (U256, Mask, U256) = SCHEDULE, SCHEDULE_OUT, (View::Schedule, 0);
        calendar_bound() -> U256 = CALENDAR_BOUND, CALENDAR_BOUND_OUT, 17_000_000;
        founding_salt() -> [u8; 32] = FOUNDING_SALT, FOUNDING_SALT_OUT;
        issue_consented(id: U256, payer: Addr) -> bool = ISSUE_CONSENTED, ISSUE_CONSENTED_OUT;
        seats_at_posting(id: U256) -> U256 = SEATS_AT_POSTING, SEATS_AT_POSTING_OUT;
        attention_deadline(window: U256) -> (U256, U256) = ATTENTION_DEADLINE, ATTENTION_DEADLINE_OUT, 1_000_000;
        walk(from: U256, window: U256) -> (U256, U256) = WALK, WALK_OUT, 1_000_000;
        successor() -> Addr = SUCCESSOR, SUCCESSOR_OUT;
        retention(token: Addr) -> Retained = RETENTION, RETENTION_OUT;
        proposal_count() -> U256 = PROPOSAL_COUNT, PROPOSAL_COUNT_OUT;
        proposal_of(id: U256) -> Proposal = PROPOSAL_OF, PROPOSAL_OF_OUT, (View::Proposal, 200);
        calls_of(id: U256) -> Vec<Call> = CALLS_OF, CALLS_OF_OUT, (View::Calls, 8);
        issue_of(id: U256) -> Vec<Minted> = ISSUE_OF, ISSUE_OF_OUT, (View::Issue, 8);
        affirmers_of(id: U256) -> Vec<Addr> = AFFIRMERS_OF, AFFIRMERS_OF_OUT, (View::Affirmers, 200);
        has_affirmed(id: U256, who: Addr) -> bool = HAS_AFFIRMED, HAS_AFFIRMED_OUT;
        manager_of(who: Addr) -> (bool, u32, Vec<String>) = MANAGER_OF, MANAGER_OF_OUT;
        seat_allowance(holder: Addr, operator: Addr) -> U256 = SEAT_ALLOWANCE, SEAT_ALLOWANCE_OUT;
        held_seats(holder: Addr, operator: Addr) -> (U256, U256) = HELD_SEATS, HELD_SEATS_OUT;
        standing() -> U256 = STANDING, STANDING_OUT;
        binding_of(holder: Addr) -> (Addr, Addr, bool) = BINDING_OF, BINDING_OF_OUT;
        funds_for(wallet: Addr) -> Addr = FUNDS_FOR, FUNDS_FOR_OUT;
        attributed(holder: Addr, token: Addr) -> U256 = ATTRIBUTED, ATTRIBUTED_OUT, (View::Attributed, 0);
        owed(token: Addr) -> U256 = OWED, OWED_OUT;
        booking_count(token: Addr) -> U256 = BOOKING_COUNT, BOOKING_COUNT_OUT;
        pulling() -> bool = PULLING, PULLING_OUT;
        paying() -> bool = PAYING, PAYING_OUT;
        logic() -> Addr = LOGIC, LOGIC_OUT;
        proxy_codehash() -> [u8; 32] = PROXY_CODEHASH, PROXY_CODEHASH_OUT;
        wallet_logic() -> Addr = WALLET_LOGIC, WALLET_LOGIC_OUT;
        wallet_codehash() -> [u8; 32] = WALLET_CODEHASH, WALLET_CODEHASH_OUT;
        ledger_logic() -> Addr = LEDGER_LOGIC, LEDGER_LOGIC_OUT;
        ledger_codehash() -> [u8; 32] = LEDGER_CODEHASH, LEDGER_CODEHASH_OUT;
    }
    wallet {
        company() -> Addr = COMPANY, COMPANY_OUT;
    }
    ledger {
        company() -> Addr = COMPANY, COMPANY_OUT;
    }
    clock {
        count(mask: &Mask) -> U256 = COUNT, COUNT_OUT, 1_000_000;
        walk(mask: &Mask, offset: U256, watched: U256, from: U256, window: U256) -> U256 = WALK, WALK_OUT, 1_000_000;
        bound(mask: &Mask, watched: U256, window: U256) -> U256 = BOUND, BOUND_OUT, 17_000_000;
    }
    copies {
        copy_of(company: Addr, chain: U256) -> Addr = COPY_OF, COPY_OF_OUT;
        chains_of(company: Addr) -> Vec<U256> = CHAINS_OF, CHAINS_OF_OUT, 1_000_000;
    }
    succession {
        root(who: Addr) -> Addr = ROOT, ROOT_OUT;
        current(who: Addr) -> Addr = CURRENT, CURRENT_OUT;
        pending(who: Addr) -> Addr = PENDING, PENDING_OUT;
        entered(who: Addr) -> bool = ENTERED, ENTERED_OUT;
    }
    book {
        company() -> Addr = COMPANY, COMPANY_OUT;
        book_of(company: Addr) -> Addr = BOOK_OF, BOOK_OF_OUT;
        receipt_digest(deal: [u8; 32]) -> [u8; 32] = RECEIPT_DIGEST, RECEIPT_DIGEST_OUT;
        receipt_domain() -> [u8; 32] = RECEIPT_DOMAIN, RECEIPT_DOMAIN_OUT;
        bid_count() -> U256 = BID_COUNT, BID_COUNT_OUT;
        bid_of(id: U256) -> (Addr, Addr, Addr, U256, U256, U256, U256) = BID_OF, BID_OF_OUT, (View::Bid, 0);
        signers_of(id: U256) -> Vec<Addr> = SIGNERS_OF, SIGNERS_OF_OUT, (View::Bid, 0);
        lock_count() -> U256 = LOCK_COUNT, LOCK_COUNT_OUT;
        freeze_count() -> U256 = FREEZE_COUNT, FREEZE_COUNT_OUT;
        freeze_of(id: U256) -> (Addr, Addr, U256, [u8; 32], Vec<Addr>, U256, bool) = FREEZE_OF, FREEZE_OF_OUT, (View::Freeze, 8);
        subscription_of(deal: [u8; 32]) -> U256 = SUBSCRIPTION_OF, SUBSCRIPTION_OF_OUT;
        lock_of(id: U256) -> (Addr, Addr, U256, Addr, [u8; 32], Vec<Addr>, U256, bool, bool) = LOCK_OF, LOCK_OF_OUT, (View::Lock, 8);
        terms_of(id: U256) -> (U256, Addr, U256, U256) = TERMS_OF, TERMS_OF_OUT;
        company_logic() -> Addr = COMPANY_LOGIC, COMPANY_LOGIC_OUT;
        wallet_logic() -> Addr = WALLET_LOGIC, WALLET_LOGIC_OUT;
        logic() -> Addr = LOGIC, LOGIC_OUT;
        book_codehash() -> [u8; 32] = BOOK_CODEHASH, BOOK_CODEHASH_OUT;
        max_candidates() -> U256 = MAX_CANDIDATES, MAX_CANDIDATES_OUT;
        max_signers() -> U256 = MAX_SIGNERS, MAX_SIGNERS_OUT;
    }
}

pub mod token {
    use super::*;

    pub fn balance(token: &Addr, who: Addr) -> Question<U256> {
        Question::new(token, sol::ERC20_BALANCE_OF, sol::src_abi::IERC20_BALANCE_OF_RETURNS, vec![who.val()])
    }

    pub fn allowance(token: &Addr, owner: Addr, spender: Addr) -> Question<U256> {
        Question::new(token, sol::ERC20_ALLOWANCE, "(uint256)", vec![owner.val(), spender.val()])
    }

    pub fn paused(token: &Addr) -> Question<bool> {
        Question::new(token, sol::ERC20_PAUSED, "(bool)", vec![])
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Proposal {
    pub proposer: Addr,
    pub window: u128,
    pub digest: [u8; 32],
    pub file_hash: [u8; 32],
    pub record: Record,
}

impl Row for Proposal {
    fn row(v: &[Val]) -> R<Self> {
        type Eleven = (Addr, u16, bool, U256, U256, U256, [u8; 32], [u8; 32], Addr, U256, U256);
        let (proposer, state, structural, deadline, expiry, window, digest, file_hash, token, share, affirmed) = Eleven::row(v)?;
        let state = match state {
            0 => Recorded::Pending,
            1 => Recorded::Executed,
            2 => Recorded::Objected,
            3 => Recorded::Final,
            n => return Err(Fault::Abi(format!("a proposal has no state {n}"))),
        };
        let n = |w: U256| Word(w).count();
        let record = Record { state, structural, deadline: n(deadline), expiry: n(expiry), token, share, affirmed: n(affirmed) };
        Ok(Proposal { proposer, window: n(window), digest, file_hash, record })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Retained(pub Retention);

impl Row for Retained {
    fn row(v: &[Val]) -> R<Self> {
        let (bps, cap, period, start, retained) = <(u16, U256, u32, u64, U256)>::row(v)?;
        Ok(Retained(Retention { bps, cap, period, start, retained }))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_view_of_the_seven_is_asked_here_and_nowhere_else() {
        for (house, f, writes) in sol::FUNS.iter().filter(|(_, f, _)| f.name != "note") {
            assert_eq!(ASKED.contains(&(house, *f)), !writes, "{house}.{}: victim: a page with no way to read what the contract holds", f.name);
        }
        assert_eq!(ASKED.iter().filter(|(h, _)| *h == "company").count(), 40);
    }

    #[test]
    fn a_question_s_arguments_fit_the_function_it_names() {
        let (a, n) = ([1; 20], U256::ONE);
        let mask = [[0u8; 32]; 40];
        for d in [company::walk(&a, n, n).data(), company::held_seats(&a, a, a).data(), clock::walk(&a, &mask, n, n, n, n).data(), copies::copy_of(&a, a, n).data(), book::lock_of(&a, n).data(), token::allowance(&a, a, a).data()] {
            assert!(d.len() > 4 && d.len() % 32 == 4);
        }
        assert_eq!(clock::walk(&a, &mask, n, n, n, n).data().len(), 4 + 32 * 44);
    }
}
