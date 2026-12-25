use chelek::tokens::CanonToken;

macro_rules! tokens {
    ($($member:ident $word:literal),+ $(,)?) => {
        #[derive(Clone, Copy, Debug, PartialEq, Eq)]
        pub enum Token {
            Canon(CanonToken),
            $($member),+
        }

        impl Token {
            pub const OWN: [Token; 39] = [$(Token::$member),+];

            pub fn name(self) -> &'static str {
                match self {
                    Token::Canon(t) => t.as_str(),
                    $(Token::$member => $word),+
                }
            }
        }
    };
}

tokens! {
    Proposal "E_PROPOSAL",
    Missing "E_PROPOSAL_MISSING",
    Closed "E_PROPOSAL_CLOSED",
    V "E_PROPOSAL_V",
    Chain "E_PROPOSAL_CHAIN",
    Window "E_PROPOSAL_WINDOW",
    Calls "E_PROPOSAL_CALLS",
    Call "E_CALL",
    CallMissing "E_CALL_MISSING",
    CallClosed "E_CALL_CLOSED",
    CallTo "E_CALL_TO",
    CallValue "E_CALL_VALUE",
    CallData "E_CALL_DATA",
    Documents "E_PROPOSAL_DOCUMENTS",
    Document "E_DOCUMENT",
    DocumentMissing "E_DOCUMENT_MISSING",
    DocumentClosed "E_DOCUMENT_CLOSED",
    DocumentSha256 "E_DOCUMENT_SHA256",
    DocumentKind "E_DOCUMENT_KIND",
    DocumentName "E_DOCUMENT_NAME",
    DupDocument "E_PROPOSAL_DUP_DOCUMENT",
    TokenAddress "E_PROPOSAL_TOKEN",
    Share "E_PROPOSAL_SHARE",
    Contribution "E_PROPOSAL_CONTRIBUTION",
    Issues "E_PROPOSAL_ISSUE",
    IssueToken "E_PROPOSAL_ISSUE_TOKEN",
    Issue "E_ISSUE",
    IssueMissing "E_ISSUE_MISSING",
    IssueClosed "E_ISSUE_CLOSED",
    IssueHolder "E_ISSUE_HOLDER",
    IssuePayer "E_ISSUE_PAYER",
    IssueSeats "E_ISSUE_SEATS",
    IssueAmount "E_ISSUE_AMOUNT",
    DupIssue "E_PROPOSAL_DUP_ISSUE",
    ShareZero "E_PROPOSAL_SHARE_ZERO",
    Empty "E_PROPOSAL_EMPTY",
    Tags "E_PROPOSAL_TAGS",
    Tag "E_TAG",
    Note "E_PROPOSAL_NOTE",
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
