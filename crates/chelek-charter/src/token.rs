use chelek::tokens::CanonToken;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Token {
    Canon(CanonToken),
    Charter,
    Missing,
    Closed,
    V,
    Chain,
    Seats,
    Window,
    Offset,
    Mask,
    MaskWord,
    MaskTail,
    MaskEmpty,
    Holders,
    Holder,
    HolderMissing,
    HolderClosed,
    HolderAddress,
    HolderSeats,
    DupHolder,
    Sum,
    Predecessor,
    Statement,
    WalkWindow,
}

impl Token {
    pub const OWN: [Token; 23] = [
        Token::Charter,
        Token::Missing,
        Token::Closed,
        Token::V,
        Token::Chain,
        Token::Seats,
        Token::Window,
        Token::Offset,
        Token::Mask,
        Token::MaskWord,
        Token::MaskTail,
        Token::MaskEmpty,
        Token::Holders,
        Token::Holder,
        Token::HolderMissing,
        Token::HolderClosed,
        Token::HolderAddress,
        Token::HolderSeats,
        Token::DupHolder,
        Token::Sum,
        Token::Predecessor,
        Token::Statement,
        Token::WalkWindow,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Token::Canon(t) => t.as_str(),
            Token::Charter => "E_CHARTER",
            Token::Missing => "E_CHARTER_MISSING",
            Token::Closed => "E_CHARTER_CLOSED",
            Token::V => "E_CHARTER_V",
            Token::Chain => "E_CHARTER_CHAIN",
            Token::Seats => "E_CHARTER_SEATS",
            Token::Window => "E_CHARTER_WINDOW",
            Token::Offset => "E_CHARTER_OFFSET",
            Token::Mask => "E_CHARTER_MASK",
            Token::MaskWord => "E_MASK_WORD",
            Token::MaskTail => "E_CHARTER_MASK_TAIL",
            Token::MaskEmpty => "E_CHARTER_MASK_EMPTY",
            Token::Holders => "E_CHARTER_HOLDERS",
            Token::Holder => "E_HOLDER",
            Token::HolderMissing => "E_HOLDER_MISSING",
            Token::HolderClosed => "E_HOLDER_CLOSED",
            Token::HolderAddress => "E_HOLDER_ADDRESS",
            Token::HolderSeats => "E_HOLDER_SEATS",
            Token::DupHolder => "E_CHARTER_DUP_HOLDER",
            Token::Sum => "E_CHARTER_SUM",
            Token::Predecessor => "E_CHARTER_PREDECESSOR",
            Token::Statement => "E_CHARTER_STATEMENT",
            Token::WalkWindow => "E_WALK_WINDOW",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Fault {
    pub token: Token,
    pub index: Option<usize>,
}

impl Fault {
    pub fn at(token: Token, index: usize) -> Fault {
        Fault { token, index: Some(index) }
    }
}

impl From<Token> for Fault {
    fn from(token: Token) -> Fault {
        Fault { token, index: None }
    }
}

impl From<CanonToken> for Fault {
    fn from(t: CanonToken) -> Fault {
        Token::Canon(t).into()
    }
}
