use chelek_chain::act::Doing;
use chelek_chain::logs::{self, Topics};
use chelek_chain::send::{Again, Deed};
use chelek_chain::view::{self, Said};
use chelek_chain::{At, Net};
use chelek_literals::constants::blocks_in;
use chelek_literals::law::PUBLIC_DEPLOYER_BYTES as ELSEWHERE;
use chelek_literals::u256::U256;
use chelek_rules::cause::Stuck;
use chelek_rules::read::Read;

use crate::act::Homes;
use crate::ask::{known, one, Addr, Given};
use crate::views::token;
use crate::{call, sol};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Leg {
    FromLedger { to: Addr },
    FromWallet { to: Addr },
    FromBook { to: Addr },
    FromCompany { to: Addr },
    Drawn { from: Addr, to: Addr, whose: Stuck },
}

const LOOKED_BACK_MS: u64 = 600_000;

pub struct Probe<'a> {
    pub net: &'a Net,
    pub doing: &'a Doing,
    pub homes: Homes,
    pub token: Addr,
}

impl Probe<'_> {
    fn goes(&self, from: &Addr, to: &Addr, at: At) -> Option<bool> {
        self.tried(from, to, at, false)
    }

    fn tried(&self, from: &Addr, to: &Addr, at: At, by_two: bool) -> Option<bool> {
        if !self.holds(from, at)? {
            return None;
        }
        let data = call::with(sol::ERC20_TRANSFER, &[to.val(), U256::ONE.val()]).ok()?;
        let deed = Deed { to: self.token, value: 0, data, strict: None, keys: Vec::new(), again: Again::Same, urgent: false, by: String::new() };
        match view::preview(self.net, from, &deed, at) {
            Said::One(_) if by_two => None,
            Said::Yes(b, _) | Said::One(b) => Some(b.is_empty() || b.last() == Some(&1)),
            Said::No(..) => Some(false),
            Said::Unread(_) => None,
        }
    }

    fn holds(&self, who: &Addr, at: At) -> Option<bool> {
        known(one(self.net, token::balance(&self.token, *who), at)).known().map(|n| !n.is_zero())
    }

    fn whole_coin(&self, at: At) -> Option<bool> {
        if let Read::Is(paused) = known(one(self.net, token::paused(&self.token), at)) {
            return Some(paused);
        }
        let topics = Topics::of(&[sol::ERC20_TRANSFER_EV.topic0()]).ok()?;
        let from = at.block().saturating_sub(blocks_in(self.net.chain(), LOOKED_BACK_MS));
        let read = logs::of(self.doing, self.net, &[self.token], &topics, from, at, &mut |_| true).ok()?;
        (read.complete() || !read.logs.is_empty()).then_some(read.logs.is_empty())
    }

    fn wallet(&self, at: At) -> Option<Stuck> {
        Some(if self.holds(&self.homes.organs.wallet, at)? { Stuck::WalletHolding } else { Stuck::WalletEmpty })
    }

    fn or_the_coin(&self, one: Stuck, at: At) -> Option<Stuck> {
        Some(if self.whole_coin(at)? { Stuck::Token } else { one })
    }

    pub fn at(&self, leg: Leg, at: At) -> Option<Stuck> {
        let o = self.homes.organs;
        match leg {
            Leg::FromLedger { .. } if !self.holds(&o.ledger, at)? => {
                if !self.holds(&o.wallet, at)? || self.goes(&o.wallet, &ELSEWHERE, at)? {
                    return None;
                }
                self.or_the_coin(Stuck::WalletHolding, at)
            }
            Leg::FromLedger { to } => match (self.goes(&o.ledger, &o.wallet, at)?, self.goes(&o.ledger, &ELSEWHERE, at)?) {
                (false, true) => self.wallet(at),
                (true, true) => (to != o.wallet && !self.goes(&o.ledger, &to, at)?).then_some(Stuck::Recipient),
                (_, false) => self.or_the_coin(Stuck::Ledger, at),
            },
            Leg::FromWallet { to } => match (self.goes(&o.wallet, &ELSEWHERE, at)?, self.goes(&o.wallet, &to, at)?) {
                (true, false) => Some(Stuck::Recipient),
                (true, true) => None,
                (false, _) => self.or_the_coin(Stuck::WalletHolding, at),
            },
            Leg::FromBook { to } => match (self.goes(&o.book, &ELSEWHERE, at)?, self.goes(&o.book, &to, at)?) {
                (true, true) => None,
                (true, false) if to == o.wallet => self.wallet(at),
                (true, false) => Some(Stuck::Recipient),
                (false, _) => self.or_the_coin(Stuck::Book, at),
            },
            Leg::FromCompany { to } => match (self.goes(&self.homes.at, &ELSEWHERE, at)?, self.goes(&self.homes.at, &to, at)?) {
                (true, false) => Some(Stuck::Recipient),
                (true, true) => None,
                (false, _) => self.whole_coin(at)?.then_some(Stuck::Token),
            },
            Leg::Drawn { from, to, whose } => match (self.goes(&from, &ELSEWHERE, at)?, self.goes(&from, &to, at)?) {
                (true, true) => None,
                (true, false) if to == o.wallet => self.wallet(at),
                (true, false) => Some(if to == o.book { Stuck::Book } else { Stuck::Recipient }),
                (false, _) => self.or_the_coin(whose, at),
            },
        }
    }

    pub fn takes(&self, from: &Addr, to: &Addr, at: At) -> Read<bool> {
        self.goes(from, to, at).into()
    }

    pub fn takes_by_two(&self, from: &Addr, to: &Addr, at: At) -> Read<bool> {
        self.tried(from, to, at, true).into()
    }

    pub fn twice(&self, leg: Leg, now: At, earlier: At) -> Option<Stuck> {
        if now.block() == earlier.block() {
            return None;
        }
        let one = self.at(leg, now)?;
        (self.at(leg, earlier)? == one).then_some(one)
    }
}
