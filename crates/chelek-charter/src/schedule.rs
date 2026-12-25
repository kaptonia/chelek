use chelek::json::MAX_INT;
use chelek_literals::constants::LEAD_SECS;

use crate::token::{Fault, Token};

pub const WEEK: usize = 10_080;
pub const WORDS: usize = 40;
pub const OFFSET_MAX: u64 = 10_079;

const LIMB: usize = 64;
const LIMBS: usize = WEEK.div_ceil(LIMB);
const WEEK_SECS: u128 = WEEK as u128 * 60;
const FIRST_MONDAY: u128 = 4_320;

#[derive(Clone, PartialEq, Eq)]
pub struct Minutes([u64; LIMBS]);

impl std::fmt::Debug for Minutes {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{} minutes of a week", self.count())
    }
}

impl Minutes {
    pub const NONE: Minutes = Minutes([0; LIMBS]);

    pub fn of(minutes: impl IntoIterator<Item = usize>) -> Minutes {
        let mut out = Minutes::NONE;
        for m in minutes {
            let m = m % WEEK;
            out.0[m / LIMB] |= 1 << (m % LIMB);
        }
        out
    }

    pub fn has(&self, minute: usize) -> bool {
        self.0[minute % WEEK / LIMB] >> (minute % WEEK % LIMB) & 1 == 1
    }

    pub fn count(&self) -> usize {
        self.0.iter().map(|l| l.count_ones() as usize).sum()
    }

    pub fn iter(&self) -> impl Iterator<Item = usize> + '_ {
        (0..WEEK).filter(|m| self.has(*m))
    }

    pub fn without(&self, other: &Minutes) -> Minutes {
        let mut out = self.clone();
        for (a, b) in out.0.iter_mut().zip(other.0) {
            *a &= !b;
        }
        out
    }

    fn ahead(&self, minute: usize) -> (usize, u32) {
        let bit = minute % LIMB;
        let len = (LIMB - bit).min(WEEK - minute);
        (len, (self.0[minute / LIMB] >> bit).count_ones())
    }

    fn behind(&self, minute: usize) -> (usize, u32) {
        let bit = minute % LIMB;
        (bit + 1, (self.0[minute / LIMB] << (LIMB - 1 - bit)).count_ones())
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Walk {
    pub deadline: u128,
    pub expiry: u128,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Schedule {
    window: u64,
    offset: u64,
    watched: Minutes,
}

pub fn window_of(n: u64) -> Result<u64, Fault> {
    if (1..=MAX_INT).contains(&n) { Ok(n) } else { Err(Token::Window.into()) }
}

pub fn offset_of(n: u64) -> Result<u64, Fault> {
    if n <= OFFSET_MAX { Ok(n) } else { Err(Token::Offset.into()) }
}

impl Schedule {
    pub fn of(window: u64, offset: u64, mask: &[[u8; 32]]) -> Result<Schedule, Fault> {
        let (window, offset) = (window_of(window)?, offset_of(offset)?);
        if mask.len() != WORDS {
            return Err(Token::Mask.into());
        }
        let limb = |word: usize, part: usize| -> u64 {
            let at = 32 - LIMB / 8 * (part + 1);
            mask[word][at..at + LIMB / 8].iter().fold(0, |n, b| n << 8 | u64::from(*b))
        };
        let parts = 256 / LIMB;
        let tail = (0..parts).any(|p| {
            let from = 256 * (WORDS - 1) + LIMB * p;
            match WEEK.saturating_sub(from) {
                0 => limb(WORDS - 1, p) != 0,
                left if left < LIMB => limb(WORDS - 1, p) >> left != 0,
                _ => false,
            }
        });
        if tail {
            return Err(Token::MaskTail.into());
        }
        let mut watched = Minutes::NONE;
        for (i, l) in watched.0.iter_mut().enumerate() {
            *l = limb(i / parts, i % parts);
        }
        if watched.count() == 0 {
            return Err(Token::MaskEmpty.into());
        }
        Ok(Schedule { window, offset, watched })
    }

    pub fn over(window: u64, offset: u64, watched: &Minutes) -> Result<Schedule, Fault> {
        Schedule::of(window, offset, &words_of(watched))
    }

    pub fn window(&self) -> u64 {
        self.window
    }

    pub fn offset(&self) -> u64 {
        self.offset
    }

    pub fn hours(&self) -> &Minutes {
        &self.watched
    }

    pub fn words(&self) -> [[u8; 32]; WORDS] {
        words_of(&self.watched)
    }

    pub fn minute(&self, t: u128) -> usize {
        ((t / 60 + u128::from(self.offset) + FIRST_MONDAY) % WEEK as u128) as usize
    }

    pub fn is_watched(&self, t: u128) -> bool {
        self.watched.has(self.minute(t))
    }

    fn a_week(&self) -> u128 {
        self.watched.count() as u128 * 60
    }

    pub fn deadline(&self, t: u128, w: u64) -> u128 {
        let (mut t, mut left) = (t, u128::from(w));
        if left == 0 {
            return t;
        }
        if self.is_watched(t) {
            let here = 60 - t % 60;
            if left <= here {
                return t.saturating_add(left);
            }
            left -= here;
        }
        t = (t / 60 + 1).saturating_mul(60);
        let weeks = (left - 1) / self.a_week();
        t = t.saturating_add(weeks * WEEK_SECS);
        left -= weeks * self.a_week();
        let mut m = self.minute(t);
        loop {
            let (len, on) = self.watched.ahead(m);
            let secs = u128::from(on) * 60;
            if left > secs {
                left -= secs;
                t = t.saturating_add(len as u128 * 60);
                m = (m + len) % WEEK;
                continue;
            }
            for i in m..m + len {
                if self.watched.has(i) {
                    if left <= 60 {
                        return t.saturating_add(left);
                    }
                    left -= 60;
                }
                t = t.saturating_add(60);
            }
        }
    }

    pub fn walk(&self, t: u64, w: Option<u64>) -> Result<Walk, Fault> {
        let w = w.unwrap_or(self.window);
        if w < self.window {
            return Err(Token::WalkWindow.into());
        }
        let deadline = self.deadline(t.into(), w);
        Ok(Walk { deadline, expiry: self.deadline(deadline, w) })
    }

    pub fn bound(&self, w: u64) -> u128 {
        let on: Vec<usize> = self.watched.iter().collect();
        let n = on.len();
        if n == WEEK || w == 0 {
            return w.into();
        }
        let past = usize::try_from((w - 1) / 60 % n as u64).unwrap_or(0);
        let weeks = (w - 1) / 60 / n as u64;
        let rest = u128::from((w - 1) % 60 + 1);
        let place = |i: usize| on[i % n] + WEEK * (i / n);
        let widest = (0..n).map(|j| place(j + 1 + past) - on[j] - 1).max().unwrap_or(0);
        widest as u128 * 60 + u128::from(weeks) * WEEK_SECS + rest
    }

    pub fn next_open(&self, t: u128) -> u128 {
        self.deadline(t, 1) - 1
    }

    pub fn attention(&self, from: u128, to: u128) -> u128 {
        if to <= from {
            return 0;
        }
        let before = |t: u128| -> u128 {
            let m = self.minute(t);
            let started: u128 = self.watched.0[..m / LIMB].iter().map(|l| u128::from(l.count_ones())).sum::<u128>() + u128::from((self.watched.0[m / LIMB] & ((1u64 << (m % LIMB)) - 1)).count_ones());
            started * 60 + if self.is_watched(t) { t % 60 } else { 0 }
        };
        let week = |t: u128| (t / 60 + u128::from(self.offset) + FIRST_MONDAY) / WEEK as u128;
        (week(to) - week(from)) * self.a_week() + before(to) - before(from)
    }

    pub fn latest(&self, w: u64, by: u128) -> Option<u128> {
        let end = by.checked_sub(LEAD_SECS.into())?;
        let (mut t, mut left) = (end, u128::from(w));
        if left == 0 {
            return Some(t);
        }
        let here = t % 60;
        if here > 0 && self.is_watched(t) {
            if left <= here {
                return Some(t - left);
            }
            left -= here;
        }
        t -= here;
        let weeks = (left - 1) / self.a_week();
        t = t.checked_sub(weeks.checked_mul(WEEK_SECS)?)?;
        left -= weeks * self.a_week();
        while t > 0 {
            let m = self.minute(t - 1);
            let (len, on) = self.watched.behind(m);
            let secs = u128::from(on) * 60;
            let len_secs = len as u128 * 60;
            if left > secs && len_secs <= t {
                left -= secs;
                t -= len_secs;
                continue;
            }
            if self.watched.has(m) {
                if left <= 60 {
                    return Some(t - left);
                }
                left -= 60;
            }
            t -= 60;
        }
        None
    }

    pub fn too_late(&self, now: u128, w: u64, by: u128) -> bool {
        self.deadline(now, w).saturating_add(LEAD_SECS.into()) > by
    }

    pub fn utc_hours(&self) -> Minutes {
        let back = self.offset as usize;
        Minutes::of(self.watched.iter().map(|m| m + WEEK - back))
    }

    pub fn same_as(&self, other: &Schedule) -> bool {
        self.window == other.window && self.utc_hours() == other.utc_hours()
    }

    pub fn hours_needed(&self, now: u128, answered: u128) -> Option<u64> {
        let counted = self.attention(now, answered);
        let w = u64::try_from(counted).ok()?;
        let w = if self.deadline(now, w) < answered { w.checked_add(1)? } else { w };
        let hours = w.max(self.window).div_ceil(3_600);
        hours.checked_mul(3_600).filter(|s| *s <= MAX_INT).map(|_| hours)
    }
}

fn words_of(minutes: &Minutes) -> [[u8; 32]; WORDS] {
    let mut out = [[0u8; 32]; WORDS];
    for (i, l) in minutes.0.iter().enumerate() {
        let (word, part) = (i * LIMB / 256, i % (256 / LIMB));
        let at = 32 - LIMB / 8 * (part + 1);
        out[word][at..at + LIMB / 8].copy_from_slice(&l.to_be_bytes());
    }
    out
}
