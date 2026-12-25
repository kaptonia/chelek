pub use crate::law::{
    BOOK_NOTE, COMPANY_VIEWS, DOC_CHARTER, DOC_PROPOSAL, DOMAIN_NAME, DOMAIN_VERSION, EIP712_DIGEST_PREFIX, PROXY_INITCODE_PREFIX, PROXY_INITCODE_SUFFIX, SALT_BOOK, SALT_CLOCK, SALT_COMPANY, SALT_COPIES, SALT_LEDGER, SALT_WALLET, STRUCTURAL,
    TYPE_CALL, TYPE_FOUNDING, TYPE_HOLDER, TYPE_ISSUE, TYPE_PROPOSAL, TYPE_RECEIPT, TYPE_RECEIPT_DOMAIN,
};

pub const DOC_RECEIPT_SIGNATURE: &str = "chelek.receipt-signature/1";
pub const DOC_DOSSIER: &str = "chelek.proposal-dossier/1";
pub const DOC_STATEMENT: &str = "chelek.statement/1";

pub const DOCUMENT_VERSIONS: [&str; 5] = [DOC_CHARTER, DOC_PROPOSAL, DOC_RECEIPT_SIGNATURE, DOC_DOSSIER, DOC_STATEMENT];

pub const TYPE_STRINGS: [&str; 7] = [TYPE_RECEIPT_DOMAIN, TYPE_RECEIPT, TYPE_HOLDER, TYPE_FOUNDING, TYPE_CALL, TYPE_ISSUE, TYPE_PROPOSAL];

pub const DEPLOY_SALTS: [&str; 6] = [SALT_COMPANY, SALT_WALLET, SALT_LEDGER, SALT_BOOK, SALT_CLOCK, SALT_COPIES];

pub const LINE_OFFER: &str = "chelek.offer/1";
pub const LINE_OFFER_WITHDRAW: &str = "chelek.offer-withdraw/1";
pub const LINE_PROPOSAL_CARD: &str = "chelek.proposal-card/1";

pub const AGREED_LINES: [&str; 3] = [LINE_OFFER, LINE_OFFER_WITHDRAW, LINE_PROPOSAL_CARD];

pub const ROOM_HEADS: [&str; 7] = ["01", "02", "03", "04", "05", "06", "07"];

pub const URL_SCHEME: &str = "chelek";
pub const COMPANY_LINK: &str = "chelek://company/";

pub const BUNDLE_ID: &str = "com.kaptonia.chelek.app";

pub const CONSENT_ROLES: [&str; 2] = ["chelek-holder", "chelek-manager"];

pub const KIND_ATTACHMENT: &str = "attachment";
pub const KIND_ABI: &str = "abi";

pub const ORIGINAL_KINDS: [&str; 2] = [KIND_ABI, KIND_ATTACHMENT];

pub const PROPOSAL_FILE: &str = "proposal.json";
pub const CHARTER_FILE: &str = "charter.json";

pub const ABI_FILES: [&str; 6] = ["chelek-company.abi.json", "chelek-wallet.abi.json", "chelek-ledger.abi.json", "chelek-book.abi.json", "chelek-copies.abi.json", "galeed-succession-book.abi.json"];

pub const LOCAL_KEY_INFO: &str = "chelek/local/v1";

pub const BACKUP_SUFFIX: &str = ".chelek";

pub const BACKUP_MAGIC: &str = "chelek-backup/1\n";

pub mod local {
    pub const COMPANY: &str = "chelek/local/company";
    pub const VENTURE: &str = "chelek/local/venture";
    pub const DRAFT: &str = "chelek/local/draft";
    pub const PROPOSAL: &str = "chelek/local/proposal";
    pub const ORIGINAL: &str = "chelek/local/original";
    pub const DEAL: &str = "chelek/local/deal";
    pub const OFFER: &str = "chelek/local/offer";
    pub const PROGRESS: &str = "chelek/local/progress";
    pub const LABEL: &str = "chelek/local/label";
    pub const TX_RECEIPT: &str = "chelek/local/tx-receipt";
    pub const NOTICE_READ: &str = "chelek/local/notice-read";
    pub const CASE_POST: &str = "chelek/local/case-post";
    pub const IDENTITY_SETTINGS: &str = "chelek/local/identity-settings";
    pub const READING: &str = "chelek/local/reading";
    pub const READ_FLOOR: &str = "chelek/local/read-floor";
    pub const GLOBAL_SETTINGS: &str = "chelek/local/global-settings";
}

pub const LOCAL_DATA_KINDS: [&str; 16] = [
    local::COMPANY,
    local::VENTURE,
    local::DRAFT,
    local::PROPOSAL,
    local::ORIGINAL,
    local::DEAL,
    local::OFFER,
    local::PROGRESS,
    local::LABEL,
    local::TX_RECEIPT,
    local::NOTICE_READ,
    local::CASE_POST,
    local::IDENTITY_SETTINGS,
    local::READING,
    local::READ_FLOOR,
    local::GLOBAL_SETTINGS,
];

pub mod name {
    pub const IDENTITY: &str = "chelek/name/identity";
    pub const COMPANIES: &str = "chelek/name/companies";
    pub const PROPOSALS: &str = "chelek/name/proposals";
    pub const ORIGINALS: &str = "chelek/name/originals";
    pub const TRADES: &str = "chelek/name/trades";
    pub const CASES: &str = "chelek/name/cases";
    pub const STAGING: &str = "chelek/name/staging";
}

pub const NAME_KINDS: [&str; 7] = [name::IDENTITY, name::COMPANIES, name::PROPOSALS, name::ORIGINALS, name::TRADES, name::CASES, name::STAGING];

pub const READ_FLOOR_FORM: &str = "chelek.store.read-floor/1";
pub const SENDS_FORM: &str = "chelek.store.sends/1";

pub const LABELS_FORM: &str = "chelek.store.labels/1";

pub const SWAP_APP_CODE: &str = "CHELEK";

pub const VENUE_TAGS: [&str; 3] = ["eravon", "galeed", "miknah"];

pub mod venue {
    pub const DOC_TERMS: &str = "eravon.terms/1";
    pub const DOC_LISTING: &str = "eravon.listing/1";
    pub const DOC_RECEIPT: &str = "eravon.receipt/1";
    pub const DOC_SETTLE: &str = "eravon.settle/1";
    pub const TERMS_FENCE_OPEN: &str = "```eravon.terms/1";
    pub const TERMS_FENCE_CLOSE: &str = "```";
    pub const TYPE_OUTCOME: &str = "Outcome(uint16 buyerBps,uint16 sellerBps,uint8 feeBearer)";
    pub const TYPE_OFFER: &str = "Offer(address sellerKey,address judge,address guild,address sellerPayout,address sellerFund,address token,uint256 amount,uint32 deliveryWindow,uint32 confirmWindow,uint32 openWindow,bool buyerMayOpen,Outcome[] ladder,bytes32 termsHash,bytes32 amanahHash,bytes32 quoteHash,uint256 nonce,uint256 expiry)Outcome(uint16 buyerBps,uint16 sellerBps,uint8 feeBearer)";
    pub const TYPE_ORDER_TERMS: &str = "OrderTerms(Offer offer,address buyerKey,address buyerPayout,uint64 openBy,address prev)Offer(address sellerKey,address judge,address guild,address sellerPayout,address sellerFund,address token,uint256 amount,uint32 deliveryWindow,uint32 confirmWindow,uint32 openWindow,bool buyerMayOpen,Outcome[] ladder,bytes32 termsHash,bytes32 amanahHash,bytes32 quoteHash,uint256 nonce,uint256 expiry)Outcome(uint16 buyerBps,uint16 sellerBps,uint8 feeBearer)";
    pub const TYPE_EIP712_DOMAIN: &str = "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)";
    pub const TYPE_SETTLE: &str = "Settle(uint16 buyerBps,uint256 expiry)";
    pub const DOMAIN_NAME: &str = "ERAVON";
    pub const DOMAIN_VERSION: &str = "1";
    pub const PREFIX_ORDER: &str = "eravon://order?";
}
