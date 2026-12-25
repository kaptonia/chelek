use chelek_chain::act::Doing;
use chelek_chain::{At, Net};
use chelek_literals::u256::U256;
use chelek_proposal::{Call, Minted};
use chelek_rules::action::{BookAct, Terms};
use chelek_rules::motion::Recorded;
use chelek_rules::note::Note;
use chelek_rules::read::{Read, Word};
use chelek_rules::receipt::{DealName, Receipt};

use crate::act::Homes;
use crate::ask::{known, one, Addr, Batch};
use crate::market::{bids, lock, Held, Side};
use crate::receipts::Gathered;
use crate::trade::Once;
use crate::views::{book, company as v};

const NOBODY: Addr = [0; 20];

macro_rules! causes {
    ($($member:ident $name:literal $word:literal),+ $(,)?) => {
        #[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
        pub enum Cause {
            $($member),+
        }

        impl Cause {
            pub const ALL: &'static [Cause] = &[$(Cause::$member),+];

            pub const fn name(self) -> &'static str {
                match self {
                    $(Cause::$member => $name),+
                }
            }

            pub const fn word(self) -> &'static str {
                match self {
                    $(Cause::$member => $word),+
                }
            }
        }
    };
}

causes! {
    NoHold "NotLive" "no-hold",
    HoldMoved "NotLive" "moved",
    HoldThawed "NotLive" "thawed",
    HoldEnded "NotLive" "hold-ended",
    NoLock "NotLive" "no-lock",
    LockPaid "NotLive" "paid",
    LockReturned "NotLive" "returned",
    HoldOver "TooLate" "hold-over",
    LockOver "TooLate" "lock-over",
    NoteOver "TooLate" "note-over",
    UntilPast "TooLate" "until-past",
    HoldNotOver "TooEarly" "hold-not-over",
    LockNotOver "TooEarly" "lock-not-over",
    ItsIssueStands "TooEarly" "its-issue-stands",
    NoSigners "BadReceipt" "no-signers",
    SignaturesShort "BadReceipt" "signatures-short",
    SignatureNotTheirs "BadReceipt" "signature-not-theirs",
    BareWithNames "BadReceipt" "bare-with-names",
    NotItsNote "BadNote" "not-its-note",
    NoSubscription "BadNote" "no-subscription",
    MoreCalls "BadNote" "more-calls",
    NotTheLast "BadNote" "not-the-last",
    OtherIssue "BadNote" "other-issue",
    CopiesElsewhere "NotAlone" "copies-elsewhere",
    PriceOrSeatsZero "BadBid" "price-or-seats-zero",
    BidUntilPast "BadBid" "until-past",
    ProposalsPast "BadBid" "proposals-past",
    NoOrder "NotWithdrawable" "no-order",
    OrderStands "NotWithdrawable" "order-stands",
    NotBound "NotAdmitted" "not-bound",
    NotAccepted "NotAdmitted" "not-accepted",
}

pub struct Eye<'a> {
    pub net: &'a Net,
    pub doing: &'a Doing,
    pub homes: Homes,
    pub at: At,
    pub from: Addr,
}

fn n64(x: &U256) -> Option<u64> {
    let [n, 0, 0, 0] = x.0 else { return None };
    Some(n)
}

fn n(x: &U256) -> u128 {
    Word(*x).count()
}

fn all_of(name: &str) -> Vec<Cause> {
    Cause::ALL.iter().copied().filter(|c| c.name() == name).collect()
}

fn how_it_ended(moved: &Read<bool>) -> Cause {
    match moved {
        Read::Is(true) => Cause::HoldMoved,
        Read::Is(false) => Cause::HoldThawed,
        _ => Cause::HoldEnded,
    }
}

fn receipt_faults(deal: &[u8; 32], signers: &[Addr], sigs: &[Vec<u8>]) -> Vec<Cause> {
    if signers.is_empty() {
        return vec![Cause::NoSigners];
    }
    if sigs.len() != signers.len() {
        return vec![Cause::SignaturesShort];
    }
    let held = sigs.iter().map(|s| s.as_slice().try_into().ok().map(Receipt)).collect();
    if Gathered::new(DealName(*deal), signers.to_vec(), held).missing().is_empty() { Vec::new() } else { vec![Cause::SignatureNotTheirs] }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Named {
    company: Addr,
    what: Once,
    deal: [u8; 32],
    sets: Vec<Vec<Addr>>,
    bare: bool,
    ended: Option<Cause>,
    done: bool,
}

impl Named {
    pub fn is_of(&self, company: &Addr, what: Once) -> bool {
        self.company == *company && self.what == what
    }

    pub(crate) fn wrong(&self, sigs: &[Vec<u8>]) -> Vec<Cause> {
        let mut out: Vec<Cause> = self.sets.iter().flat_map(|s| receipt_faults(&self.deal, s, sigs)).collect();
        out.extend(self.bare.then_some(Cause::BareWithNames));
        if let Some(why) = self.ended.filter(|_| !out.is_empty() || self.sets.is_empty()) {
            return vec![why];
        }
        out.sort();
        out.dedup();
        match out.first() {
            _ => out,
        }
    }

    pub(crate) fn done(&self) -> bool {
        self.done
    }

    pub(crate) fn asks_none(&self) -> bool {
        self.sets.is_empty()
    }
}

struct Fired {
    done: bool,
    calls: Vec<Call>,
    issue: Vec<Minted>,
    share: U256,
    count: u128,
    standing: U256,
    standing_calls: Option<Vec<Call>>,
}

impl Eye<'_> {
    fn side(&self) -> Side<'_> {
        Side { net: self.net, doing: self.doing, homes: self.homes, at: self.at }
    }

    fn count(&self) -> Option<u128> {
        known(one(self.net, v::proposal_count(&self.homes.at), self.at)).known().map(n)
    }

    fn held(&self, i: &U256) -> Option<Option<Held>> {
        match lock(self.net, &self.homes, n64(i)?, self.at) {
            Read::Is(k) => Some(k),
            _ => None,
        }
    }

    fn standing(&self) -> Option<(U256, Option<Vec<Call>>)> {
        let mut b = Batch::default();
        let s = b.put(v::standing(&self.homes.at));
        let standing = *b.go(self.net, self.at).known(&s).known()?;
        if standing.is_zero() {
            return Some((standing, None));
        }
        let mut b = Batch::default();
        let c = b.put(v::calls_of(&self.homes.at, standing.overflowing_sub(&U256::ONE).0));
        Some((standing, Some(b.go(self.net, self.at).known(&c).known()?.clone())))
    }

    fn names(&self, calls: Option<&Vec<Call>>, deal: &[u8; 32]) -> bool {
        calls.and_then(|c| c.first()).and_then(|c| Note::deal_on(c, &self.homes.organs.book)) == Some(*deal)
    }

    fn fired(&self, id: &U256) -> Option<Fired> {
        let c = &self.homes.at;
        let mut b = Batch::default();
        let (calls, issue, p, count) = (b.put(v::calls_of(c, *id)), b.put(v::issue_of(c, *id)), b.put(v::proposal_of(c, *id)), b.put(v::proposal_count(c)));
        let a = b.go(self.net, self.at);
        let (standing, standing_calls) = self.standing()?;
        let record = a.known(&p).known()?.record.clone();
        Some(Fired { done: record.state == Recorded::Executed, calls: a.known(&calls).known()?.clone(), issue: a.known(&issue).known()?.clone(), share: record.share, count: n(a.known(&count).known()?), standing, standing_calls })
    }

    pub fn named(&self, a: &BookAct) -> Read<Named> {
        let of = |what: Once| -> Option<Named> {
            let none = Named { company: self.homes.at, what, deal: [0; 32], sets: Vec::new(), bare: false, ended: None, done: false };
            Some(match what {
                Once::Release(i) => match self.side().freeze(i) {
                    Read::Is(None) => Named { ended: Some(Cause::NoHold), ..none },
                    Read::Is(Some(f)) => {
                        let ended = (!f.live).then(|| how_it_ended(&f.moved));
                        Named { deal: f.deal, done: ended == Some(Cause::HoldMoved), ended, sets: vec![f.signers], ..none }
                    }
                    _ => return None,
                },
                Once::Collect(i) => match self.held(&U256::from_u64(i))?.map(|k| k.lock) {
                    None => Named { ended: Some(Cause::NoLock), ..none },
                    Some(k) => {
                        let ended = (!k.live).then_some(if k.paid { Cause::LockPaid } else { Cause::LockReturned });
                        Named { deal: k.deal, done: ended == Some(Cause::LockPaid), ended, sets: vec![k.signers], ..none }
                    }
                },
                Once::Mint(i) => {
                    let f = self.fired(&U256::from_u64(i))?;
                    let Some(note) = f.calls.first().and_then(|c| Note::as_the_book_reads(c, &self.homes.organs.book)) else { return Some(Named { ended: Some(Cause::NotItsNote), ..none }) };
                    let k = self.subscribed(&note.deal)?.map(|k| k.lock).filter(|k| k.live);
                    let (own, locks) = (!note.signers.is_empty(), k.map(|k| k.signers));
                    let bare = own && locks.as_ref().is_some_and(Vec::is_empty);
                    let sets = [Some(note.signers), locks].into_iter().flatten().filter(|s| !s.is_empty()).collect();
                    Named { deal: note.deal, sets, bare, done: f.done, ..none }
                }
                _ => return None,
            })
        };
        match Once::of(a) {
            Some(what @ (Once::Release(_) | Once::Collect(_) | Once::Mint(_))) => of(what).into(),
            _ => Read::Moot,
        }
    }

    fn subscribed(&self, deal: &[u8; 32]) -> Option<Option<Held>> {
        let mut b = Batch::default();
        let s = b.put(book::subscription_of(&self.homes.organs.book, *deal));
        let sub = *b.go(self.net, self.at).known(&s).known()?;
        if sub.is_zero() { Some(None) } else { self.held(&sub) }
    }

    fn mint(&self, id: &U256, sigs: &[Vec<u8>]) -> Option<Vec<Cause>> {
        let o = self.homes.organs.book;
        let now = *self.side().now().known()?;
        let f = self.fired(id)?;
        let Some(note) = f.calls.first().and_then(|c| Note::as_the_book_reads(c, &o)) else { return Some(vec![Cause::NotItsNote]) };
        let mut out = Vec::new();
        if now > note.last() {
            out.push(Cause::NoteOver);
        }
        let k = self.subscribed(&note.deal)?;
        if note.signers.is_empty() {
            match crate::company::records(self.net, &self.homes, self.at).yes() {
                Some(m) if m.is_empty() => {}
                Some(_) => out.push(Cause::CopiesElsewhere),
                None => return None,
            }
            let Some(k) = &k else { return Some([out, vec![Cause::NoSubscription]].concat()) };
            if f.calls.len() != 1 {
                out.push(Cause::MoreCalls);
            }
            if f.count != n(id) + 1 || f.count > k.lock.posted {
                out.push(Cause::NotTheLast);
            }
            let one = matches!(f.issue.as_slice(), [e] if e.holder == k.lock.buyer && e.payer == o && e.seats == k.lock.seats && e.amount.is_zero());
            if !one || !f.share.is_zero() {
                out.push(Cause::OtherIssue);
            }
        } else {
            out.extend(receipt_faults(&note.deal, &note.signers, sigs));
        }
        if let Some(k) = k.map(|k| k.lock) {
            if k.live {
                if now > k.until {
                    out.push(Cause::LockOver);
                }
                if k.signers.is_empty() && !note.signers.is_empty() {
                    out.push(Cause::BareWithNames);
                } else if !k.signers.is_empty() {
                    out.extend(receipt_faults(&note.deal, &k.signers, sigs));
                }
                if f.standing != id.overflowing_add(&U256::ONE).0 && self.names(f.standing_calls.as_ref(), &note.deal) {
                    out.push(Cause::ItsIssueStands);
                }
            } else if !k.paid {
                out.push(Cause::LockReturned);
            }
        }
        out.sort();
        out.dedup();
        Some(out)
    }

    fn admitted(&self, who: Addr) -> Option<Vec<Cause>> {
        let mut b = Batch::default();
        let s = b.put(v::binding_of(&self.homes.at, who));
        let (funding, _, accepted) = *b.go(self.net, self.at).known(&s).known()?;
        Some(match (funding, accepted) {
            (_, true) => Vec::new(),
            (NOBODY, _) => vec![Cause::NotBound],
            _ => vec![Cause::NotAccepted],
        })
    }

    pub fn causes(&self, a: &BookAct) -> Read<Vec<Cause>> {
        let of = || -> Option<Vec<Cause>> {
            let now = *self.side().now().known()?;
            let mut out = Vec::new();
            match a {
                BookAct::Release { freeze, .. } | BookAct::Thaw { freeze } => {
                    let Some(f) = (match self.side().freeze(n64(freeze)?) {
                        Read::Is(f) => f,
                        _ => return None,
                    }) else {
                        return Some(vec![Cause::NoHold]);
                    };
                    if !f.live {
                        return Some(vec![how_it_ended(&f.moved)]);
                    }
                    if let BookAct::Release { sigs, .. } = a {
                        if now > f.until {
                            out.push(Cause::HoldOver);
                        }
                        out.extend(receipt_faults(&f.deal, &f.signers, sigs));
                    } else if now <= f.until {
                        out.push(Cause::HoldNotOver);
                    }
                }
                BookAct::Collect { lock, .. } | BookAct::Unlock { lock } => {
                    let Some(k) = self.held(lock)? else { return Some(vec![Cause::NoLock]) };
                    let k = k.lock;
                    if !k.live {
                        return Some(vec![if k.paid { Cause::LockPaid } else { Cause::LockReturned }]);
                    }
                    if let BookAct::Collect { sigs, .. } = a {
                        if now > k.until {
                            out.push(Cause::LockOver);
                        }
                        if self.names(self.standing()?.1.as_ref(), &k.deal) {
                            out.push(Cause::ItsIssueStands);
                        }
                        out.extend(receipt_faults(&k.deal, &k.signers, sigs));
                    } else if now <= k.until && !(k.is_subscription() && k.signers.is_empty() && self.count()? > k.posted) {
                        out.push(Cause::LockNotOver);
                    }
                }
                BookAct::Withdraw { bid } => match bids(self.net, &self.homes, &[n64(bid)?], self.at).pop()?.1 {
                    Read::Is(None) => out.push(Cause::NoOrder),
                    Read::Is(Some(b)) if now <= b.until && !(b.signers.is_empty() && self.count()? > b.posted) => out.push(Cause::OrderStands),
                    Read::Is(Some(_)) => {}
                    _ => return None,
                },
                BookAct::Mint { proposal, sigs } => return self.mint(proposal, sigs),
                BookAct::Bid { price, seats, until, terms, .. } => {
                    out.extend(self.admitted(self.from)?);
                    if price.is_zero() || seats.is_zero() {
                        out.push(Cause::PriceOrSeatsZero);
                    }
                    if n(until) <= now {
                        out.push(Cause::BidUntilPast);
                    }
                    if let Terms::Posted(most) = terms {
                        if self.count()? > n(most) {
                            out.push(Cause::ProposalsPast);
                        }
                    }
                }
                BookAct::Freeze { to, until, .. } => {
                    out.extend(self.admitted(*to)?);
                    if n(until) <= now {
                        out.push(Cause::UntilPast);
                    }
                }
                _ => {}
            }
            Some(out)
        };
        let got = of();
        got.into()
    }

    pub fn of(&self, name: &str, a: &BookAct) -> Vec<Cause> {
        let all = all_of(name);
        match self.causes(a) {
            Read::Is(found) => {
                let said: Vec<Cause> = found.into_iter().filter(|c| c.name() == name).collect();
                if said.is_empty() { all } else { said }
            }
            _ => all,
        }
    }
}
