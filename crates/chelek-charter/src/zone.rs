use crate::schedule::WEEK;

const EASTMOST: i64 = 840;
const WESTMOST: i64 = 720;
const DAY: i64 = 1_440;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Clock {
    pub minutes_east: i64,
    pub hours_moved_back: usize,
}

pub fn offset_of(minutes_east: i64) -> u64 {
    minutes_east.rem_euclid(WEEK as i64).unsigned_abs()
}

pub fn clock_of(offset: u64) -> Clock {
    let offset = (offset % WEEK as u64) as i64;
    let west = offset - WEEK as i64;
    let minutes_east = if offset <= EASTMOST {
        offset
    } else if west >= -WESTMOST {
        west
    } else {
        let o = offset % DAY;
        if o > EASTMOST { o - DAY } else { o }
    };
    Clock { minutes_east, hours_moved_back: ((offset - minutes_east) % WEEK as i64).unsigned_abs() as usize }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_zone_is_written_modulo_the_week_and_read_back() {
        for (east, offset) in [(480, 480), (-300, 9_780), (0, 0), (840, 840), (-720, 9_360), (330, 330), (-570, 9_510)] {
            assert_eq!(offset_of(east), offset);
            assert_eq!(clock_of(offset), Clock { minutes_east: east, hours_moved_back: 0 }, "{offset}");
        }
    }

    #[test]
    fn an_offset_that_is_no_zone_is_shown_in_one_with_the_table_moved() {
        assert_eq!(clock_of(841), Clock { minutes_east: -599, hours_moved_back: 1_440 });
        assert_eq!(clock_of(1_440), Clock { minutes_east: 0, hours_moved_back: 1_440 });
        assert_eq!(clock_of(2_280), Clock { minutes_east: 840, hours_moved_back: 1_440 });
        assert_eq!(clock_of(9_359), Clock { minutes_east: 719, hours_moved_back: 8_640 });
        for offset in 0..WEEK as u64 {
            let c = clock_of(offset);
            assert!((-DAY..=EASTMOST).contains(&c.minutes_east), "{offset}");
            assert_eq!((c.minutes_east + c.hours_moved_back as i64).rem_euclid(WEEK as i64), offset as i64, "victim: a holder shown hours his company does not keep");
        }
    }
}
