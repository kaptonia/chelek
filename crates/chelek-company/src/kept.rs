use std::collections::{BTreeMap, BTreeSet};

use chelek_chain::kept::Shelf;
use chelek_literals::json::In;
use chelek_literals::u256::U256;
use chelek_proposal::{Call, Minted};
use chelek_rules::motion::Recorded;
use chelek_rules::read::{Place, Read};
use chelek_scan::fault::R;
use chelek_scan::reading::{bytes, change, fixed, number, part, small, text};
use chelek_standard::met::{Laid, Met, Row as Told, Since};
use chelek_standard::present::{Contract, Presence};
use chelek_store::writer::Pen;

use crate::copy::Posted;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Row {
    Seen(u64),
    Lasting(Box<Posted>),
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Lasting(pub BTreeMap<u64, Row>);

impl Lasting {
    pub fn of(&self, id: u64) -> Option<&Posted> {
        match self.0.get(&id) {
            Some(Row::Lasting(p)) => Some(p),
            _ => None,
        }
    }

    pub fn after(&self, all: &[(u64, Read<Posted>)], twice: &BTreeSet<u64>, block: u64, finalized: Option<u64>) -> Lasting {
        let mut out = self.clone();
        for (id, p) in all.iter().filter(|(id, _)| twice.contains(id)) {
            let Read::Is(p) = p else { continue };
            if !p.settled() {
                out.0.remove(id);
                continue;
            }
            let passed = match out.0.get(id) {
                Some(Row::Lasting(_)) => continue,
                Some(Row::Seen(b)) => finalized.is_some_and(|f| f >= *b),
                None => false,
            };
            if passed {
                out.0.insert(*id, Row::Lasting(Box::new(p.clone())));
            } else {
                out.0.entry(*id).or_insert(Row::Seen(block));
            }
        }
        out
    }
}

fn row(cells: Vec<(&str, In)>) -> In {
    In::Obj(cells.into_iter().map(|(k, v)| (k.to_string(), v)).collect())
}

fn wide(n: u128) -> In {
    In::Str(n.to_string())
}

fn dec(v: &U256) -> In {
    In::Str(v.to_dec())
}

fn count(v: Option<&In>) -> Option<u128> {
    v?.as_str()?.parse().ok()
}

fn word(v: Option<&In>) -> Option<U256> {
    U256::from_dec(v?.as_str()?)
}

fn written(p: &Posted) -> In {
    let state = match p.state {
        Recorded::Executed => "executed",
        Recorded::Objected => "objected",
        Recorded::Pending | Recorded::Final => "open",
    };
    let call = |c: &Call| row(vec![("to", text(&c.to)), ("value", dec(&c.value)), ("data", text(&c.data))]);
    let mint = |m: &Minted| row(vec![("holder", text(&m.holder)), ("payer", text(&m.payer)), ("seats", dec(&m.seats)), ("amount", dec(&m.amount))]);
    row(vec![
        ("proposer", text(&p.proposer)),
        ("state", In::Str(state.into())),
        ("structural", In::Bool(p.structural)),
        ("deadline", wide(p.deadline)),
        ("expiry", wide(p.expiry)),
        ("token", text(&p.token)),
        ("share", dec(&p.share)),
        ("window", wide(p.window)),
        ("digest", text(&p.digest)),
        ("fileHash", text(&p.file_hash)),
        ("calls", In::Arr(p.calls.iter().map(call).collect())),
        ("issue", In::Arr(p.issue.iter().map(mint).collect())),
        ("affirmers", In::Arr(p.affirmers.iter().map(|a| text(a)).collect())),
        ("seatsAtPosting", wide(p.seats_at_posting)),
        ("epoch", number(u64::from(p.epoch))),
    ])
}

fn read_back(id: u64, v: &In) -> Option<Posted> {
    let call = |c: &In| Some(Call { to: fixed(c.get("to")?)?, value: word(c.get("value"))?, data: bytes(c.get("data")?)? });
    let mint = |m: &In| Some(Minted { holder: fixed(m.get("holder")?)?, payer: fixed(m.get("payer")?)?, seats: word(m.get("seats"))?, amount: word(m.get("amount"))? });
    Some(Posted {
        id,
        proposer: fixed(v.get("proposer")?)?,
        state: match v.get("state")?.as_str()? {
            "executed" => Recorded::Executed,
            "objected" => Recorded::Objected,
            _ => return None,
        },
        structural: matches!(v.get("structural")?, In::Bool(true)),
        deadline: count(v.get("deadline"))?,
        expiry: count(v.get("expiry"))?,
        token: fixed(v.get("token")?)?,
        share: word(v.get("share"))?,
        window: count(v.get("window"))?,
        digest: fixed(v.get("digest")?)?,
        file_hash: fixed(v.get("fileHash")?)?,
        calls: v.get("calls")?.as_arr()?.iter().map(call).collect::<Option<_>>()?,
        issue: v.get("issue")?.as_arr()?.iter().map(mint).collect::<Option<_>>()?,
        affirmers: v.get("affirmers")?.as_arr()?.iter().map(fixed).collect::<Option<_>>()?,
        seats_at_posting: count(v.get("seatsAtPosting"))?,
        epoch: u32::try_from(small(v.get("epoch")?)?).ok()?,
        affirmed: Read::Moot,
    })
}

fn place(p: &Place) -> String {
    format!("company-{}-{}", p.chain, &chelek_standard::hexes::hex_of(&p.at)[2..])
}

impl Lasting {
    pub fn written(&self) -> In {
        let one = |(id, r): (&u64, &Row)| match r {
            Row::Seen(b) => row(vec![("id", number(*id)), ("seen", number(*b))]),
            Row::Lasting(p) => row(vec![("id", number(*id)), ("lasting", written(p))]),
        };
        In::Arr(self.0.iter().map(one).collect())
    }

    pub fn read(v: &In) -> Lasting {
        let one = |r: &In| {
            let id = small(r.get("id")?)?;
            match (r.get("seen"), r.get("lasting")) {
                (Some(b), _) => Some((id, Row::Seen(small(b)?))),
                (_, Some(p)) => Some((id, Row::Lasting(Box::new(read_back(id, p)?)))),
                _ => None,
            }
        };
        Lasting(v.as_arr().into_iter().flatten().filter_map(one).collect())
    }

    pub fn load(shelf: &Shelf, of: &Place) -> R<Lasting> {
        Ok(part(shelf, &place(of))?.map(|v| Lasting::read(&v)).unwrap_or_default())
    }

    pub fn save(&self, shelf: &Shelf, pen: &Pen, of: &Place) -> R<()> {
        change(shelf, pen, &place(of), |_| self.written())
    }
}

fn met_at(chain: u64) -> String {
    format!("met-{chain}")
}

pub fn met_written(m: &Met) -> In {
    let since = |s: Since| match s {
        Since::Seen(b) => ("seen", number(b)),
        Since::Lasting => ("lasting", In::Bool(true)),
    };
    let companies = m.companies.iter().map(|(at, r)| row(vec![("company", text(at)), ("salt", text(&r.what)), since(r.since)]));
    let ground = m.ground.iter().map(|(c, r)| row(vec![("ground", In::Str(c.word().into())), ("at", text(&r.what.at)), ("code", In::Str(r.what.code.clone())), since(r.since)]));
    In::Arr(companies.chain(ground).collect())
}

pub fn met_read(v: &In) -> Met {
    let mut out = Met::default();
    for r in v.as_arr().into_iter().flatten() {
        let since = match (r.get("seen").and_then(small), r.get("lasting")) {
            (Some(b), None) => Since::Seen(b),
            (None, Some(In::Bool(true))) => Since::Lasting,
            _ => continue,
        };
        if let (Some(at), Some(what)) = (r.get("company").and_then(fixed), r.get("salt").and_then(fixed)) {
            out.companies.insert(at, Told { what, since });
        }
        if let (Some(c), Some(at), Some(code)) = (r.get("ground").and_then(In::as_str).and_then(Contract::of), r.get("at").and_then(fixed), r.get("code").and_then(In::as_str)) {
            out.ground.insert(c, Told { what: Laid { at, code: code.into() }, since });
        }
    }
    out
}

pub fn met(shelf: &Shelf, chain: u64) -> R<Met> {
    Ok(part(shelf, &met_at(chain))?.map(|v| met_read(&v)).unwrap_or_default())
}

pub fn keep_met(shelf: &Shelf, pen: &Pen, ground: &Presence, block: u64, finalized: impl FnOnce() -> Option<u64>) -> R<()> {
    let heard = ground.heard();
    if heard.is_empty() {
        return Ok(());
    }
    let waits = ground.met.companies.values().map(|r| r.since).chain(ground.met.ground.values().map(|r| r.since)).any(|s| s != Since::Lasting);
    let finalized = if waits { finalized() } else { None };
    if ground.met.after(&heard, block, finalized) == ground.met {
        return Ok(());
    }
    change(shelf, pen, &met_at(ground.chain), |was| met_written(&was.map(met_read).unwrap_or_default().after(&heard, block, finalized)))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn posted(id: u64, state: Recorded) -> Posted {
        Posted {
            id,
            proposer: [1; 20],
            state,
            structural: true,
            deadline: 7,
            expiry: u128::MAX,
            token: [2; 20],
            share: U256::MAX,
            window: 3_600,
            digest: [3; 32],
            file_hash: [4; 32],
            calls: vec![Call { to: [5; 20], value: U256::ONE, data: vec![1, 2, 3] }, Call { to: [6; 20], value: U256::ZERO, data: vec![] }],
            issue: vec![Minted { holder: [7; 20], payer: [0; 20], seats: U256::ONE, amount: U256::ZERO }],
            affirmers: vec![[8; 20], [9; 20]],
            seats_at_posting: 20,
            epoch: 3,
            affirmed: Read::Moot,
        }
    }

    #[test]
    fn what_was_met_reads_back_and_a_row_of_another_form_is_left_out() {
        let laid = Laid::of(Contract::Book).expect("pinned");
        let m = Met {
            companies: BTreeMap::from([([1; 20], Told { what: [2; 32], since: Since::Lasting }), ([3; 20], Told { what: [4; 32], since: Since::Seen(9) })]),
            ground: BTreeMap::from([(Contract::Book, Told { what: laid.clone(), since: Since::Seen(7) }), (Contract::Multicall, Told { what: Laid { code: String::new(), ..laid }, since: Since::Lasting })]),
        };
        assert_eq!(met_read(&met_written(&m)), m);
        let In::Arr(mut rows) = met_written(&m) else { panic!("rows") };
        rows.push(row(vec![("company", text(&[5; 20])), ("salt", text(&[6; 32])), ("lasting", In::Bool(false))]));
        rows.push(row(vec![("ground", In::Str("a later contract".into())), ("at", text(&[5; 20])), ("code", In::Str("0x".into())), ("seen", number(1))]));
        assert_eq!((met_read(&In::Arr(rows)), met_read(&In::Null)), (m, Met::default()));
    }

    #[test]
    fn a_settled_proposal_lasts_only_once_the_block_it_was_seen_in_is_final() {
        let two = BTreeSet::from([4]);
        let done = |s| vec![(4, Read::Is(posted(4, s)))];
        let first = Lasting::default().after(&done(Recorded::Executed), &two, 100, Some(90));
        assert_eq!(first.of(4), None, "victim: a holder shown a payment as made that a fork took back, and never asked about again");
        assert_eq!(first.after(&done(Recorded::Executed), &two, 101, Some(99)).of(4), None);
        assert_eq!(first.after(&done(Recorded::Final), &two, 101, Some(100)), Lasting::default(), "the fork took it back");
        assert_eq!(first.after(&[(4, Read::Unread)], &two, 101, Some(100)), first);
        assert_eq!(first.after(&done(Recorded::Executed), &two, 160, None).of(4), None);
        let kept = first.after(&done(Recorded::Executed), &two, 160, Some(100));
        assert_eq!(kept.of(4), Some(&posted(4, Recorded::Executed)));
        let alone = BTreeSet::new();
        assert_eq!(Lasting::default().after(&done(Recorded::Executed), &alone, 100, Some(90)), Lasting::default(), "victim: a holder shown for ever a payment one lying node made up");
        assert_eq!((first.after(&done(Recorded::Executed), &alone, 160, Some(100)), first.after(&done(Recorded::Pending), &alone, 160, Some(100))), (first.clone(), first.clone()), "one place alone neither settles it nor takes it back");
        assert!(Lasting::default().after(&done(Recorded::Pending), &two, 1, Some(9)).0.is_empty(), "one past its expiry with nobody to carry it out is read again each time");
        assert_eq!(Lasting::read(&kept.written()), kept);
        assert_eq!(Lasting::read(&first.written()), first);
        assert_eq!(Lasting::read(&In::Null), Lasting::default());
    }
}
