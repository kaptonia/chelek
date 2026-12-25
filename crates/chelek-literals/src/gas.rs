#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Coin {
    Plain,
    Proxied,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Hours {
    OneMinute,
    Office,
    AllWeek,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Act {
    Found(Hours),
    PostSpend,
    PostIssue,
    PostPricedIssue,
    ExecuteSpend(Coin),
    ExecuteFunding(Coin),
    ExecuteIssue,
    ExecutePricedIssue(Coin),
    Finalize,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Curve {
    pub fixed: u64,
    pub each: u64,
    pub square: u64,
}

impl Curve {
    pub fn at(&self, n: u64) -> u64 {
        self.fixed.saturating_add(self.each.saturating_mul(n)).saturating_add(self.square.saturating_mul(n).saturating_mul(n))
    }
}

const fn line(fixed: u64, each: u64) -> Curve {
    Curve { fixed, each, square: 0 }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Form {
    pub spend: Curve,
    pub funding: Curve,
    pub priced_issue: Curve,
}

const PLAIN: Form = Form { spend: line(98_890, 50_873), funding: line(120_067, 30_422), priced_issue: line(173_089, 139_451) };
const PROXIED: Form = Form { spend: line(107_447, 53_066), funding: line(128_600, 32_509), priced_issue: line(181_617, 141_541) };

impl Coin {
    pub const ALL: [Coin; 2] = [Coin::Plain, Coin::Proxied];

    pub const fn form(self) -> Form {
        match self {
            Coin::Plain => PLAIN,
            Coin::Proxied => PROXIED,
        }
    }
}

pub const fn curve(act: Act) -> Curve {
    let (fixed, each, square) = match act {
        Act::Found(Hours::OneMinute) => (641_135, 117_265, 166),
        Act::Found(Hours::Office) => (912_058, 117_188, 167),
        Act::Found(Hours::AllWeek) => (1_458_061, 117_073, 168),
        Act::PostSpend => (434_468, 143_769, 7),
        Act::PostIssue => (456_046, 72_353, 210),
        Act::PostPricedIssue => (455_944, 92_630, 210),
        Act::ExecuteSpend(coin) => return coin.form().spend,
        Act::ExecuteFunding(coin) => return coin.form().funding,
        Act::ExecuteIssue => (118_968, 127_664, 0),
        Act::ExecutePricedIssue(coin) => return coin.form().priced_issue,
        Act::Finalize => (93_845, 4_772, 0),
    };
    Curve { fixed, each, square }
}

pub fn estimate(act: Act, n: u64) -> u64 {
    curve(act).at(n)
}

const PEOPLE_MAX: u64 = 1 << 16;

pub fn most(act: Act, cap: u64) -> u64 {
    let (mut fits, mut over) = (0, PEOPLE_MAX);
    while over - fits > 1 {
        let n = fits + (over - fits) / 2;
        if estimate(act, n) <= cap { fits = n } else { over = n }
    }
    fits
}

pub fn founders(cap: u64) -> u64 {
    [Hours::OneMinute, Hours::Office, Hours::AllWeek].into_iter().map(|h| most(Act::Found(h), cap)).min().unwrap_or(0)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Receipt {
    ReleasePaying,
    Release,
    MintPaying,
    Mint,
    Collect,
}

pub fn receipt(entry: Receipt, signers: u64) -> u64 {
    let (first, more) = match entry {
        Receipt::ReleasePaying => (354_175, 7_567),
        Receipt::Release => (309_367, 7_573),
        Receipt::MintPaying => (398_525, 13_976),
        Receipt::Mint => (335_153, 7_912),
        Receipt::Collect => (156_398, 7_561),
    };
    first + more * signers.saturating_sub(1)
}

pub const BOOKING_FIRST: u64 = 170_129;
pub const BOOKING_LATER: u64 = 137_920;
pub const BOOKING_CAPPED: u64 = 230_817;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum View {
    Small,
    Schedule,
    Attributed,
    Holders,
    Proposal,
    Calls,
    Issue,
    Affirmers,
    Bid,
    Lock,
    Freeze,
}

pub const VIEW_BASE: u64 = 20_000;

pub const fn view_curve(v: View) -> Curve {
    match v {
        View::Small => line(16_000, 0),
        View::Schedule => line(100_555, 0),
        View::Attributed => line(23_775, 0),
        View::Holders => line(7_100, 2_312),
        View::Proposal => line(26_200, 4_698),
        View::Calls => line(8_500, 17_000),
        View::Issue => line(10_200, 8_957),
        View::Affirmers => line(4_000, 2_340),
        View::Bid => line(20_000, 0),
        View::Lock => line(27_000, 2_300),
        View::Freeze => line(17_000, 2_300),
    }
}

pub fn view(v: View, n: u64) -> u64 {
    let c = view_curve(v);
    2 * (c.fixed + c.each * n)
}

pub fn limit(estimated: u64, cap: u64) -> Option<u64> {
    (estimated <= cap).then(|| estimated.saturating_mul(3).div_ceil(2).min(cap))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::constants::TX_GAS_CAP;

    #[test]
    fn the_crowd_each_page_names_follows_from_the_line_of_its_coin_and_the_chain_s_limit() {
        assert_eq!(founders(TX_GAS_CAP), 112, "victim: founders told their company fits and whose founding no chain takes");
        let of = |f: fn(Coin) -> Act| Coin::ALL.map(|c| most(f(c), TX_GAS_CAP));
        assert_eq!((of(Act::ExecuteFunding), of(Act::ExecutePricedIssue), most(Act::ExecuteIssue, TX_GAS_CAP)), ([547, 512], [119, 117], 130));
        assert_eq!(most(Act::ExecuteFunding(Coin::Proxied), TX_GAS_CAP / 2), 254, "a chain that takes less has its own crowd");
        assert_eq!((most(Act::ExecuteIssue, 0), most(Act::ExecuteIssue, 200_000)), (0, 0));
    }

    #[test]
    fn a_limit_is_half_as_much_again_up_to_the_cap_and_none_past_it() {
        assert_eq!(limit(100_001, TX_GAS_CAP), Some(150_002));
        assert_eq!(limit(12_000_000, TX_GAS_CAP), Some(TX_GAS_CAP), "victim: one whose large transaction is refused for a limit past the cap");
        assert_eq!((limit(TX_GAS_CAP, TX_GAS_CAP), limit(TX_GAS_CAP + 1, TX_GAS_CAP)), (Some(TX_GAS_CAP), None));
        assert_eq!(limit(9_000_000, 10_000_000), Some(10_000_000), "a chain that takes less has its own number");
    }

    #[test]
    fn each_view_is_weighed_at_twice_what_was_measured_of_it() {
        for (v, n, measured) in [(View::Holders, 10, 50_119), (View::Holders, 550, 1_297_806), (View::Proposal, 1, 50_853), (View::Proposal, 200, 985_755), (View::Affirmers, 200, 491_365), (View::Calls, 1, 45_217), (View::Issue, 1, 39_073), (View::Issue, 110, 1_015_431), (View::Attributed, 0, 43_775), (View::Schedule, 0, 120_555), (View::Small, 0, 35_692)] {
            let least = measured - VIEW_BASE;
            assert!((least..least + least / 20 + 1_000).contains(&(view(v, n) / 2)), "{v:?} of {n}: {} for {least}", view(v, n) / 2);
        }
    }

    #[test]
    fn the_receipt_table_grows_by_each_signer_after_the_first() {
        assert_eq!((receipt(Receipt::ReleasePaying, 1), receipt(Receipt::ReleasePaying, 8)), (354_175, 407_144));
        assert_eq!((receipt(Receipt::Collect, 1), receipt(Receipt::MintPaying, 3)), (156_398, 426_477));
    }
}
