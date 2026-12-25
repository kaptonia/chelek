use chelek_literals::u256::U256;

use crate::read::At;
use crate::refusal::Refusal;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Void {
    Closed,
    SeatsChanged,
    PayerMoved,
    Payers,
    OwnContract,
    SeatsOver,
    Dismissed,
    Reappointed,
    Slot,
    Late,
    Note,
    Eth,
}

impl Void {
    pub const ALL: [Void; 12] = [
        Void::Closed,
        Void::SeatsChanged,
        Void::PayerMoved,
        Void::Payers,
        Void::OwnContract,
        Void::SeatsOver,
        Void::Dismissed,
        Void::Reappointed,
        Void::Slot,
        Void::Late,
        Void::Note,
        Void::Eth,
    ];

    pub const fn word(self) -> &'static str {
        match self {
            Void::Closed => "closed",
            Void::SeatsChanged => "seats",
            Void::PayerMoved => "payer",
            Void::Payers => "payers",
            Void::OwnContract => "own",
            Void::SeatsOver => "cap",
            Void::Dismissed => "mgr",
            Void::Reappointed => "remgr",
            Void::Slot => "slot",
            Void::Late => "late",
            Void::Note => "note",
            Void::Eth => "eth",
        }
    }

    pub const fn contract_says(self) -> &'static [&'static str] {
        match self {
            Void::Closed => &["Closed"],
            Void::SeatsChanged => &["SeatsChanged"],
            Void::PayerMoved => &["NotCurrent", "NotPayer"],
            Void::Payers => &["NotPayer"],
            Void::OwnContract => &["BadIssue"],
            Void::SeatsOver => &["BadSeats"],
            Void::Dismissed | Void::Reappointed => &["ManagerGone"],
            Void::Slot => &["BadNote"],
            Void::Late => &["TooLate", "NotLive"],
            Void::Note => &["BadNote", "BadReceipt"],
            Void::Eth => &["CallFailed"],
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Lack {
    Unbound,
    Unaccepted,
    Balance,
    Allowance,
    Consent,
}

impl Lack {
    pub const fn word(self) -> &'static str {
        match self {
            Lack::Unbound => "unbound",
            Lack::Unaccepted => "unaccepted",
            Lack::Balance => "balance",
            Lack::Allowance => "allowance",
            Lack::Consent => "consent",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Stuck {
    Recipient,
    WalletEmpty,
    WalletHolding,
    Ledger,
    Book,
    Token,
    Funder(At),
    Payer(At),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Shut {
    Adding,
    RecordsRemain,
    Upgrading,
    Closed,
    CopiesApart,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Blocked {
    Held { id: u64, until: u128 },
    Unfunded(Vec<(At, Lack)>),
    WalletShort { token: At, by: U256 },
    Frozen(Stuck),
    PayerShort,
    RollsDiffer,
    TwinVeto,
    TwinShort,
    TwinOver,
    ContractIdle,
    PeriodBefore,
    PeriodAhead,
    AmountChanged,
    OrderMoved,
    ContractMoved,
    CompanyShort { token: At },
    TradesOpen,
    CopiesApart,
    NotAlone,
    SignersDiffer,
    Shut(Shut),
    AlreadyFrozen,
    AlreadyIssued,
    OtherChainRefused,
    BidGone,
    TermOver,
    SeatsShort { free: U256 },
    Unbound(At),
    UpperOver,
    SeatsMoved,
    Refused(Refusal),
}

impl Blocked {
    pub const fn word(&self) -> &'static str {
        match self {
            Blocked::Held { .. } => "held",
            Blocked::Unfunded(_) => "funds",
            Blocked::WalletShort { .. } => "short",
            Blocked::Frozen(_) => "frozen",
            Blocked::PayerShort => "payer",
            Blocked::RollsDiffer | Blocked::TwinVeto | Blocked::TwinShort | Blocked::TwinOver => "next",
            Blocked::ContractIdle | Blocked::OrderMoved | Blocked::ContractMoved | Blocked::CompanyShort { .. } => "act",
            Blocked::PeriodBefore | Blocked::PeriodAhead => "order",
            Blocked::AmountChanged => "amt",
            Blocked::TradesOpen => "trades",
            Blocked::CopiesApart => "gap",
            Blocked::NotAlone => "alone",
            Blocked::SignersDiffer => "signers",
            Blocked::Shut(_) => "shut",
            Blocked::AlreadyFrozen => "twice",
            Blocked::AlreadyIssued => "filled",
            Blocked::OtherChainRefused => "legs",
            Blocked::BidGone => "sale",
            Blocked::TermOver => "late",
            Blocked::SeatsShort { .. } => "seats",
            Blocked::Unbound(_) => "unbound",
            Blocked::UpperOver => "theirs",
            Blocked::SeatsMoved => "total",
            Blocked::Refused(_) => "dryRun",
        }
    }

    pub const fn contract_says(&self) -> &'static [&'static str] {
        match self {
            Blocked::Held { .. } => &["Held"],
            Blocked::Unfunded(_) | Blocked::PayerShort => &["PullFailed"],
            Blocked::WalletShort { .. } => &["CallFailed", "TransferFailed", "PullFailed"],
            Blocked::Frozen(_) => &["TransferFailed", "PullFailed"],
            Blocked::TwinVeto => &["CallFailed", "BeforeDeadline"],
            Blocked::TwinShort => &["CallFailed", "NoMajority"],
            Blocked::TwinOver => &["CallFailed", "NotPending", "AfterExpiry"],
            Blocked::ContractIdle | Blocked::PeriodBefore | Blocked::PeriodAhead | Blocked::AmountChanged | Blocked::OrderMoved | Blocked::ContractMoved | Blocked::CompanyShort { .. } | Blocked::Refused(_) => &["CallFailed"],
            Blocked::NotAlone => &["NotAlone"],
            Blocked::SignersDiffer => &["BadReceipt"],
            Blocked::BidGone => &["CallFailed", "BadSale", "NothingSold"],
            Blocked::TermOver => &["CallFailed", "TooLate", "BadSale", "BadBid"],
            Blocked::SeatsShort { .. } => &["CallFailed", "BadSeats"],
            Blocked::Unbound(_) => &["CallFailed", "NotAdmitted"],
            Blocked::UpperOver => &["CallFailed", "NotPending", "AfterExpiry"],
            Blocked::SeatsMoved => &["SeatsChanged"],
            Blocked::RollsDiffer | Blocked::TradesOpen | Blocked::CopiesApart | Blocked::Shut(_) | Blocked::AlreadyFrozen | Blocked::AlreadyIssued | Blocked::OtherChainRefused => &[],
        }
    }

    pub const fn by_reading_alone(&self) -> bool {
        self.contract_says().is_empty()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Needless {
    ContractEnded,
    PeriodAfterEnd,
    PeriodPaid,
    OrderEnded,
    ConfirmPassed,
    DeadlinePassed,
    UpperOver,
}

impl Needless {
    pub const fn word(self) -> &'static str {
        match self {
            Needless::ContractEnded => "contract-ended",
            Needless::PeriodAfterEnd => "period-after-end",
            Needless::PeriodPaid => "period-paid",
            Needless::OrderEnded => "order-ended",
            Needless::ConfirmPassed => "confirm-passed",
            Needless::DeadlinePassed => "deadline-passed",
            Needless::UpperOver => "upper-over",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Cause {
    Void(Void),
    Superseded,
    Blocked(Blocked),
    Needless(Needless),
}

impl Cause {
    pub const fn word(&self) -> &'static str {
        match self {
            Cause::Void(v) => v.word(),
            Cause::Superseded => "redo",
            Cause::Blocked(b) => b.word(),
            Cause::Needless(n) => n.word(),
        }
    }
}
