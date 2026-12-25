use chelek_charter::Schedule;

pub const HOUR: u128 = 3_600;
pub const APART: u128 = 6 * HOUR;
pub const MARGIN: u128 = HOUR;
pub const POSTING: u128 = 24 * HOUR;

pub fn paying_note(until: u128) -> u128 {
    until.saturating_sub(APART)
}

pub fn other_freeze(until: u128) -> u128 {
    until.saturating_sub(APART)
}

pub fn other_note(until: u128) -> u128 {
    until.saturating_sub(2 * APART)
}

pub fn sign_by(ends: impl IntoIterator<Item = u128>) -> Option<u128> {
    ends.into_iter().min().map(|t| t.saturating_sub(MARGIN))
}

pub fn time_to_freeze(now: u128, until: u128) -> bool {
    now < until.saturating_sub(APART + MARGIN)
}

pub fn time_to_post(until: u128, paying_expiry: u128, other_deadlines: &[u128]) -> bool {
    paying_expiry <= until.saturating_sub(APART) && other_deadlines.iter().all(|d| *d <= until.saturating_sub(2 * APART + MARGIN))
}

pub struct Table<'a> {
    pub schedule: &'a Schedule,
    pub paying: bool,
}

fn deadline(t: &Table<'_>, from: u128) -> u128 {
    t.schedule.deadline(from, t.schedule.window())
}

fn expiry(t: &Table<'_>, from: u128) -> u128 {
    t.schedule.deadline(deadline(t, from), t.schedule.window())
}

pub fn subscribe_through(from: u128, tables: &[Table<'_>]) -> Option<u128> {
    let from = from + POSTING;
    let passed = tables.iter().map(|t| expiry(t, from) + APART);
    let heard = tables.iter().filter(|t| !t.paying).map(|t| deadline(t, from) + 2 * APART + MARGIN);
    passed.chain(heard).max()
}

pub fn sell_through_as_company(first_expiry: u128, own_others: &[Table<'_>]) -> u128 {
    own_others.iter().map(|t| expiry(t, first_expiry + POSTING) + APART + MARGIN).max().unwrap_or(first_expiry + MARGIN + 1)
}
