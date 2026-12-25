use std::collections::{BTreeMap, BTreeSet};

use chelek_rules::copies::{amends, firm, register, Amend, Cause, Company, Copies, Gap, Register, Verdict};
use chelek_rules::read::{At, Place, Read};

const ETH: u64 = 1;
const OP: u64 = 10;
const BASE: u64 = 8453;

fn at(n: u8) -> At {
    let mut a = [0; 20];
    a[19] = n;
    a
}

fn place(chain: u64, n: u8) -> Place {
    Place { chain, at: at(n) }
}

const A: u8 = 0xa1;
const B: u8 = 0xb1;
const C: u8 = 0xc1;

#[derive(Clone)]
struct World(Copies);

impl World {
    fn new() -> World {
        World(Copies { chains: BTreeSet::from([ETH, OP, BASE]), read: BTreeMap::new() })
    }

    fn stand(mut self, p: Place) -> World {
        self.0.read.insert(p, Company { standard: Read::Is(true), successor: Read::Is(None), current: Read::Is(p.at), records: Read::Is(BTreeMap::new()), predecessor: Read::Is(None) });
        self
    }

    fn change(mut self, p: Place, f: impl FnOnce(&mut Company)) -> World {
        f(self.0.read.get_mut(&p).expect("it stands"));
        self
    }

    fn record(self, by: Place, of: Place) -> World {
        self.change(by, |c| {
            let Read::Is(r) = &mut c.records else { panic!("read") };
            r.insert(of.chain, of.at);
        })
    }

    fn both(self, x: Place, y: Place) -> World {
        self.record(x, y).record(y, x)
    }

    fn succeed(self, line: &[Place]) -> World {
        let end = line[line.len() - 1].at;
        line.windows(2).fold(self, |w, p| w.change(p[0], |c| c.successor = Read::Is(Some(p[1].at))).change(p[1], |c| c.predecessor = Read::Is(Some(p[0].at)))).all(line, |c| c.current = Read::Is(end))
    }

    fn all(self, line: &[Place], f: impl Fn(&mut Company)) -> World {
        line.iter().fold(self, |w, p| w.change(*p, &f))
    }

    fn dark(mut self, chain: u64) -> World {
        self.0.read.retain(|p, _| p.chain != chain);
        self
    }

    fn ask(&self, p: Place) -> Register {
        register(&self.0, p)
    }
}

fn three() -> (World, Place, Place, Place) {
    let (a, b, c) = (place(ETH, A), place(OP, B), place(BASE, C));
    (World::new().stand(a).stand(b).stand(c), a, b, c)
}

fn said(r: &Register) -> (Verdict, &[Place], &[Place], &[Cause]) {
    (r.verdict, &r.copies, &r.writable, &r.causes)
}

#[test]
fn one_company_vector_1_three_that_record_each_other_are_aligned() {
    let (w, a, b, c) = three();
    let w = w.both(a, b).both(a, c).both(b, c);
    for p in [a, b, c] {
        assert_eq!(said(&w.ask(p)), (Verdict::Aligned, &[a, b, c][..], &[a, b, c][..], &[][..]));
        assert_eq!(firm(&w.0, p), Ok(a));
    }
}

#[test]
fn one_company_vector_2_one_with_no_record_is_single() {
    let (w, a, ..) = three();
    assert_eq!(said(&w.ask(a)), (Verdict::Single, &[a][..], &[a][..], &[][..]));
}

#[test]
fn one_company_vector_3_three_with_one_record_missing_stand_apart() {
    let (w, a, b, c) = three();
    let w = w.both(a, b).both(a, c).record(c, b);
    let causes = [Cause::OneSided { by: c, of: b }, Cause::PairMissing { one: b, other: c }];
    for p in [a, b, c] {
        assert_eq!(said(&w.ask(p)), (Verdict::Apart, &[a, b, c][..], &[a][..], &causes[..]), "victim: a buyer who signs while one chain does not know the other");
    }
}

#[test]
fn one_company_vector_4_a_chain_only_one_side_added_is_seen_from_the_side_that_did_not() {
    let (w, a, b, c) = three();
    let w = w.both(a, b).record(c, a).record(c, b).record(a, c);
    let r = w.ask(b);
    assert_eq!(said(&r), (Verdict::Apart, &[a, b, c][..], &[a][..], &[Cause::OneSided { by: c, of: b }, Cause::PairMissing { one: b, other: c }][..]));
}

#[test]
fn one_company_vectors_5_and_6_a_stranger_that_records_a_company_moves_only_itself() {
    let (w, a, b, e) = three();
    let w = w.both(a, b).record(e, a);
    assert_eq!(said(&w.ask(a)), (Verdict::Aligned, &[a, b][..], &[a, b][..], &[][..]), "victim: a company whose market a stranger closes by one record");
    let r = w.ask(e);
    assert_eq!(said(&r), (Verdict::Residual, &[e][..], &[e][..], &[Cause::OneSided { by: e, of: a }][..]));
    assert!(!r.verdict.settles());
    assert_eq!((firm(&w.0, e), firm(&w.0, b)), (Ok(e), Ok(a)));
}

#[test]
fn one_company_vector_7_a_record_of_what_is_no_company_stands_apart_though_it_records_back() {
    let (w, a, b, outside) = three();
    let w = w.both(a, b).both(a, outside).change(outside, |c| c.standard = Read::Is(false));
    for p in [a, b] {
        assert_eq!(said(&w.ask(p)), (Verdict::Apart, &[a, b][..], &[a, b][..], &[Cause::NotACompany { by: a, of: outside }][..]));
    }
    assert_eq!(w.ask(outside).verdict, Verdict::NotACompany);
}

#[test]
fn one_company_vector_8_a_chain_not_read_is_neither_aligned_nor_apart() {
    let (w, a, b, c) = three();
    let w = w.both(a, b).both(a, c).both(b, c).dark(OP);
    let r = w.ask(a);
    assert_eq!((r.verdict, &r.copies[..], &r.writable[..], &r.gaps[..]), (Verdict::Unread, &[a, c][..], &[a, c][..], &[Gap::NotRead(OP)][..]));
    assert_eq!(w.ask(b).verdict, Verdict::Unread, "the anchor's own chain");
    let mut unset = w.clone();
    unset.0.chains.remove(&OP);
    assert_eq!(unset.ask(a).gaps, [Gap::NotSet(OP)]);
    assert_eq!(firm(&w.0, a), Err(Gap::NotRead(OP)));
}

#[test]
fn one_company_vector_9_one_side_upgraded_and_the_other_still_records_the_old_address() {
    let (old, new, b) = (place(ETH, A), place(ETH, A + 1), place(OP, B));
    let w = World::new().stand(old).stand(new).stand(b).both(old, b).record(new, b).succeed(&[old, new]);
    let r = w.ask(old);
    assert_eq!((r.verdict, r.heir), (Verdict::Closed, Read::Is(new)));
    for p in [new, b] {
        assert_eq!(said(&w.ask(p)), (Verdict::Apart, &[new, b][..], &[][..], &[Cause::OldAddress { by: b, old, now: new }, Cause::PairMissing { one: new, other: b }][..]));
    }
    let dark = w.dark(OP);
    assert_eq!((dark.ask(old).verdict, dark.ask(old).heir), (Verdict::Closed, Read::Is(new)), "victim: an owner sent to no successor because another chain does not answer");
    let not = dark.change(old, |c| c.standard = Read::Is(false));
    assert_eq!(not.ask(old).verdict, Verdict::NotACompany);
}

#[test]
fn one_company_vector_10_two_that_both_upgraded_are_aligned_and_the_old_records_do_not_count() {
    let (a, a2, b, b2) = (place(ETH, A), place(ETH, A + 1), place(OP, B), place(OP, B + 1));
    let w = World::new().stand(a).stand(a2).stand(b).stand(b2).both(a, b).both(a2, b2).succeed(&[a, a2]).succeed(&[b, b2]);
    for p in [a2, b2] {
        assert_eq!(said(&w.ask(p)), (Verdict::Aligned, &[a2, b2][..], &[a2, b2][..], &[][..]));
    }
}

#[test]
fn one_company_vector_11_a_pointer_aimed_at_a_stranger_makes_no_heir() {
    let (w, a, b, _) = three();
    let e = place(ETH, 0xe1);
    let w = w.both(a, b).stand(e).change(e, |c| c.successor = Read::Is(Some(at(A))));
    assert_eq!(said(&w.ask(a)), (Verdict::Aligned, &[a, b][..], &[a, b][..], &[][..]));
    let r = w.ask(e);
    assert_eq!((r.verdict, r.heir), (Verdict::Closed, Read::Moot), "victim: a holder led from a dead company into one that never took it up");
}

#[test]
fn one_company_vector_12_a_chain_the_others_struck_keeps_its_own_records_until_it_strikes_them() {
    let (w, a, b, c) = three();
    let w = w.both(a, b).record(c, a).record(c, b);
    assert_eq!(w.ask(a).verdict, Verdict::Aligned);
    assert_eq!(said(&w.ask(c)), (Verdict::Residual, &[c][..], &[c][..], &[Cause::OneSided { by: c, of: a }, Cause::OneSided { by: c, of: b }][..]));
}

#[test]
fn a_company_upgraded_twice_is_found_from_its_oldest_address() {
    let line = [place(ETH, 1), place(ETH, 2), place(ETH, 3)];
    let b = place(OP, B);
    let w = line.iter().fold(World::new(), |w, p| w.stand(*p)).stand(b).both(line[2], b).record(line[0], b).succeed(&line);
    for old in &line[..2] {
        let r = w.ask(*old);
        assert_eq!((r.verdict, r.heir), (Verdict::Closed, Read::Is(line[2])), "victim: an owner of the first contract told there is no successor, since the book answers the end of the record and not the next step");
    }
    assert_eq!(w.ask(line[2]).verdict, Verdict::Aligned);
    assert_eq!(firm(&w.0, line[0]), Ok(line[2]));
    let half = w.clone().change(line[1], |c| c.current = Read::Unread);
    assert_eq!((half.ask(line[0]).verdict, half.ask(line[0]).heir), (Verdict::Closed, Read::Unread));
    assert_eq!(half.ask(line[2]).verdict, Verdict::Unread, "whether the old address is its own past is not known");
    let past = w.change(line[2], |c| c.predecessor = Read::Unread);
    assert_eq!(past.ask(line[2]).verdict, Verdict::Unread, "victim: a buyer told one chain is all there is while an older contract records another");
}

#[test]
fn two_on_one_chain_and_one_closed_with_no_heir_are_named() {
    let (a, a2, b, b2) = (place(ETH, A), place(ETH, A + 1), place(OP, B), place(OP, B + 1));
    let w = World::new().stand(a).stand(a2).stand(b).stand(b2).both(a, b).both(a2, b2).succeed(&[a, a2]);
    for p in [a2, b, b2] {
        assert!(w.ask(p).causes.contains(&Cause::TwoOnOneChain { one: b, other: b2 }), "{:?}", w.ask(p));
    }
    let (w, a, b, _) = three();
    let w = w.both(a, b).change(b, |c| c.successor = Read::Is(Some(at(0x77)))).stand(place(OP, 0x77));
    assert_eq!(said(&w.ask(a)), (Verdict::Apart, &[a, b][..], &[][..], &[Cause::PairMissing { one: a, other: b }, Cause::Closed { at: b }][..]));
}

#[test]
fn whichever_copy_is_asked_the_answer_is_the_same_with_records_missing_at_random() {
    let mut seed = 0x9e37_79b9_7f4a_7c15u64;
    let mut roll = |n: u64| {
        seed ^= seed << 13;
        seed ^= seed >> 7;
        seed ^= seed << 17;
        seed % n
    };
    let chains = [ETH, OP, BASE, 42161];
    let (mut asked, mut kinds) = (0, BTreeSet::new());
    for _ in 0..20_000 {
        let mut w = World::new();
        w.0.chains.insert(42161);
        let mut lines = Vec::new();
        for (i, chain) in chains.iter().enumerate() {
            let line: Vec<Place> = (0..=roll(3) as u8).map(|g| place(*chain, 16 * (i as u8 + 1) + g)).collect();
            w = line.iter().fold(w, |w, p| w.stand(*p)).succeed(&line);
            lines.push(line);
        }
        let every: Vec<Place> = lines.iter().flatten().copied().collect();
        for x in &every {
            for y in every.iter().filter(|y| y.chain != x.chain) {
                if roll(100) < 45 {
                    w = w.record(*x, *y);
                }
            }
        }
        for p in &every {
            match roll(40) {
                0 => w = w.change(*p, |c| c.records = Read::Unread),
                1 => w = w.change(*p, |c| c.predecessor = Read::Unread),
                2 => w = w.change(*p, |c| c.current = Read::Unread),
                3 => w = w.change(*p, |c| c.standard = Read::Is(false)),
                4 => w = w.change(*p, |c| c.successor = Read::Is(Some(at(0xee)))).stand(place(p.chain, 0xee)),
                _ => {}
            }
        }
        for line in &lines {
            let here = w.ask(line[line.len() - 1]);
            kinds.insert(here.verdict.word());
            for p in here.copies.iter().filter(|p| matches!(w.0.read[p].successor, Read::Is(None))) {
                assert_eq!(w.ask(*p), here, "victim: two holders of one company who see two companies; asked from {p:?}\n{:#?}", w.0);
                asked += 1;
            }
        }
    }
    assert!(asked > 60_000, "{asked}");
    assert_eq!(kinds.len(), 7, "{kinds:?}");
}

#[test]
fn what_a_chain_must_write_is_one_of_three_and_nothing_where_it_is_right() {
    let have = BTreeMap::from([(OP, at(B)), (BASE, at(0x99)), (42161, at(0x42))]);
    let want = [place(ETH, A), place(OP, B), place(BASE, C)];
    assert_eq!(amends(&have, &want), [Amend::Record { chain: ETH, at: at(A) }, Amend::Replace { chain: BASE, from: at(0x99), to: at(C) }, Amend::Strike { chain: 42161, at: at(0x42) }], "victim: a company whose proposal records over a record the book refuses to overwrite");
    assert_eq!(amends(&BTreeMap::new(), &[]), []);
}

#[test]
fn a_company_whose_records_are_read_on_one_chain_alone_is_unread() {
    let text = std::fs::read(std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tools/samples/chain.json")).expect("the sample");
    let v = chelek_literals::json::read(&text).expect("JSON");
    let hex = |s: Option<&chelek_literals::json::In>| s.and_then(|s| s.as_str()).and_then(chelek::hexfmt::decode).expect("hex");
    let lines = v.get("lines").and_then(|l| l.as_arr()).expect("lines");
    let line = |name: &str, key: &str| hex(lines.iter().find(|l| l.get("name").and_then(|n| n.as_str()) == Some(name)).and_then(|l| l.get(key)));
    let chains = line("s2.chainsOf.ret", "value");
    let number = |w: &[u8]| u64::from_be_bytes(w[24..32].try_into().expect("8"));
    let list: Vec<u64> = chains[64..].chunks(32).map(number).collect();
    assert_eq!((number(&chains[32..64]), &list[..]), (2, &[OP, BASE][..]));
    let copy: At = line("s2.copyOf10.ret", "value")[12..].try_into().expect("20");
    let me = Place { chain: 31337, at: hex(v.get("world").and_then(|w| w.get("co"))).try_into().expect("20") };
    let mut w = World::new().stand(me).record(me, Place { chain: OP, at: copy });
    w.0.chains.insert(31337);
    let r = w.ask(me);
    assert_eq!((r.verdict, r.copies, r.gaps), (Verdict::Unread, vec![me], vec![Gap::NotRead(OP)]));
}
