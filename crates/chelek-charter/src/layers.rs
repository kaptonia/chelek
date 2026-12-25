use std::collections::{HashMap, HashSet};
use std::hash::Hash;

use chelek_literals::constants::LEAD_SECS;

use crate::schedule::Schedule;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Table<K> {
    pub schedule: Schedule,
    pub companies: Vec<K>,
}

pub type Read<'a, K> = &'a dyn Fn(&K) -> Option<Table<K>>;

struct Asked<'a, K> {
    read: Read<'a, K>,
    known: HashMap<(K, usize), (u128, HashSet<K>)>,
    above: Vec<K>,
}

pub fn answered_by<K: Clone + Eq + Hash>(company: &K, now: u64, read: Read<'_, K>) -> Option<u128> {
    let mut asked = Asked { read, known: HashMap::new(), above: Vec::new() };
    answer(&mut asked, company, now.into()).map(|a| a.done)
}

struct Answer<K> {
    done: u128,
    below: HashSet<K>,
    cut: bool,
}

fn answer<K: Clone + Eq + Hash>(asked: &mut Asked<'_, K>, company: &K, t: u128) -> Option<Answer<K>> {
    let key = (company.clone(), asked.above.len());
    if let Some((done, below)) = asked.known.get(&key) {
        if !asked.above.iter().any(|c| below.contains(c)) {
            return Some(Answer { done: *done, below: below.clone(), cut: false });
        }
    }
    let table = (asked.read)(company)?;
    let received = t.saturating_add(LEAD_SECS.into());
    let mut done = table.schedule.deadline(received, table.schedule.window());
    let mut below = HashSet::from([company.clone()]);
    let mut cut = false;
    asked.above.push(company.clone());
    for next in &table.companies {
        if asked.above.contains(next) {
            cut |= next != company;
            continue;
        }
        let a = answer(asked, next, received)?;
        done = done.max(a.done);
        below.extend(a.below);
        cut |= a.cut;
    }
    asked.above.pop();
    let done = done.saturating_add(LEAD_SECS.into());
    if !cut {
        asked.known.insert(key, (done, below.clone()));
    }
    Some(Answer { done, below, cut })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::schedule::Minutes;

    fn office(window: u64) -> Schedule {
        Schedule::over(window, 480, &Minutes::of((0..5).flat_map(|d| (540..1_080).map(move |m| d * 1_440 + m)))).expect("a schedule")
    }

    fn graph(rows: &[(u32, u64, &[u32])]) -> impl Fn(&u32) -> Option<Table<u32>> {
        let rows: HashMap<u32, (u64, Vec<u32>)> = rows.iter().map(|(k, w, l)| (*k, (*w, l.to_vec()))).collect();
        move |k| rows.get(k).map(|(w, l)| Table { schedule: office(*w), companies: l.clone() })
    }

    fn plainly(k: u32, t: u128, read: &dyn Fn(&u32) -> Option<Table<u32>>, above: &[u32]) -> u128 {
        let table = read(&k).expect("read");
        let received = t + 300;
        let path: Vec<u32> = above.iter().copied().chain([k]).collect();
        let own = table.schedule.deadline(received, table.schedule.window());
        table.companies.iter().filter(|c| !path.contains(c)).map(|c| plainly(*c, received, read, &path)).chain([own]).max().unwrap_or(0) + 300
    }

    #[test]
    fn a_company_answers_when_the_slowest_table_above_it_has() {
        const FRIDAY_NOON: u64 = 1_798_171_200;
        let alone = graph(&[(1, 21_600, &[])]);
        let own = answered_by(&1, FRIDAY_NOON, &alone).expect("read");
        assert_eq!(own, office(21_600).deadline(u128::from(FRIDAY_NOON) + 300, 21_600) + 300);
        let over = graph(&[(1, 21_600, &[2]), (2, 21_600, &[])]);
        assert_eq!(answered_by(&1, FRIDAY_NOON, &over), Some(office(21_600).deadline(u128::from(FRIDAY_NOON) + 600, 21_600) + 600), "victim: a company whose own holder is a company that had no time to answer");
        assert_eq!(answered_by(&1, FRIDAY_NOON, &graph(&[(1, 21_600, &[2])])), None, "a table not read is not a table in time");
    }

    #[test]
    fn rings_and_shared_owners_are_walked_as_written_and_end() {
        let shapes: [&[(u32, u64, &[u32])]; 4] = [
            &[(1, 3_600, &[2, 3]), (2, 7_200, &[1, 3]), (3, 60, &[2])],
            &[(1, 60, &[2, 3]), (2, 60, &[4]), (3, 60, &[2, 4]), (4, 86_400, &[1])],
            &[(1, 60, &[1]), (2, 60, &[])],
            &[(1, 60, &[2, 3, 4]), (2, 60, &[3, 4]), (3, 60, &[4, 2]), (4, 60, &[5, 2]), (5, 9_000, &[3])],
        ];
        for rows in shapes {
            let read = graph(rows);
            for t in [0, 1_798_171_200, 1_798_300_000] {
                assert_eq!(answered_by(&1, t, &read), Some(plainly(1, t.into(), &read, &[])), "{rows:?}");
            }
        }
        let deep: Vec<(u32, u64, Vec<u32>)> = (0..40).map(|i| (i, 60, if i < 38 { vec![(i / 2 + 1) * 2, (i / 2 + 1) * 2 + 1] } else { vec![] })).collect();
        let rows: Vec<(u32, u64, &[u32])> = deep.iter().map(|(k, w, l)| (*k, *w, l.as_slice())).collect();
        assert!(answered_by(&0, 0, &graph(&rows)).is_some(), "victim: one whose page hangs on twenty layers of two owners each");
    }
}
