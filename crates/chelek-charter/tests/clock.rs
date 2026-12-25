use chelek_charter::{Fault, Minutes, Schedule, Token};

const WEEK: usize = 10_080;
const INT_MAX: u64 = (1 << 53) - 1;

struct Dice(u64);

impl Dice {
    fn roll(&mut self) -> u64 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        self.0
    }
    fn below(&mut self, n: u64) -> u64 {
        self.roll() % n
    }
}

fn some_hours(d: &mut Dice) -> Minutes {
    match d.below(4) {
        0 => Minutes::of([d.below(10_080) as usize]),
        1 => {
            let dense = 1 + d.below(9);
            Minutes::of((0..WEEK).filter(|_| d.below(10) < dense).collect::<Vec<_>>())
        }
        2 => {
            let (from, len) = (d.below(10_080) as usize, 1 + d.below(4_000) as usize);
            Minutes::of(from..from + len)
        }
        _ => Minutes::of((0..7).flat_map(|day| (540..1_080).map(move |m| day * 1_440 + m))),
    }
}

fn watched(s: &Schedule, t: u128) -> bool {
    s.hours().has(((t / 60 + u128::from(s.offset()) + 4_320) % WEEK as u128) as usize)
}

fn counted(s: &Schedule, from: u128, to: u128) -> u128 {
    let mut n = 0;
    let mut t = from;
    while t < to {
        let end = (t / 60 * 60 + 60).min(to);
        if watched(s, t) {
            n += end - t;
        }
        t = end;
    }
    n
}

fn by_the_minute(s: &Schedule, t: u128, w: u64) -> u128 {
    let (mut t, mut left) = (t, u128::from(w));
    loop {
        let here = 60 - t % 60;
        if watched(s, t) {
            if left <= here {
                return t + left;
            }
            left -= here;
        }
        t += here;
    }
}

fn office(window: u64) -> Schedule {
    Schedule::over(window, 480, &Minutes::of((0..5).flat_map(|d| (540..1_080).map(move |m| d * 1_440 + m)))).expect("a schedule")
}

#[test]
fn a_clock_counted_a_minute_at_a_time_gives_every_same_second() {
    let mut d = Dice(0x9e37_79b9_7f4a_7c15);
    for _ in 0..400 {
        let hours = some_hours(&mut d);
        let s = Schedule::over(1 + d.below(5_000), d.below(10_080), &hours).expect("a schedule");
        let week = hours.count() as u64 * 60;
        let t = u128::from(d.below(2_000_000_000));
        let w = 1 + d.below(30_000.min(3 * week));
        let end = s.deadline(t, w);
        assert_eq!(end, by_the_minute(&s, t, w), "{s:?} {t} {w}");
        assert_eq!(s.attention(t, end), u128::from(w));
        let other = end + u128::from(d.below(900_000));
        assert_eq!(s.attention(t, other), counted(&s, t, other), "{s:?} {t} {other}");
        assert_eq!(s.is_watched(t), watched(&s, t));
        let open = s.next_open(t);
        assert!(open >= t && watched(&s, open) && counted(&s, t, open) == 0, "victim: a holder told a table opens at an hour it does not: {s:?} {t}");
    }
}

#[test]
fn the_longest_span_is_the_worst_of_every_minute_a_proposal_could_be_posted_in() {
    let mut d = Dice(77);
    for _ in 0..12 {
        let hours = some_hours(&mut d);
        let s = Schedule::over(60, d.below(10_080), &hours).expect("a schedule");
        for w in [1, 59, 60, 61, 1 + d.below(200_000), hours.count() as u64 * 60, hours.count() as u64 * 60 + 1] {
            let worst = (0..WEEK as u128).map(|m| s.deadline(604_800 + m * 60, w) - (604_800 + m * 60)).max();
            assert_eq!(Some(s.bound(w)), worst, "victim: a company whose venue's window is shorter than its own slowest vote: {s:?} {w}");
        }
    }
    let always = Schedule::over(60, 0, &Minutes::of(0..WEEK)).expect("a schedule");
    assert_eq!((always.bound(10_800), always.bound(INT_MAX)), (10_800, INT_MAX.into()));
}

#[test]
fn the_latest_second_to_post_is_the_last_that_still_leaves_time() {
    let s = office(10_800);
    for (by, latest) in [(1_798_192_800, 1_798_170_900), (1_798_423_200, 1_798_174_500)] {
        assert_eq!(s.latest(21_600, by), Some(latest), "victim: one who is told a proposal may still wait and whose vote then ends too late");
    }
    let mut d = Dice(1_234_567);
    let mut none = 0;
    for _ in 0..600 {
        let hours = some_hours(&mut d);
        let s = Schedule::over(1, d.below(10_080), &hours).expect("a schedule");
        let w = 1 + d.below(5 * hours.count() as u64 * 60);
        let by = u128::from(d.below(6_000_000));
        match s.latest(w, by) {
            Some(t) => {
                assert!(s.deadline(t, w) + 300 <= by && s.deadline(t + 1, w) + 300 > by, "{s:?} {w} {by} {t}");
                assert!(!s.too_late(t, w, by) && s.too_late(t + 1, w, by));
            }
            None => {
                none += 1;
                assert!(s.deadline(0, w) + 300 > by, "{s:?} {w} {by}");
            }
        }
    }
    assert!(none > 20, "a moment that does not exist is asked for too");
}

#[test]
fn no_moment_at_all_is_an_answer_and_never_a_crash() {
    let one = Schedule::over(1, 0, &Minutes::of([0])).expect("a schedule");
    for (w, by) in [(1, 0), (1, 299), (1, 300), (60, 345_659 + 300), (INT_MAX, 1 << 40), (u64::MAX, u128::from(u64::MAX)), (1, 345_600 + 300)] {
        assert_eq!(one.latest(w, by), None, "victim: one whose page closes on a term already past: {w} {by}");
    }
    assert_eq!(one.latest(1, 345_601 + 300), Some(345_600), "the first watched second there is");
    assert_eq!(one.latest(60, 345_660 + 300), Some(345_600));
}

#[test]
fn the_farthest_seconds_a_charter_can_name_are_counted_whole() {
    let widest = (0..WEEK).map(|m| Schedule::over(INT_MAX, 0, &Minutes::of([m])).expect("a schedule"));
    let (mut deadline, mut expiry) = (0, 0);
    for s in widest {
        let w = s.walk(INT_MAX, None).expect("its own window");
        deadline = deadline.max(w.deadline);
        expiry = expiry.max(w.expiry);
        assert_eq!(s.bound(INT_MAX), 90_792_568_487_789_481_571);
    }
    assert_eq!((deadline, expiry), (90_801_575_687_044_222_562, 181_594_144_174_833_704_102), "victim: one whose window past 2^64 seconds wraps into the past");
    let s = Schedule::over(1, 0, &Minutes::of([0])).expect("a schedule");
    assert!(s.deadline(u128::MAX, u64::MAX) == u128::MAX && s.next_open(u128::MAX) >= u128::MAX - 1);
}

#[test]
fn a_window_shorter_than_the_tables_is_refused_and_an_equal_one_is_not() {
    let s = office(10_800);
    let short: Fault = Token::WalkWindow.into();
    assert_eq!((s.walk(0, Some(10_799)), s.walk(0, Some(0))), (Err(short), Err(short)));
    assert_eq!(s.walk(32_112_000, Some(10_800)), s.walk(32_112_000, None));
}

#[test]
fn a_schedule_from_anywhere_passes_the_one_predicate() {
    let word = |bit: Option<usize>| -> [u8; 32] {
        let mut w = [0u8; 32];
        if let Some(b) = bit {
            w[31 - b / 8] = 1 << (b % 8);
        }
        w
    };
    let table = |last: Option<usize>, first: Option<usize>, words: usize| -> Vec<[u8; 32]> { (0..words).map(|i| if i == 39 { word(last) } else if i == 0 { word(first) } else { word(None) }).collect() };
    let open = table(None, Some(0), 40);
    let own: fn(Token) -> Result<(), Fault> = |t| Err(t.into());
    let ask = |w: u64, o: u64, m: &[[u8; 32]]| Schedule::of(w, o, m).map(|_| ());
    for (said, want) in [
        (ask(0, 0, &open), own(Token::Window)),
        (ask(1, 0, &open), Ok(())),
        (ask(INT_MAX, 0, &open), Ok(())),
        (ask(INT_MAX + 1, 0, &open), own(Token::Window)),
        (ask(u64::MAX, 0, &open), own(Token::Window)),
        (ask(1, 10_079, &open), Ok(())),
        (ask(1, 10_080, &open), own(Token::Offset)),
        (ask(0, 10_080, &open), own(Token::Window)),
        (ask(1, 0, &table(None, Some(0), 39)), own(Token::Mask)),
        (ask(1, 0, &table(None, Some(0), 41)), own(Token::Mask)),
        (ask(1, 0, &[]), own(Token::Mask)),
        (ask(1, 0, &table(Some(95), None, 40)), Ok(())),
        (ask(1, 0, &table(Some(96), Some(0), 40)), own(Token::MaskTail)),
        (ask(1, 0, &table(Some(127), Some(0), 40)), own(Token::MaskTail)),
        (ask(1, 0, &table(Some(128), Some(0), 40)), own(Token::MaskTail)),
        (ask(1, 0, &table(Some(255), None, 40)), own(Token::MaskTail)),
        (ask(1, 0, &table(None, None, 40)), own(Token::MaskEmpty)),
    ] {
        assert_eq!(said, want, "victim: a company that votes in hours nobody can ever keep, its proposal dying on the chain");
    }
    let last = Schedule::of(1, 0, &table(Some(95), None, 40)).expect("a schedule");
    assert_eq!(last.hours().iter().collect::<Vec<_>>(), [10_079]);
    assert_eq!(last.words().to_vec(), table(Some(95), None, 40), "written back as it was read");
}

#[test]
fn hours_moved_with_their_zone_are_the_same_hours() {
    let here = office(10_800);
    let mut d = Dice(5);
    for _ in 0..50 {
        let shift = d.below(10_080);
        let moved = Schedule::over(10_800, (480 + shift) % 10_080, &Minutes::of(here.hours().iter().map(|m| m + shift as usize))).expect("a schedule");
        assert!(here.same_as(&moved), "victim: holders shown a change of hours that changes nothing: {shift}");
        for t in [0, 32_112_000, 1_798_171_200] {
            assert_eq!(here.is_watched(t), moved.is_watched(t));
        }
        assert!(!here.same_as(&Schedule::over(10_801, moved.offset(), moved.hours()).expect("a schedule")), "another window is another schedule");
        if shift > 0 {
            assert!(!here.same_as(&Schedule::over(10_800, 480, moved.hours()).expect("a schedule")));
        }
    }
    let longer = Schedule::over(10_800, 480, &Minutes::of(here.hours().iter().chain([1_080]))).expect("a schedule");
    assert_eq!(longer.utc_hours().without(&here.utc_hours()).iter().collect::<Vec<_>>(), [600], "what the change adds, by the world's clock");
    assert_eq!(here.utc_hours().without(&longer.utc_hours()).count(), 0);
}

#[test]
fn the_hours_suggested_are_the_fewest_whole_ones_that_reach() {
    let s = office(10_800);
    let mut d = Dice(99);
    for _ in 0..200 {
        let now = u128::from(1_798_000_000 + d.below(600_000));
        let by = now + u128::from(d.below(900_000));
        let h = s.hours_needed(now, by).expect("a window");
        assert!(s.deadline(now, h * 3_600) >= by && h * 3_600 >= s.window(), "victim: a company that has no time to answer in the hours it was offered");
        assert!(h == 3 || s.deadline(now, (h - 1) * 3_600) < by, "{now} {by} {h}");
    }
}
