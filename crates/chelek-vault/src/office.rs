use crate::key::Address;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Seen {
    Both { root: Address, current: Address },
    One,
    Unread,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ChainSays {
    pub chain: u64,
    pub seen: Seen,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct InHand {
    pub key: Address,
    pub derived: Option<u32>,
    pub here: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Found {
    pub root: Address,
    pub current: Address,
    pub derived: Option<u32>,
    pub away: bool,
    pub behind: Vec<(u64, Address)>,
    pub unread: Vec<u64>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Judged {
    Found(Found),
    Split { one: (u64, Address), other: (u64, Address) },
    Unchecked { unread: Vec<u64> },
}

impl Judged {
    pub fn checked(&self) -> bool {
        matches!(self, Judged::Found(f) if f.unread.is_empty())
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Listed<'a> {
    pub root: Address,
    pub current: Address,
    pub own: &'a [Address],
}

pub fn judge(asked: Address, listed: Option<Listed<'_>>, oldest_first: &[InHand], says: &[ChainSays]) -> Judged {
    let mut heard: Vec<(u64, Address, Address)> = Vec::new();
    let mut unread = Vec::new();
    for c in says {
        match c.seen {
            Seen::Both { root, current } => heard.push((c.chain, root, current)),
            Seen::One | Seen::Unread => unread.push(c.chain),
        }
    }
    if heard.is_empty() {
        return Judged::Unchecked { unread };
    }
    let itself = |root: &Address| *root == asked || listed.is_some_and(|l| *root != l.root && l.own.contains(root));
    let theirs: Vec<(u64, Address)> = heard.iter().filter(|(_, root, _)| !itself(root)).map(|(c, root, _)| (*c, *root)).collect();
    if let Some(one) = theirs.first() {
        if let Some(other) = theirs.iter().find(|(_, r)| r != &one.1) {
            return Judged::Split { one: *one, other: *other };
        }
    }
    let root = theirs.first().map(|(_, r)| *r).or(listed.map(|l| l.root)).unwrap_or(asked);
    let said: Vec<Address> = heard.iter().map(|(_, _, now)| *now).collect();
    let place = |a: Address| oldest_first.iter().position(|h| h.key == a);
    let newest = oldest_first.iter().rposition(|h| said.contains(&h.key));
    let kept = listed.and_then(|l| place(l.current)).filter(|p| newest.is_some_and(|n| n < *p));
    let unlisted = said.iter().any(|a| place(*a).is_none()) && listed.is_some_and(|l| !said.contains(&l.current));
    let picked = if kept.is_some() && unlisted { None } else { kept.or(newest) };
    let strangers: Vec<Address> = said.iter().copied().filter(|a| picked.is_none() && place(*a).is_none()).collect();
    let (current, derived, away) = match picked.and_then(|i| oldest_first.get(i)) {
        Some(h) => (h.key, h.derived.filter(|_| h.here), !h.here),
        None => {
            let most = strangers.iter().copied().fold(None::<(Address, usize)>, |best, a| {
                let n = strangers.iter().filter(|x| **x == a).count();
                if best.is_some_and(|(_, m)| m >= n) { best } else { Some((a, n)) }
            });
            (most.map_or(asked, |(a, _)| a), None, true)
        }
    };
    let behind = heard.iter().filter(|(_, _, now)| *now != current).map(|(c, _, now)| (*c, *now)).collect();
    Judged::Found(Found { root, current, derived, away, behind, unread })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn a(n: u8) -> Address {
        Address([n; 20])
    }

    fn both(chain: u64, root: u8, current: u8) -> ChainSays {
        ChainSays { chain, seen: Seen::Both { root: a(root), current: a(current) } }
    }

    fn words() -> Vec<InHand> {
        (0..4u8).map(|g| InHand { key: a(10 + g), derived: Some(u32::from(g)), here: true }).collect()
    }

    fn found(j: Judged) -> Found {
        match j {
            Judged::Found(f) => f,
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn a_key_never_moved_is_its_own_root_and_in_office() {
        let f = found(judge(a(10), None, &words(), &[both(1, 10, 10), both(10, 10, 10)]));
        assert_eq!((f.root, f.current, f.derived, f.away, f.behind.len(), f.unread.len()), (a(10), a(10), Some(0), false, 0, 0));
    }

    #[test]
    fn chains_part_way_through_a_change_give_the_latest_generation_and_name_the_rest() {
        let f = found(judge(a(10), None, &words(), &[both(1, 10, 12), both(10, 10, 10), both(8453, 10, 13), ChainSays { chain: 7, seen: Seen::Unread }]));
        assert_eq!((f.current, f.derived), (a(13), Some(3)), "victim: one restored from words in the middle of a key change, signing with a key already replaced");
        assert_eq!(f.behind, [(1, a(12)), (10, a(10))], "the chains whose change is unfinished");
        assert_eq!(f.unread, [7]);
    }

    #[test]
    fn a_chain_that_answers_the_key_itself_as_root_is_no_conflict() {
        let f = found(judge(a(10), None, &words(), &[both(1, 10, 10), both(10, 5, 10)]));
        assert_eq!((f.root, f.current, f.derived), (a(5), a(10), Some(0)), "new words whose first key took over an older root on one chain so far");
    }

    #[test]
    fn two_other_roots_are_not_chosen_between() {
        assert_eq!(judge(a(10), None, &words(), &[both(1, 5, 10), both(10, 10, 10), both(8453, 6, 10)]), Judged::Split { one: (1, a(5)), other: (8453, a(6)) });
    }

    #[test]
    fn a_key_in_office_that_is_none_of_ours_is_away_and_one_of_ours_wins_over_it() {
        let f = found(judge(a(10), None, &words(), &[both(1, 10, 77), both(10, 10, 88), both(8453, 10, 88)]));
        assert_eq!((f.current, f.derived, f.away), (a(88), None, true), "the key most chains name");
        assert_eq!(f.behind, [(1, a(77))]);
        let f = found(judge(a(10), None, &words(), &[both(1, 10, 77), both(10, 10, 11)]));
        assert_eq!((f.current, f.away, f.behind), (a(11), false, vec![(1, a(77))]));
    }

    #[test]
    fn one_place_or_none_answering_changes_nothing() {
        let j = judge(a(10), None, &words(), &[ChainSays { chain: 1, seen: Seen::One }, ChainSays { chain: 10, seen: Seen::Unread }]);
        assert_eq!(j, Judged::Unchecked { unread: vec![1, 10] }, "victim: one whose key is moved on the word of a single lying node");
        assert!(!j.checked());
        assert_eq!(judge(a(10), None, &words(), &[]), Judged::Unchecked { unread: Vec::new() });
    }

    #[test]
    fn the_key_in_office_never_goes_back_to_one_the_register_knows_as_older() {
        let own = [a(5), a(10)];
        let listed = Listed { root: a(5), current: a(10), own: &own };
        let keys = |here| [InHand { key: a(5), derived: None, here: true }, InHand { key: a(10), derived: Some(0), here }];
        let half = [both(10, 5, 10), both(1, 5, 5)];
        let f = found(judge(a(5), Some(listed), &keys(true), &half));
        assert_eq!((f.current, f.derived, f.away, f.behind), (a(10), Some(0), false, vec![(1, a(5))]));
        let f = found(judge(a(5), Some(listed), &keys(true), &[ChainSays { chain: 10, seen: Seen::Unread }, both(1, 5, 5)]));
        assert_eq!((f.current, f.unread, f.behind), (a(10), vec![10], vec![(1, a(5))]), "victim: one whose changed chain does not answer today, and who signs with the old key again");
        let f = found(judge(a(5), Some(listed), &keys(false), &half));
        assert_eq!((f.current, f.away), (a(10), true), "not here, and still the newest");
    }

    #[test]
    fn a_chain_where_a_later_key_is_its_own_root_does_not_take_the_root_away() {
        let own = [a(5), a(10)];
        let listed = Listed { root: a(5), current: a(10), own: &own };
        let keys = [InHand { key: a(10), derived: Some(0), here: true }];
        for asked in [a(5), a(10)] {
            assert_eq!(found(judge(asked, Some(listed), &keys, &[both(1, 10, 10)])).root, a(5), "victim: one whose seats are held under the first key of all");
        }
        assert!(matches!(judge(a(10), Some(listed), &keys, &[both(10, 5, 10), both(1, 6, 10)]), Judged::Split { .. }));
    }
}
