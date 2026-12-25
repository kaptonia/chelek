#![forbid(unsafe_code)]

use std::collections::{BTreeMap, BTreeSet};
use std::ffi::OsString;
use std::io::Write as _;
use std::process::ExitCode;

use chelek::hexfmt::{decode, encode};
use chelek::json::Value;
use chelek::seam;
use chelek_literals::json::{read, In};
use chelek_literals::trace::{entry, Feature};
use chelek_literals::u256::U256;
use chelek_proposal::{Call, Minted};
use chelek_rules::action::{Action, BookAct, Kind, UpperAct, WalletAct};
use chelek_rules::book::{bid_state, collect, counted, frozen_by, pays, slot, Bid, Freeze, Held, Holds, Lock, Refund, Standing, Wanted};
use chelek_rules::cause::{Blocked, Cause as Why, Lack, Needless, Shut, Stuck};
use chelek_rules::copies::{amends, register, Amend, Cause, Company, Copies, Gap, Register, Verdict};
use chelek_rules::gate::{gate, Backed, Finality, Leg, Minting, Order, Signing, Trade, Unexecuted};
use chelek_rules::issue::{farthest, Proposed};
use chelek_rules::motion::{judge, Appointment, Dry, Funder, Me, Motion, Organs, Outside, Payer, Period, Purse, Record, Recorded, Retention, Stand, State, Venue};
use chelek_rules::note::Note;
use chelek_rules::person::{last, rolls, Due, Keys, Roll, Rolls};
use chelek_rules::read::{At, Place, Read};
use chelek_rules::receipt::{DealName, Receipt};
use chelek_rules::refusal::{Inner, Refusal};
use chelek_rules::ruler::{other_note, paying_note, sign_by, time_to_freeze};
use chelek_rules::stage::{stage, to_carry, Carried, Deal, Receipts};

const EXIT_MISUSE: u8 = 2;

trait Of: Sized {
    fn of(v: &In) -> Option<Self>;

    fn at(v: Option<&In>) -> Option<Self> {
        v.and_then(Self::of)
    }
}

impl<T: Of> Of for Read<T> {
    fn of(v: &In) -> Option<Self> {
        if matches!(v, In::Null) { Some(Read::Moot) } else { T::of(v).map(Read::Is) }
    }

    fn at(v: Option<&In>) -> Option<Self> {
        v.map_or(Some(Read::Unread), Self::of)
    }
}

impl<T: Of> Of for Vec<T> {
    fn of(v: &In) -> Option<Self> {
        v.as_arr()?.iter().map(T::of).collect()
    }
}

impl<T: Of> Of for Option<T> {
    fn of(v: &In) -> Option<Self> {
        match v.as_arr()? {
            [] => Some(None),
            [one] => T::of(one).map(Some),
            _ => None,
        }
    }

    fn at(v: Option<&In>) -> Option<Self> {
        v.map_or(Some(None), Self::of)
    }
}

impl<A: Of, B: Of> Of for (A, B) {
    fn of(v: &In) -> Option<Self> {
        let [a, b] = v.as_arr()? else { return None };
        Some((A::of(a)?, B::of(b)?))
    }
}

impl<const N: usize> Of for [u8; N] {
    fn of(v: &In) -> Option<Self> {
        decode(v.as_str()?)?.try_into().ok()
    }
}

struct Bytes(Vec<u8>);

impl Of for Bytes {
    fn of(v: &In) -> Option<Self> {
        decode(v.as_str()?).map(Bytes)
    }
}

impl Of for bool {
    fn of(v: &In) -> Option<Self> {
        if let In::Bool(b) = v { Some(*b) } else { None }
    }
}

impl Of for Receipts {
    fn of(v: &In) -> Option<Self> {
        Some(match v.as_str()? {
            "none" => Receipts::None,
            "gathered" => Receipts::Gathered,
            "shown" => Receipts::Shown,
            _ => return None,
        })
    }
}

impl Of for String {
    fn of(v: &In) -> Option<Self> {
        v.as_str().map(str::to_string)
    }
}

impl Of for U256 {
    fn of(v: &In) -> Option<Self> {
        match v {
            In::Int(n) => u64::try_from(*n).ok().map(U256::from_u64),
            _ => U256::from_dec(v.as_str()?),
        }
    }
}

macro_rules! numbers {
    ($($t:ty),+) => {$(
        impl Of for $t {
            fn of(v: &In) -> Option<Self> {
                match v {
                    In::Int(n) => <$t>::try_from(*n).ok(),
                    _ => v.as_str()?.parse().ok(),
                }
            }
        }
    )+};
}

numbers!(u16, u32, u64, u128);

macro_rules! records {
    ($($t:ident { $($f:ident),+ $(,)? })+) => {$(
        impl Of for $t {
            fn of(v: &In) -> Option<Self> {
                matches!(v, In::Obj(_)).then_some(())?;
                Some($t { $($f: Of::at(v.get(stringify!($f)))?),+ })
            }
        }
    )+};
}

records! {
    Place { chain, at }
    Record { state, structural, deadline, expiry, token, share, affirmed }
    Organs { wallet, ledger, book }
    Stand { id, expiry }
    Appointment { active, epoch }
    Payer { current, consented, balance, allowance }
    Funder { holder, seats, binding, balance, allowance }
    Retention { bps, cap, period, start, retained }
    Purse { balance, unbooked, retention }
    Period { active, ended, after_end, paid, earlier_unpaid, begun, same_amount }
    Venue { over, order_moved, contract_moved, short_of }
    Outside { superseded, period, venue, upper, rolls_same, twin, trades_open, shut, already_frozen, already_issued, bid_open, free_seats, unbound }
    Me { key, current, seats, former, through, upper_voice, payer_voice, funds_myself, to_sign }
    Motion {
        company, organs, id, now, record, calls, actions, issue, affirmers, seats_at_posting, seats, standing, successor, epoch, appointment, count, eth, payers, funders, purses, subscription, receipt, register, alone,
        other_chain_refused, finalize, execute, stuck, kind, outside, me,
    }
    Minted { holder, payer, seats, amount }
    Lock { id, token, amount, payee, deal, signers, until, live, paid, seats, buyer, bid, posted }
    Freeze { id, seller, to, seats, deal, signers, until, live, moved }
    Bid { price, seats, until, signers, posted }
    Standing { now, bid, placed, filled, withdrawn, locks, count, alone, closed, goes }
    Company { standard, successor, current, records, predecessor }
    Copies { chains, read }
    Keys { chains, current }
    Roll { chain, holders }
    Due { chain, from, to, seats }
    Register { verdict, copies, writable, causes, gaps, heir }
    Order { token, price, seats, buyer, signers }
    Backed { id, lock, said }
    Proposed { id, state, is_final, deadline }
    Minting { said, expiry, calls, issue, share }
    Unexecuted { id, expiry, calls }
    Leg { company, book, now, to, mine, sellers, ties, freezes, mintings, standing, successor, unexecuted, seats, window, backed }
    Signing { trade, paying, lock, order, wallet, payee_takes, register, legs }
    Deal { trade, paying, lock, receipt, closed, taken, made_up, chains, legs }
}

impl Of for Call {
    fn of(v: &In) -> Option<Self> {
        Some(Call { to: Of::at(v.get("to"))?, value: Of::at(v.get("value"))?, data: Bytes::at(v.get("data"))?.0 })
    }
}

fn keyed<K: Ord, T: Of>(v: &In, key: impl Fn(&str) -> Option<K>) -> Option<BTreeMap<K, T>> {
    let In::Obj(m) = v else { return None };
    m.iter().map(|(k, v)| Some((key(k)?, T::of(v)?))).collect()
}

impl<T: Of> Of for BTreeMap<At, T> {
    fn of(v: &In) -> Option<Self> {
        keyed(v, |k| decode(k)?.try_into().ok())
    }

    fn at(v: Option<&In>) -> Option<Self> {
        v.map_or(Some(BTreeMap::new()), Self::of)
    }
}

impl<T: Of> Of for BTreeMap<u64, T> {
    fn of(v: &In) -> Option<Self> {
        keyed(v, |k| k.parse().ok())
    }
}

impl<T: Of> Of for BTreeMap<Place, T> {
    fn of(v: &In) -> Option<Self> {
        Vec::<(Place, T)>::of(v).map(|l| l.into_iter().collect())
    }
}

impl Of for BTreeSet<u64> {
    fn of(v: &In) -> Option<Self> {
        Vec::of(v).map(|l: Vec<u64>| l.into_iter().collect())
    }
}

macro_rules! words {
    ($($t:ident { $($w:literal => $m:ident),+ $(,)? })+) => {$(
        impl Of for $t {
            fn of(v: &In) -> Option<Self> {
                Some(match v.as_str()? {
                    $($w => $t::$m,)+
                    _ => return None,
                })
            }
        }
    )+};
}

words! {
    Recorded { "pending" => Pending, "executed" => Executed, "objected" => Objected, "final" => Final }
    Trade { "sale" => Sale, "subscription" => Subscription }
    Finality { "whole" => Whole, "waiting" => Waiting, "one-node" => OneNode, "nodes-differ" => NodesDiffer }
    Shut { "adding" => Adding, "records-remain" => RecordsRemain, "upgrading" => Upgrading, "closed" => Closed, "copies-apart" => CopiesApart }
    Needless { "order-ended" => OrderEnded, "confirm-passed" => ConfirmPassed, "deadline-passed" => DeadlinePassed }
}

impl Of for State {
    fn of(v: &In) -> Option<Self> {
        State::ALL.into_iter().find(|s| Some(s.word()) == v.as_str())
    }
}

impl Of for Kind {
    fn of(v: &In) -> Option<Self> {
        Kind::ALL.into_iter().find(|k| Some(k.key()) == v.as_str())
    }
}

impl Of for Verdict {
    fn of(v: &In) -> Option<Self> {
        Verdict::ALL.into_iter().find(|k| Some(k.word()) == v.as_str())
    }
}

impl Of for Stuck {
    fn of(v: &In) -> Option<Self> {
        if let Some(at) = v.get("funder") {
            return At::of(at).map(Stuck::Funder);
        }
        if let Some(at) = v.get("payer") {
            return At::of(at).map(Stuck::Payer);
        }
        Some(match v.as_str()? {
            "recipient" => Stuck::Recipient,
            "wallet-empty" => Stuck::WalletEmpty,
            "wallet-holding" => Stuck::WalletHolding,
            "ledger" => Stuck::Ledger,
            "book" => Stuck::Book,
            "token" => Stuck::Token,
            _ => return None,
        })
    }
}

impl Of for Refusal {
    fn of(v: &In) -> Option<Self> {
        if let Some(name) = v.as_str() {
            return Refusal::named(name);
        }
        let inner = match v.get("bytes") {
            Some(b) => Inner::Bytes(Bytes::of(b)?.0),
            None => Inner::Refused(Box::new(Refusal::at(v.get("refused"))?)),
        };
        Some(Refusal::of_call(Of::at(v.get("call"))?, inner))
    }
}

impl Of for Dry {
    fn of(v: &In) -> Option<Self> {
        if v.as_str() == Some("passed") { Some(Dry::Passed) } else { Refusal::of(v).map(Dry::Refused) }
    }
}

impl Of for Gap {
    fn of(v: &In) -> Option<Self> {
        u64::of(v).map(Gap::NotRead)
    }
}

impl Of for Cause {
    fn of(_: &In) -> Option<Self> {
        None
    }
}

impl Of for Carried {
    fn of(v: &In) -> Option<Self> {
        match v.get("freezes") {
            Some(f) => Some(Carried::Sale { to: Of::at(v.get("to"))?, sellers: Of::at(v.get("sellers"))?, ties: Of::at(v.get("ties"))?, freezes: Of::of(f)? }),
            None => Some(Carried::Subscription { standing: Of::at(v.get("standing"))?, issues: Of::at(v.get("issues"))? }),
        }
    }
}

impl Of for Action {
    fn of(v: &In) -> Option<Self> {
        let company = [0x77; 20];
        Some(match v.get("act")?.as_str()? {
            "pay" => Action::Wallet(WalletAct::Pay { token: Of::at(v.get("token"))?, to: Of::at(v.get("to"))?, amount: Of::at(v.get("amount"))? }),
            "send" => Action::Upper { company, act: UpperAct::TransferSeats { to: Of::at(v.get("to"))?, seats: Of::at(v.get("seats"))? } },
            "freeze" => Action::UpperBook { company, act: BookAct::Freeze { deal: [0; 32], to: Of::at(v.get("to"))?, seats: Of::at(v.get("seats"))?, signers: Vec::new(), until: Of::at(v.get("until"))? } },
            "other" => Action::Unrecognised,
            _ => return None,
        })
    }
}

fn text(s: impl Into<String>) -> Value {
    Value::Str(s.into())
}

fn hex(b: &[u8]) -> Value {
    text(encode(b))
}

fn obj(rows: Vec<(&str, Value)>) -> Value {
    Value::Obj(rows.into_iter().map(|(k, v)| (k.to_string(), v)).collect())
}

fn list<T>(l: impl IntoIterator<Item = T>, f: impl Fn(T) -> Value) -> Value {
    Value::Arr(l.into_iter().map(f).collect())
}

fn number(n: impl ToString) -> Value {
    text(n.to_string())
}

fn maybe(v: Option<Value>) -> Value {
    v.unwrap_or(Value::Null)
}

fn place(p: Place) -> Value {
    text(format!("{}/{}", p.chain, encode(&p.at)))
}

fn gap(g: &Gap) -> Value {
    match g {
        Gap::NotSet(c) => text(format!("not-set/{c}")),
        Gap::NotRead(c) => text(format!("not-read/{c}")),
    }
}

fn of_register(r: &Register) -> Value {
    let cause = |c: &Cause| {
        text(match c {
            Cause::OneSided { .. } => "one-sided",
            Cause::OldAddress { .. } => "old-address",
            Cause::NotACompany { .. } => "not-a-company",
            Cause::PairMissing { .. } => "pair-missing",
            Cause::TwoOnOneChain { .. } => "two-on-one-chain",
            Cause::Closed { .. } => "closed",
        })
    };
    obj(vec![
        ("verdict", text(r.verdict.word())),
        ("copies", list(r.copies.iter(), |p| place(*p))),
        ("writable", list(r.writable.iter(), |p| place(*p))),
        ("causes", list(&r.causes, cause)),
        ("gaps", list(&r.gaps, gap)),
        ("heir", maybe(r.heir.known().map(|p| place(*p)))),
    ])
}

fn of_motion(m: &Motion) -> Value {
    let v = judge(m);
    obj(vec![
        ("capsule", text(v.capsule.word())),
        ("cause", maybe(v.cause.as_ref().map(|c| text(c.word())))),
        ("colour", text(v.capsule.colour().word())),
        ("keys", list(&v.keys, |k| text(k.word()))),
        ("owes", list(&v.owes, |l: &Lack| text(l.word()))),
        ("said", maybe(match &v.cause {
            Some(Why::Blocked(Blocked::Refused(r))) => Some(list(r.path(), text)),
            _ => None,
        })),
        ("state", text(v.state.word())),
        ("unfinal", maybe(v.unfinal.as_ref().map(|b| text(b.word())))),
        ("unread", maybe(v.unread.map(|c| text(c.word())))),
    ])
}

fn of_gate(s: &Signing) -> Value {
    let g = gate(s);
    obj(vec![
        ("maySign", Value::Bool(g.may_sign())),
        ("on", list(&g.on, |(c, id)| text(format!("{c}/{id}")))),
        ("refusals", list(&g.refusals, |r| text(r.chain().map_or_else(|| r.word().to_string(), |c| format!("{}/{c}", r.word()))))),
        ("shortWindow", list(g.short_window, number)),
        ("signBefore", maybe(g.sign_before.map(number))),
    ])
}

fn of_stage(d: &Deal) -> Value {
    let s = stage(d);
    obj(vec![("carry", list(to_carry(d), |(c, id)| text(format!("{c}/{id}")))), ("colour", text(s.colour(false).word())), ("mine", text(s.colour(true).word())), ("stage", text(s.word()))])
}

fn of_bid(s: &Standing) -> Value {
    let a = bid_state(s);
    obj(vec![("busy", text(a.busy.to_dec())), ("colour", text(a.state.colour().word())), ("refund", refunded(a.refund)), ("sold", maybe(a.sold.known().map(|n| text(n.to_dec())))), ("state", text(a.state.word()))])
}

fn refunded(r: Refund) -> Value {
    match r {
        Refund::Never => text("never"),
        Refund::Now => text("now"),
        Refund::After(t) => text(format!("after/{t}")),
        Refund::Frozen => text("frozen"),
        Refund::Unread => text("unread"),
    }
}

fn of_freezes(v: &In) -> Option<Value> {
    let freezes: Vec<Freeze> = Of::at(v.get("freezes"))?;
    let signers: Vec<At> = Of::at(v.get("signers"))?;
    let want = Wanted { deal: Of::at(v.get("deal"))?, to: Of::at(v.get("to"))?, seats: Of::at(v.get("seats"))?, signers: &signers };
    let (seller, now): (At, u128) = (Of::at(v.get("seller"))?, Of::at(v.get("now"))?);
    let ties: Read<Vec<(u64, u64)>> = Of::at(v.get("ties"))?;
    let lock: u64 = Of::at(v.get("lock"))?;
    let on = |of: Option<&Read<Vec<(u64, u64)>>>| match counted(&Holds { list: &freezes, ties: of, lock, sellers: &[seller] }, &want, now) {
        Some(Held::Moved(f)) => text(format!("moved/{}", f.id)),
        Some(Held::Yes(f)) => text(format!("yes/{}", f.id)),
        Some(Held::Over(f)) => text(format!("over/{}", f.id)),
        Some(Held::OtherSigners) => text("other-signers"),
        Some(Held::No) => text("no"),
        None => text("unread"),
    };
    Some(obj(vec![("bySeller", maybe(frozen_by(&freezes, &seller, &want, now).map(|f| number(f.id)))), ("elsewhere", on(None)), ("onPaying", on(Some(&ties))), ("pays", maybe(pays(&ties, lock).known().map(number)))]))
}

fn of_lock(v: &In) -> Option<Value> {
    let k: Lock = Of::at(v.get("lock"))?;
    let now: u128 = Of::at(v.get("now"))?;
    let standing: Read<Option<Vec<Call>>> = Of::at(v.get("standing"))?;
    let count: Read<u128> = Of::at(v.get("count"))?;
    let goes: Read<bool> = Of::at(v.get("goes"))?;
    Some(obj(vec![
        ("collect", text(collect(&k, &Of::at(v.get("book"))?, now, &standing, Of::at(v.get("receipt"))?, Of::at(v.get("takes"))?).word())),
        ("refund", refunded(k.refund(now, count, goes))),
        ("state", text(format!("{:?}", k.state(Of::at(v.get("restored"))?)))),
        ("slot", maybe(count.known().map(|n| text(format!("{:?}", slot(*n, k.posted, bool::at(v.get("going")) == Some(true), false)))))),
    ]))
}

fn of_person(v: &In) -> Option<Value> {
    let keys: Keys = Of::at(v.get("keys"))?;
    let who: Vec<Place> = Of::at(v.get("who"))?;
    Some(list(who, |p| match last(&keys, p) {
        Ok(l) => obj(vec![("last", hex(&l.at)), ("split", Value::Bool(l.split))]),
        Err(g) => obj(vec![("unread", gap(&g))]),
    }))
}

fn of_rolls(v: &In) -> Option<Value> {
    let rows: Vec<Roll> = Of::at(v.get("rolls"))?;
    let due: Vec<Due> = Of::at(v.get("due"))?;
    let m = rolls(&rows, &Of::at(v.get("keys"))?, &Of::at(v.get("companies"))?, &due);
    let (said, differ) = match &m.rolls {
        Rolls::Same => ("same", 0),
        Rolls::Differ(d) => ("differ", d.len()),
        Rolls::Unread(_) => ("unread", 0),
    };
    Some(obj(vec![("differ", number(differ)), ("said", text(said)), ("split", list(m.split, place))]))
}

fn of_amends(v: &In) -> Option<Value> {
    let others: Vec<Place> = Of::at(v.get("others"))?;
    Some(list(amends(&Of::at(v.get("records"))?, &others), |a| {
        text(match a {
            Amend::Record { chain, .. } => format!("record/{chain}"),
            Amend::Replace { chain, .. } => format!("replace/{chain}"),
            Amend::Strike { chain, .. } => format!("strike/{chain}"),
        })
    }))
}

fn of_receipt(v: &In) -> Option<Value> {
    let own = DealName::of(Of::at(v.get("chain"))?, &Of::at(v.get("book"))?, Of::at(v.get("lock"))?);
    let deal = Of::at(v.get("deal")).map_or(own, DealName);
    let signers: Vec<At> = Of::at(v.get("signers"))?;
    let sigs: Vec<Option<[u8; 65]>> = Of::at(v.get("sigs"))?;
    let sigs: Vec<Option<Receipt>> = sigs.into_iter().map(|s| s.map(Receipt)).collect();
    Some(obj(vec![("deal", hex(&own.0)), ("digest", hex(&deal.digest())), ("missing", list(deal.missing(&signers, &sigs), |a| hex(&a)))]))
}

fn of_ruler(v: &In) -> Option<Value> {
    let (now, until): (u128, u128) = (Of::at(v.get("now"))?, Of::at(v.get("until"))?);
    let ends: Vec<u128> = Of::at(v.get("ends"))?;
    Some(obj(vec![("otherNote", number(other_note(until))), ("payingNote", number(paying_note(until))), ("signBefore", maybe(sign_by(ends).map(number))), ("timeToFreeze", Value::Bool(time_to_freeze(now, until)))]))
}

fn of_issues(v: &In) -> Option<Value> {
    let issues: Vec<Proposed> = Of::at(v.get("issues"))?;
    let standing: Option<u64> = Of::at(v.get("standing"))?;
    Some(obj(vec![("farthest", maybe(farthest(&issues, standing).map(|p| number(p.id))))]))
}

fn of_note(v: &In) -> Option<Value> {
    let note = Note { deal: Of::at(v.get("deal"))?, signers: Of::at(v.get("signers"))?, until: Of::at(v.get("until"))? };
    Some(obj(vec![("data", hex(&note.bytes()))]))
}

fn ask(argv: &[OsString]) -> Option<Value> {
    let [verb, path] = argv else { return None };
    let v = read(&std::fs::read(path).ok()?).ok()?;
    let (feature, said) = match verb.to_str()? {
        "motion" => (Feature::K5, of_motion(&Motion::of(&v)?)),
        "register" => (Feature::K7, of_register(&register(&Of::at(v.get("of"))?, Of::at(v.get("from"))?))),
        "person" => (Feature::K7, of_person(&v)?),
        "rolls" => (Feature::K7, of_rolls(&v)?),
        "amends" => (Feature::K7, of_amends(&v)?),
        "gate" => (Feature::K6, of_gate(&Signing::of(&v)?)),
        "stage" => (Feature::K6, of_stage(&Deal::of(&v)?)),
        "bid" => (Feature::K6, of_bid(&Standing::of(&v)?)),
        "freezes" => (Feature::K6, of_freezes(&v)?),
        "lock" => (Feature::K6, of_lock(&v)?),
        "receipt" => (Feature::K6, of_receipt(&v)?),
        "ruler" => (Feature::K6, of_ruler(&v)?),
        "note" => (Feature::K6, of_note(&v)?),
        "issues" => (Feature::K6, of_issues(&v)?),
        _ => return None,
    };
    entry("ckr", feature, "");
    Some(said)
}

fn main() -> ExitCode {
    let argv: Vec<OsString> = std::env::args_os().skip(1).collect();
    match ask(&argv) {
        Some(said) => {
            let mut to = std::io::stdout().lock();
            if to.write_all(&seam::write(&said)).and_then(|()| to.flush()).is_ok() { ExitCode::SUCCESS } else { ExitCode::from(EXIT_MISUSE) }
        }
        None => {
            eprintln!("ckr: motion | register | person | rolls | amends | gate | stage | bid | freezes | lock | receipt | ruler | note | issues, each with one file of readings");
            ExitCode::from(EXIT_MISUSE)
        }
    }
}
