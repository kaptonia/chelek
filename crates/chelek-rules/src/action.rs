use chelek_literals::u256::U256;
use chelek_proposal::Propose;

use crate::note::Note;
use crate::read::At;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Action {
    Own(OwnAct),
    Wallet(WalletAct),
    Copies(CopiesAct),
    Succession(SuccessionAct),
    Note(Note),
    Upper { company: At, act: UpperAct },
    UpperSweep { company: At, token: At },
    UpperBook { company: At, act: BookAct },
    Token { token: At, act: TokenAct },
    Deploy { salt: [u8; 32], initcode: Vec<u8> },
    Venue { tag: &'static str, contract: At, entry: [u8; 4] },
    Unrecognised,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum OwnAct {
    SetSchedule { window: U256, offset: U256, mask: Box<[[u8; 32]; 40]> },
    SetSuccessor { to: At },
    Appoint { who: At, tags: Vec<String> },
    SetRetention(Keep),
    Locked(Box<UpperAct>),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Keep {
    token: At,
    bps: u16,
    cap: U256,
    period: u32,
}

pub const WHOLE_BPS: u16 = 10_000;

impl Keep {
    pub fn of(token: At, bps: u16, cap: U256, period: u32) -> Option<Keep> {
        (bps <= WHOLE_BPS && (cap.is_zero() || period != 0)).then_some(Keep { token, bps, cap, period })
    }

    pub fn token(&self) -> At {
        self.token
    }

    pub fn bps(&self) -> u16 {
        self.bps
    }

    pub fn cap(&self) -> U256 {
        self.cap
    }

    pub fn period(&self) -> u32 {
        self.period
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum WalletAct {
    Pay { token: At, to: At, amount: U256 },
    Allow { token: At, spender: At, amount: U256 },
    Fund { company: At },
    Sweep { token: At },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CopiesAct {
    Record { chain: U256, copy: At },
    Strike { chain: U256 },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SuccessionAct {
    Declare { to: At },
    Accede { from: At },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum UpperAct {
    Affirm { id: U256 },
    TransferSeats { to: At, seats: U256 },
    ApproveSeats { operator: At, seats: U256 },
    BindWallet { funding: At, payout: At },
    TransferSeatsFrom { from: At, to: At, seats: U256 },
    Propose(Box<Propose>),
    Object { id: U256 },
    ObjectUpstream { upper: At, id: U256, path: Vec<At> },
    ConsentIssue { id: U256 },
    Dismiss { manager: At },
    Execute { id: U256 },
    Finalize { id: U256 },
    Book { token: At },
    Withdraw { token: At },
    WithdrawFor { holder: At, token: At },
    WithdrawUpTo { holder: At, token: At, checkpoints: U256 },
    Rescue { token: At },
    AcceptFunding { holder: At },
    HoldSeats { from: At, seats: U256 },
    ReleaseSeats { from: At, to: At, seats: U256 },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum BookAct {
    Bid { subscribes: bool, token: At, price: U256, seats: U256, payer: At, until: U256, terms: Terms },
    Sell { token: At, seats: U256, at_least: U256, buyers: Vec<At>, bids: Vec<U256>, to: At },
    SellAcross { bid: U256, seats: U256, to: At, until: U256 },
    Freeze { deal: [u8; 32], to: At, seats: U256, signers: Vec<At>, until: U256 },
    Release { freeze: U256, sigs: Vec<Vec<u8>> },
    Thaw { freeze: U256 },
    Collect { lock: U256, sigs: Vec<Vec<u8>> },
    Unlock { lock: U256 },
    Withdraw { bid: U256 },
    Mint { proposal: U256, sigs: Vec<Vec<u8>> },
    Open,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Terms {
    Posted(U256),
    Signers(Vec<At>),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TokenAct {
    Transfer { to: At, amount: U256 },
    Approve { spender: At, amount: U256 },
}

macro_rules! kinds {
    ($($member:ident $key:literal),+ $(,)?) => {
        #[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
        pub enum Kind {
            $($member),+
        }

        impl Kind {
            pub const ALL: [Kind; 27] = [$(Kind::$member),+];

            pub const fn key(self) -> &'static str {
                match self {
                    $(Kind::$member => $key),+
                }
            }
        }
    };
}

kinds! {
    Pay "pay",
    Contribution "contrib",
    Retention "retention",
    Department "dept",
    Appoint "appoint",
    Issue "issue",
    Schedule "schedule",
    Call "call",
    BuyUpper "bidUp",
    SellUpper "sellUp",
    SendUpper "sendUp",
    BindUpper "bindUp",
    AllowUpper "allowUp",
    AffirmUpper "affirmUp",
    PostUpper "postUp",
    DismissUpper "dismissUp",
    SweepUpper "sweepUp",
    DropChain "dropChain",
    Mint "mint",
    HoldUpper "holdUp",
    PayUpper "payUp",
    GatherUpper "gatherUp",
    Venue "venue",
    AddChain "addChain",
    Upgrade "upgrade",
    Takeover "takeover",
    Successor "successor",
}
