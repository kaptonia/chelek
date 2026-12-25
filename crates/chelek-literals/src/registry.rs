use crate::literals as lit;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Role {
    DocumentVersion,
    TypedDataType,
    TypedDataDomain,
    TypedDataPrefix,
    SwapApp,
    DeploySalt,
    ProxyCodeFragment,
    StructuralCall,
    CompanyView,
    BookNote,
    OriginalKind,
    CompanyLink,
    AgreedLine,
    RoomHead,
    FileName,
    PlatformIdentifier,
    ProductName,
    ConsentRole,
    ZikaronSeam,
    VenueWord,
    LocalData,
    LocalDataKind,
    DocumentForm,
    NameKind,
    Environment,
}

impl Role {
    pub const fn name(self) -> &'static str {
        match self {
            Role::DocumentVersion => "document-version",
            Role::TypedDataType => "typed-data-type",
            Role::TypedDataDomain => "typed-data-domain",
            Role::TypedDataPrefix => "typed-data-prefix",
            Role::SwapApp => "swap-app",
            Role::DeploySalt => "deploy-salt",
            Role::ProxyCodeFragment => "proxy-code-fragment",
            Role::StructuralCall => "structural-call",
            Role::CompanyView => "company-view",
            Role::BookNote => "book-note",
            Role::OriginalKind => "original-kind",
            Role::CompanyLink => "company-link",
            Role::AgreedLine => "agreed-line",
            Role::RoomHead => "room-head",
            Role::FileName => "file-name",
            Role::PlatformIdentifier => "platform-identifier",
            Role::ProductName => "product-name",
            Role::ConsentRole => "consent-role",
            Role::ZikaronSeam => "zikaron-seam",
            Role::VenueWord => "venue-word",
            Role::LocalData => "local-data",
            Role::LocalDataKind => "local-data-kind",
            Role::DocumentForm => "document-form",
            Role::NameKind => "name-kind",
            Role::Environment => "environment",
        }
    }

    pub fn family(self, literal: &str) -> &'static str {
        match self {
            Role::DocumentVersion | Role::DeploySalt | Role::ProxyCodeFragment | Role::StructuralCall | Role::CompanyView | Role::BookNote | Role::OriginalKind | Role::VenueWord => "spec-value",
            Role::TypedDataType | Role::TypedDataDomain | Role::TypedDataPrefix | Role::SwapApp => "signing-domain",
            Role::CompanyLink | Role::AgreedLine | Role::RoomHead => "payload-prefix",
            Role::FileName | Role::PlatformIdentifier | Role::ProductName | Role::ConsentRole | Role::ZikaronSeam => "name",
            Role::LocalDataKind | Role::DocumentForm => "document-form",
            Role::NameKind => "derivation-purpose",
            Role::Environment => "environment",
            Role::LocalData => {
                if literal.ends_with('\n') {
                    "file-magic"
                } else if literal == lit::BACKUP_SUFFIX {
                    "name"
                } else {
                    "derivation-purpose"
                }
            }
        }
    }

    pub const ALL: [Role; 25] = [
        Role::DocumentVersion,
        Role::TypedDataType,
        Role::TypedDataDomain,
        Role::TypedDataPrefix,
        Role::SwapApp,
        Role::DeploySalt,
        Role::ProxyCodeFragment,
        Role::StructuralCall,
        Role::CompanyView,
        Role::BookNote,
        Role::OriginalKind,
        Role::CompanyLink,
        Role::AgreedLine,
        Role::RoomHead,
        Role::FileName,
        Role::PlatformIdentifier,
        Role::ProductName,
        Role::ConsentRole,
        Role::ZikaronSeam,
        Role::VenueWord,
        Role::LocalData,
        Role::LocalDataKind,
        Role::DocumentForm,
        Role::NameKind,
        Role::Environment,
    ];
}

#[derive(Clone, Copy, Debug)]
pub struct Entry {
    pub literal: &'static str,
    pub at: &'static str,
    pub also: &'static [&'static str],
    pub role: Role,
    pub sources: &'static [&'static str],
}

const fn e(literal: &'static str, at: &'static str, role: Role, sources: &'static [&'static str]) -> Entry {
    Entry { literal, at, also: &[], role, sources }
}

const fn e_at(literal: &'static str, at: &'static str, also: &'static [&'static str], role: Role, sources: &'static [&'static str]) -> Entry {
    Entry { literal, at, also, role, sources }
}

impl Entry {
    pub fn places(&self) -> Vec<&'static str> {
        std::iter::once(self.at).chain(self.also.iter().copied()).collect()
    }
}

const S_CHARTER: &[&str] = &["chelek.charter/1 §3.2, §7"];
const S_PROPOSAL: &[&str] = &["chelek.proposal/1 §3.2, §7"];
const S_HANDED: &[&str] = &["chosen by this product: the format of what it hands to people"];
const S_RECEIPT: &[&str] = &["chelek-book-v1.md §5", "ChelekBook.sol"];
const S_FOUNDING: &[&str] = &["chelek.charter/1 §6.1", "Chelek.sol"];
const S_ACT: &[&str] = &["chelek.proposal/1 §4.1", "Chelek.sol"];
const S_SALT: &[&str] = &["base/chelek/standard/CODEHASH.md"];
const S_PROXY: &[&str] = &["chelek.charter/1 §1", "Chelek.sol"];
const S_STRUCTURAL: &[&str] = &["chelek.proposal/1 §4.2"];
const S_VIEW: &[&str] = &["Chelek.sol"];
const S_NOTE: &[&str] = &["chelek-book-v1.md §8", "ChelekBook.sol"];
const S_KIND: &[&str] = &["chelek.proposal/1 §3.4", "chosen by this product: the kinds it writes"];
const S_LINK: &[&str] = &["chosen by this product: the link to one company"];
const S_LINES: &[&str] = &["chosen by this product: the last line of a letter a program reads"];
const S_ROOMS: &[&str] = &["chosen by this product: the first byte of a room number"];
const S_PLATFORM: &[&str] = &["chosen by this product: URL scheme and bundle identifier"];
const S_PRODUCT: &[&str] = &["chosen by this product: its names"];
const S_CONSENT: &[&str] = &["chosen by this product: the role it takes in a ZIKARON identity"];
const S_SWAP: &[&str] = &["chosen by this product: the application named in a gas-free swap order"];
const S_LOCAL: &[&str] = &["chosen by this product: local data encryption and backups"];
const S_FORMS: &[&str] = &["chosen by this product: the format of its own files"];
const S_NAMES: &[&str] = &["chosen by this product: file name derivation"];
const S_LAYOUT: &[&str] = &["chosen by this product: the data root's layout and the single-writer lock"];
const S_ENV: &[&str] = &["chosen by this product: environment variables it reads or passes"];
const S_ZIKARON: &[&str] = &["zikaron.kit/1"];
const S_ZIKARON_READER: &[&str] = &["ZIKARON's chain reader, taken whole: what it writes on this disk"];
const S_VENUE: &[&str] = &["ERAVON's standard and laws: read where a company is a party there"];

pub const ENTRIES: &[Entry] = &[
    e(lit::DOC_CHARTER, "chelek_literals::literals::DOC_CHARTER", Role::DocumentVersion, S_CHARTER),
    e(lit::DOC_PROPOSAL, "chelek_literals::literals::DOC_PROPOSAL", Role::DocumentVersion, S_PROPOSAL),
    e(lit::DOC_RECEIPT_SIGNATURE, "chelek_literals::literals::DOC_RECEIPT_SIGNATURE", Role::DocumentVersion, S_HANDED),
    e(lit::DOC_DOSSIER, "chelek_literals::literals::DOC_DOSSIER", Role::DocumentVersion, S_HANDED),
    e(lit::DOC_STATEMENT, "chelek_literals::literals::DOC_STATEMENT", Role::DocumentVersion, S_HANDED),
    e(lit::TYPE_RECEIPT_DOMAIN, "chelek_literals::literals::TYPE_RECEIPT_DOMAIN", Role::TypedDataType, S_RECEIPT),
    e(lit::TYPE_RECEIPT, "chelek_literals::literals::TYPE_RECEIPT", Role::TypedDataType, S_RECEIPT),
    e(lit::TYPE_HOLDER, "chelek_literals::literals::TYPE_HOLDER", Role::TypedDataType, S_FOUNDING),
    e(lit::TYPE_FOUNDING, "chelek_literals::literals::TYPE_FOUNDING", Role::TypedDataType, S_FOUNDING),
    e(lit::TYPE_CALL, "chelek_literals::literals::TYPE_CALL", Role::TypedDataType, S_ACT),
    e(lit::TYPE_ISSUE, "chelek_literals::literals::TYPE_ISSUE", Role::TypedDataType, S_ACT),
    e(lit::TYPE_PROPOSAL, "chelek_literals::literals::TYPE_PROPOSAL", Role::TypedDataType, S_ACT),
    e(lit::DOMAIN_NAME, "chelek_literals::literals::DOMAIN_NAME", Role::TypedDataDomain, S_RECEIPT),
    e(lit::DOMAIN_VERSION, "chelek_literals::literals::DOMAIN_VERSION", Role::TypedDataDomain, S_RECEIPT),
    e(lit::EIP712_DIGEST_PREFIX, "chelek_literals::literals::EIP712_DIGEST_PREFIX", Role::TypedDataPrefix, S_RECEIPT),
    e(lit::SALT_COMPANY, "chelek_literals::literals::SALT_COMPANY", Role::DeploySalt, S_SALT),
    e(lit::SALT_WALLET, "chelek_literals::literals::SALT_WALLET", Role::DeploySalt, S_SALT),
    e(lit::SALT_LEDGER, "chelek_literals::literals::SALT_LEDGER", Role::DeploySalt, S_SALT),
    e(lit::SALT_BOOK, "chelek_literals::literals::SALT_BOOK", Role::DeploySalt, S_SALT),
    e(lit::SALT_CLOCK, "chelek_literals::literals::SALT_CLOCK", Role::DeploySalt, S_SALT),
    e(lit::SALT_COPIES, "chelek_literals::literals::SALT_COPIES", Role::DeploySalt, S_SALT),
    e(lit::PROXY_INITCODE_PREFIX, "chelek_literals::literals::PROXY_INITCODE_PREFIX", Role::ProxyCodeFragment, S_PROXY),
    e(lit::PROXY_INITCODE_SUFFIX, "chelek_literals::literals::PROXY_INITCODE_SUFFIX", Role::ProxyCodeFragment, S_PROXY),
    e(lit::STRUCTURAL[0], "chelek_literals::literals::STRUCTURAL[0]", Role::StructuralCall, S_STRUCTURAL),
    e(lit::STRUCTURAL[1], "chelek_literals::literals::STRUCTURAL[1]", Role::StructuralCall, S_STRUCTURAL),
    e(lit::STRUCTURAL[2], "chelek_literals::literals::STRUCTURAL[2]", Role::StructuralCall, S_STRUCTURAL),
    e(lit::STRUCTURAL[3], "chelek_literals::literals::STRUCTURAL[3]", Role::StructuralCall, S_STRUCTURAL),
    e(lit::STRUCTURAL[4], "chelek_literals::literals::STRUCTURAL[4]", Role::StructuralCall, S_STRUCTURAL),
    e(lit::STRUCTURAL[5], "chelek_literals::literals::STRUCTURAL[5]", Role::StructuralCall, S_STRUCTURAL),
    e(lit::STRUCTURAL[6], "chelek_literals::literals::STRUCTURAL[6]", Role::StructuralCall, S_STRUCTURAL),
    e(lit::STRUCTURAL[7], "chelek_literals::literals::STRUCTURAL[7]", Role::StructuralCall, S_STRUCTURAL),
    e(lit::STRUCTURAL[8], "chelek_literals::literals::STRUCTURAL[8]", Role::StructuralCall, S_STRUCTURAL),
    e(lit::STRUCTURAL[9], "chelek_literals::literals::STRUCTURAL[9]", Role::StructuralCall, S_STRUCTURAL),
    e(lit::STRUCTURAL[10], "chelek_literals::literals::STRUCTURAL[10]", Role::StructuralCall, S_STRUCTURAL),
    e(lit::STRUCTURAL[11], "chelek_literals::literals::STRUCTURAL[11]", Role::StructuralCall, S_STRUCTURAL),
    e(lit::STRUCTURAL[12], "chelek_literals::literals::STRUCTURAL[12]", Role::StructuralCall, S_STRUCTURAL),
    e(lit::COMPANY_VIEWS[0], "chelek_literals::literals::COMPANY_VIEWS[0]", Role::CompanyView, S_VIEW),
    e(lit::COMPANY_VIEWS[1], "chelek_literals::literals::COMPANY_VIEWS[1]", Role::CompanyView, S_VIEW),
    e(lit::COMPANY_VIEWS[2], "chelek_literals::literals::COMPANY_VIEWS[2]", Role::CompanyView, S_VIEW),
    e(lit::COMPANY_VIEWS[3], "chelek_literals::literals::COMPANY_VIEWS[3]", Role::CompanyView, S_VIEW),
    e(lit::BOOK_NOTE[0], "chelek_literals::literals::BOOK_NOTE[0]", Role::BookNote, S_NOTE),
    e(lit::KIND_ABI, "chelek_literals::literals::KIND_ABI", Role::OriginalKind, S_KIND),
    e(lit::KIND_ATTACHMENT, "chelek_literals::literals::KIND_ATTACHMENT", Role::OriginalKind, S_KIND),
    e(lit::COMPANY_LINK, "chelek_literals::literals::COMPANY_LINK", Role::CompanyLink, S_LINK),
    e(lit::LINE_OFFER, "chelek_literals::literals::LINE_OFFER", Role::AgreedLine, S_LINES),
    e(lit::LINE_OFFER_WITHDRAW, "chelek_literals::literals::LINE_OFFER_WITHDRAW", Role::AgreedLine, S_LINES),
    e(lit::LINE_PROPOSAL_CARD, "chelek_literals::literals::LINE_PROPOSAL_CARD", Role::AgreedLine, S_LINES),
    e(lit::ROOM_HEADS[0], "chelek_literals::literals::ROOM_HEADS[0]", Role::RoomHead, S_ROOMS),
    e(lit::ROOM_HEADS[1], "chelek_literals::literals::ROOM_HEADS[1]", Role::RoomHead, S_ROOMS),
    e(lit::ROOM_HEADS[2], "chelek_literals::literals::ROOM_HEADS[2]", Role::RoomHead, S_ROOMS),
    e(lit::ROOM_HEADS[3], "chelek_literals::literals::ROOM_HEADS[3]", Role::RoomHead, S_ROOMS),
    e(lit::ROOM_HEADS[4], "chelek_literals::literals::ROOM_HEADS[4]", Role::RoomHead, S_ROOMS),
    e(lit::ROOM_HEADS[5], "chelek_literals::literals::ROOM_HEADS[5]", Role::RoomHead, S_ROOMS),
    e(lit::ROOM_HEADS[6], "chelek_literals::literals::ROOM_HEADS[6]", Role::RoomHead, S_ROOMS),
    e(lit::ABI_FILES[0], "chelek_literals::literals::ABI_FILES[0]", Role::FileName, S_KIND),
    e(lit::ABI_FILES[1], "chelek_literals::literals::ABI_FILES[1]", Role::FileName, S_KIND),
    e(lit::ABI_FILES[2], "chelek_literals::literals::ABI_FILES[2]", Role::FileName, S_KIND),
    e(lit::ABI_FILES[3], "chelek_literals::literals::ABI_FILES[3]", Role::FileName, S_KIND),
    e(lit::ABI_FILES[4], "chelek_literals::literals::ABI_FILES[4]", Role::FileName, S_KIND),
    e(lit::ABI_FILES[5], "chelek_literals::literals::ABI_FILES[5]", Role::FileName, S_KIND),
    e(lit::PROPOSAL_FILE, "chelek_literals::literals::PROPOSAL_FILE", Role::FileName, S_KIND),
    e(lit::CHARTER_FILE, "chelek_literals::literals::CHARTER_FILE", Role::FileName, S_KIND),
    e_at(lit::URL_SCHEME, "chelek_literals::literals::URL_SCHEME", &["chelek_os::cli_path::NAME", "chelek_vault::backup::EXT"], Role::ProductName, S_PRODUCT),
    e(lit::BUNDLE_ID, "chelek_literals::literals::BUNDLE_ID", Role::PlatformIdentifier, S_PLATFORM),
    e(lit::CONSENT_ROLES[0], "chelek_literals::literals::CONSENT_ROLES[0]", Role::ConsentRole, S_CONSENT),
    e(lit::CONSENT_ROLES[1], "chelek_literals::literals::CONSENT_ROLES[1]", Role::ConsentRole, S_CONSENT),
    e(lit::SWAP_APP_CODE, "chelek_literals::literals::SWAP_APP_CODE", Role::SwapApp, S_SWAP),
    e_at(lit::LOCAL_KEY_INFO, "chelek_literals::literals::LOCAL_KEY_INFO", &["chelek_seal::keybox::LOCAL_INFO"], Role::LocalData, S_LOCAL),
    e(lit::BACKUP_SUFFIX, "chelek_literals::literals::BACKUP_SUFFIX", Role::LocalData, S_LOCAL),
    e_at(lit::BACKUP_MAGIC, "chelek_literals::literals::BACKUP_MAGIC", &["chelek_vault::backup::MAGIC"], Role::LocalData, S_LOCAL),
    e(lit::local::COMPANY, "chelek_literals::literals::local::COMPANY", Role::LocalDataKind, S_LOCAL),
    e(lit::local::VENTURE, "chelek_literals::literals::local::VENTURE", Role::LocalDataKind, S_LOCAL),
    e(lit::local::DRAFT, "chelek_literals::literals::local::DRAFT", Role::LocalDataKind, S_LOCAL),
    e(lit::local::PROPOSAL, "chelek_literals::literals::local::PROPOSAL", Role::LocalDataKind, S_LOCAL),
    e(lit::local::ORIGINAL, "chelek_literals::literals::local::ORIGINAL", Role::LocalDataKind, S_LOCAL),
    e(lit::local::DEAL, "chelek_literals::literals::local::DEAL", Role::LocalDataKind, S_LOCAL),
    e(lit::local::OFFER, "chelek_literals::literals::local::OFFER", Role::LocalDataKind, S_LOCAL),
    e(lit::local::PROGRESS, "chelek_literals::literals::local::PROGRESS", Role::LocalDataKind, S_LOCAL),
    e(lit::local::LABEL, "chelek_literals::literals::local::LABEL", Role::LocalDataKind, S_LOCAL),
    e(lit::local::TX_RECEIPT, "chelek_literals::literals::local::TX_RECEIPT", Role::LocalDataKind, S_LOCAL),
    e(lit::local::NOTICE_READ, "chelek_literals::literals::local::NOTICE_READ", Role::LocalDataKind, S_LOCAL),
    e(lit::local::CASE_POST, "chelek_literals::literals::local::CASE_POST", Role::LocalDataKind, S_LOCAL),
    e(lit::local::IDENTITY_SETTINGS, "chelek_literals::literals::local::IDENTITY_SETTINGS", Role::LocalDataKind, S_LOCAL),
    e(lit::local::READING, "chelek_literals::literals::local::READING", Role::LocalDataKind, S_LOCAL),
    e(lit::local::READ_FLOOR, "chelek_literals::literals::local::READ_FLOOR", Role::LocalDataKind, S_LOCAL),
    e(lit::local::GLOBAL_SETTINGS, "chelek_literals::literals::local::GLOBAL_SETTINGS", Role::LocalDataKind, S_LOCAL),
    e(lit::name::IDENTITY, "chelek_literals::literals::name::IDENTITY", Role::NameKind, S_NAMES),
    e(lit::name::COMPANIES, "chelek_literals::literals::name::COMPANIES", Role::NameKind, S_NAMES),
    e(lit::name::PROPOSALS, "chelek_literals::literals::name::PROPOSALS", Role::NameKind, S_NAMES),
    e(lit::name::ORIGINALS, "chelek_literals::literals::name::ORIGINALS", Role::NameKind, S_NAMES),
    e(lit::name::TRADES, "chelek_literals::literals::name::TRADES", Role::NameKind, S_NAMES),
    e(lit::name::CASES, "chelek_literals::literals::name::CASES", Role::NameKind, S_NAMES),
    e(lit::name::STAGING, "chelek_literals::literals::name::STAGING", Role::NameKind, S_NAMES),
    e(lit::READ_FLOOR_FORM, "chelek_literals::literals::READ_FLOOR_FORM", Role::DocumentForm, S_FORMS),
    e(lit::LABELS_FORM, "chelek_literals::literals::LABELS_FORM", Role::DocumentForm, S_FORMS),
    e("chelek-local/1\n", "chelek_glue::sealed::MAGIC", Role::LocalData, S_LOCAL),
    e("chelek-local/2\n", "chelek_glue::sealed::MAGIC_V2", Role::LocalData, S_LOCAL),
    e_at("CHELEK", "chelek_os::house::APP_FOLDER", &["chelek_os::house::DATA_FOLDER", "chelek_os::windows::APP_FOLDER", "chelek_chain::nodes::PRODUCT", "chelek_vault::home::HOME_STEM"], Role::ProductName, S_PRODUCT),
    e(".chelek-desk.d", "chelek_os::machine::APP_DIR", Role::ProductName, S_PRODUCT),
    e(".chelek-desk", "chelek_os::machine::POINTER", Role::ProductName, S_PRODUCT),
    e("chelek-handoff.txt", "chelek_glue::names::HANDOFF_NOTE", Role::FileName, S_LAYOUT),
    e("chelek/1", "chelek::tokens::SPEC", Role::DocumentForm, S_FORMS),
    e(crate::REGISTRY_NAME, "chelek_literals::REGISTRY_NAME", Role::ProductName, S_PRODUCT),
    e("chelek-cli.exe", "chelek_os::house::CLI_EXE_WINDOWS", Role::ProductName, S_PRODUCT),
    e("chelek-door-", "chelek_os::door::NAME_HEAD", Role::ProductName, S_PRODUCT),
    e("chelek-unpack-", "chelek_glue::read::UNPACK_HEAD", Role::ProductName, S_PRODUCT),
    e("chelek-", "chelek_os::house::THREAD_HEAD", Role::ProductName, S_PRODUCT),
    e("chelek-window", "chelek_os::unix::TOOLBAR_ID", Role::ProductName, S_PRODUCT),
    e(".cks-tmp-", "chelek_glue::layout::TMP_PREFIX", Role::FileName, S_LAYOUT),
    e(".cks-lock", "chelek_glue::layout::LOCK_SUFFIX", Role::FileName, S_LAYOUT),
    e(crate::trace::V_TRACE_DOC, "chelek_literals::trace::V_TRACE_DOC", Role::DocumentForm, S_FORMS),
    e(crate::ANSWER_VERSION, "chelek_literals::ANSWER_VERSION", Role::DocumentForm, S_FORMS),
    e_at(crate::trace::ENV_TRACE, "chelek_literals::trace::ENV_TRACE", &["chelek_glue::trace::TRACE_ENV", "chelek_vault::trace::SINK_ENV"], Role::Environment, S_ENV),
    e(crate::trace::CAP_ENV, "chelek_literals::trace::CAP_ENV", Role::Environment, S_ENV),
    e("CHELEK_ASKS_OUT", "chelek::asks::VAR", Role::Environment, S_ENV),
    e("CHELEK_CLI_LINK_DIR", "chelek_os::cli_path::ENV_DIR", Role::Environment, S_ENV),
    e(crate::constants::ATTEST_HOST_VAR, "chelek_literals::constants::ATTEST_HOST_VAR", Role::Environment, S_ENV),
    e(crate::constants::COW_HOST_VAR, "chelek_literals::constants::COW_HOST_VAR", Role::Environment, S_ENV),
    e(crate::constants::POST_STATIONS_VAR, "chelek_literals::constants::POST_STATIONS_VAR", Role::Environment, S_ENV),
    e(crate::constants::UPDATE_HOST_VAR, "chelek_literals::constants::UPDATE_HOST_VAR", Role::Environment, S_ENV),
    e(chelek_os::DATA_VAR, "chelek_os::DATA_VAR", Role::Environment, S_ENV),
    e(lit::SENDS_FORM, "chelek_literals::literals::SENDS_FORM", Role::DocumentForm, S_FORMS),
    e("chelek.store.settings/3", "chelek_store::seam::V_SETTINGS", Role::DocumentForm, S_FORMS),
    e("chelek.store.identity-settings/2", "chelek_store::seam::V_IDENTITY_SETTINGS", Role::DocumentForm, S_FORMS),
    e("chelek.store.reading/3", "chelek_store::seam::V_READING", Role::DocumentForm, S_FORMS),
    e("chelek.store.readings/1", "chelek_store::seam::V_READINGS", Role::DocumentForm, S_FORMS),
    e("chelek.store.record/1", "chelek_store::seam::V_RECORD", Role::DocumentForm, S_FORMS),
    e("chelek.store.archive/1", "chelek_store::seam::V_ARCHIVE", Role::DocumentForm, S_FORMS),
    e("chelek.store.lock/1", "chelek_seal::pen::LOCK_FORM", Role::DocumentForm, S_FORMS),
    e("chelek.store.exports/1", "chelek_store::seam::V_EXPORTS", Role::DocumentForm, S_FORMS),
    e("chelek.known-emitters/1", "chelek_scan::codes::FORM", Role::DocumentForm, S_FORMS),
    e("chelek.not-companies/1", "chelek_scan::strangers::FORM", Role::DocumentForm, S_FORMS),
    e("chelek.store.mirror/1", "chelek_store::seam::V_MIRROR", Role::DocumentForm, S_FORMS),
    e_at("chelek-machine-mark", "chelek_seal::writer::MACHINE_FILE", &["chelek_store::seam::F_MACHINE_MARK"], Role::FileName, S_LAYOUT),
    e("chelek-desk/machine/1", "chelek_vault::machine::SHAPE", Role::DocumentForm, S_FORMS),
    e("chelek-desk/backup-index/1", "chelek_vault::backup::INDEX_FORM", Role::DocumentForm, S_FORMS),
    e("chelek-desk", "chelek_vault::backup::APP", Role::ProductName, S_PRODUCT),
    e("chelek-key-", "chelek_vault::seam::KEYFILE_PREFIX", Role::ProductName, S_PRODUCT),
    e("chelek-local/gone", "chelek_vault::local::GONE", Role::LocalData, S_LOCAL),
    e("chelekChains", "chelek_vault::chains::OWN", Role::LocalData, S_LOCAL),
    e("CHELEK_DESK_HOME", "chelek_vault::home::HOME_ENV", Role::Environment, S_ENV),
    e("CHELEK_REST_KEYS", "chelek_vault::chainx::REST_KEYS_ENV", Role::Environment, S_ENV),
    e("chelek-desk/identities/2", "chelek_seal::identities::SHAPE", Role::DocumentForm, S_FORMS),
    e("chelek-desk/identities/1", "chelek_seal::identities::SHAPE_V1", Role::DocumentForm, S_FORMS),
    e("chelek-desk/keybox/3", "chelek_seal::keybox::SHAPE", Role::DocumentForm, S_FORMS),
    e("chelek-desk/keybox/2", "chelek_seal::keybox::SHAPE_V2", Role::DocumentForm, S_FORMS),
    e("chelek-desk/keybox/1", "chelek_seal::keybox::SHAPE_V1", Role::DocumentForm, S_FORMS),
    e("chelek-keybox/2", "chelek_seal::keybox::BIND_DOMAIN", Role::LocalData, S_LOCAL),
    e("chelek/keybox/member/v1", "chelek_seal::keybox::MEMBER_INFO", Role::LocalData, S_LOCAL),
    e("chelek/cli-credential/2", "chelek_seal::credential::DOMAIN", Role::LocalData, S_LOCAL),
    e("chelek-local/place-key", "chelek_seal::envelope::PLACE_KEY_INFO", Role::LocalData, S_LOCAL),
    e("chelek-local/owner", "chelek_seal::envelope::OWNER_DOMAIN", Role::LocalData, S_LOCAL),
    e("chelek-local/place", "chelek_seal::envelope::PLACE_DOMAIN", Role::LocalData, S_LOCAL),
    e("chelek/names/v1", "chelek_seal::keybox::NAMES_INFO", Role::LocalData, S_NAMES),
    e(".ck-next", "chelek_seal::envelope::NEXT", Role::FileName, S_LAYOUT),
    e(".ck-sealed", "chelek_seal::places::MACHINE_EXT", Role::FileName, S_LAYOUT),
    e("ckp_", "chelek_seal::credential::PASS_PREFIX", Role::LocalData, S_LOCAL),
    e("CHELEK_CLI_PASS", "chelek_seal::credential::PASS_ENV", Role::Environment, S_ENV),
    e("CHELEK_TIMEOUT_SECS", "chelek_chain::nodes::TIMEOUT_SECS_VAR", Role::Environment, S_ENV),
    e("CHELEK_TIMEOUT_MS", "chelek_chain::nodes::TIMEOUT_MS_VAR", Role::Environment, S_ENV),
    e("CHELEK_MAX_ANSWER_BYTES", "chelek_chain::nodes::MAX_ANSWER_VAR", Role::Environment, S_ENV),
    e("zikaron-kit-file/1\n", "chelek_recordkit::v2::tokens::ONE_FILE_MAGIC", Role::ZikaronSeam, S_ZIKARON),
    e("zikaron.settled-logs/2", "chelek_chain::kept::SETTLED_FORM", Role::ZikaronSeam, S_ZIKARON_READER),
    e("cli-sent", "chelek_chain::kept::SENT_DIR", Role::ZikaronSeam, S_ZIKARON_READER),
    e("zikaron cli-sent/1", "chelek_chain::kept::SENT_INFO", Role::ZikaronSeam, S_ZIKARON_READER),
    e(".zks-tmp-", "chelek_chain::kept::SENT_TEMP", Role::ZikaronSeam, S_ZIKARON_READER),
    e(lit::venue::DOC_TERMS, "chelek_literals::literals::venue::DOC_TERMS", Role::VenueWord, S_VENUE),
    e(lit::venue::DOC_LISTING, "chelek_literals::literals::venue::DOC_LISTING", Role::VenueWord, S_VENUE),
    e(lit::venue::DOC_RECEIPT, "chelek_literals::literals::venue::DOC_RECEIPT", Role::VenueWord, S_VENUE),
    e(lit::venue::DOC_SETTLE, "chelek_literals::literals::venue::DOC_SETTLE", Role::VenueWord, S_VENUE),
    e(lit::venue::TERMS_FENCE_OPEN, "chelek_literals::literals::venue::TERMS_FENCE_OPEN", Role::VenueWord, S_VENUE),
    e(lit::venue::TERMS_FENCE_CLOSE, "chelek_literals::literals::venue::TERMS_FENCE_CLOSE", Role::VenueWord, S_VENUE),
    e(lit::venue::TYPE_OUTCOME, "chelek_literals::literals::venue::TYPE_OUTCOME", Role::VenueWord, S_VENUE),
    e(lit::venue::TYPE_OFFER, "chelek_literals::literals::venue::TYPE_OFFER", Role::VenueWord, S_VENUE),
    e(lit::venue::TYPE_ORDER_TERMS, "chelek_literals::literals::venue::TYPE_ORDER_TERMS", Role::VenueWord, S_VENUE),
    e(lit::venue::TYPE_EIP712_DOMAIN, "chelek_literals::literals::venue::TYPE_EIP712_DOMAIN", Role::VenueWord, S_VENUE),
    e(lit::venue::TYPE_SETTLE, "chelek_literals::literals::venue::TYPE_SETTLE", Role::VenueWord, S_VENUE),
    e(lit::venue::DOMAIN_NAME, "chelek_literals::literals::venue::DOMAIN_NAME", Role::VenueWord, S_VENUE),
    e(lit::venue::DOMAIN_VERSION, "chelek_literals::literals::venue::DOMAIN_VERSION", Role::VenueWord, S_VENUE),
    e(lit::venue::PREFIX_ORDER, "chelek_literals::literals::venue::PREFIX_ORDER", Role::VenueWord, S_VENUE),
];

pub const PAIRS: &[(&str, &[Role])] = &[
    ("CHELEK", &[Role::ProductName, Role::SwapApp]),
    ("chelek/1", &[Role::DeploySalt, Role::DocumentForm]),
];

#[derive(Clone, Copy, Debug)]
pub struct DerivationPath {
    pub path: &'static str,
    pub role: &'static str,
    pub sources: &'static [&'static str],
}

const S_DERIVE: &[&str] = &["BIP-44", "chosen by this product: project number 3' and one key a generation"];

pub const DERIVATION_PATHS: &[DerivationPath] = &[
    DerivationPath { path: crate::constants::HOLDER_KEY_PATH, role: "holder", sources: S_DERIVE },
    DerivationPath { path: "m/44'/60'/3'/g/0", role: "holder-generation-g", sources: S_DERIVE },
];

pub fn self_check() -> Result<(), &'static str> {
    let entries = entries();
    if entries.is_empty() {
        return Err("E_REGISTRY_EMPTY");
    }
    for (i, a) in entries.iter().enumerate() {
        if a.sources.is_empty() || a.at.is_empty() {
            return Err("E_REGISTRY_NO_SOURCE");
        }
        for b in entries.iter().skip(i + 1) {
            if a.literal == b.literal && lender(a) == lender(b) {
                if a.role == b.role {
                    return Err("E_REGISTRY_DUPLICATE");
                }
                let paired = PAIRS.iter().any(|(l, roles)| *l == a.literal && roles.contains(&a.role) && roles.contains(&b.role));
                if !paired {
                    return Err("E_REGISTRY_CROSS_ROLE");
                }
            }
        }
    }
    Ok(())
}

fn entries() -> &'static [Entry] {
    ENTRIES
}

pub fn lender(e: &Entry) -> Option<&'static str> {
    match e.role {
        Role::ZikaronSeam => Some("zikaron"),
        Role::VenueWord => Some(lit::VENUE_TAGS[0]),
        _ => None,
    }
}

pub fn literals() -> Vec<&'static str> {
    entries().iter().filter(|x| lender(x).is_none()).map(|x| x.literal).chain(DERIVATION_PATHS.iter().map(|d| d.path)).collect()
}

pub fn family_json() -> Vec<u8> {
    use crate::json::Out;
    const ROLES: [&str; 11] = [
        "name", "request-product-name", "file-magic", "document-form", "spec-value", "signing-domain", "payload-prefix", "recording-mark",
        "derivation-purpose", "derivation-path", "environment",
    ];
    let says = |e: &Entry| format!("[{}] {}", e.role.name(), e.sources.join("; "));
    let row = |e: &Entry, role: &str| Out::O(vec![("at", Out::S(e.places().join(", "))), ("literal", Out::S(e.literal.to_string())), ("role", Out::S(role.to_string())), ("says", Out::S(says(e)))]);
    let mut entries: Vec<Out> = ENTRIES.iter().filter(|e| lender(e).is_none()).map(|e| row(e, e.role.family(e.literal))).collect();
    for d in DERIVATION_PATHS {
        entries.push(Out::O(vec![
            ("at", Out::S(format!("chelek_literals::registry::DERIVATION_PATHS[{}]", d.role))),
            ("literal", Out::S(d.path.to_string())),
            ("role", Out::S("derivation-path".to_string())),
            ("says", Out::S(format!("[{}] {}", d.role, d.sources.join("; ")))),
        ]));
    }
    let lent = |from: &str| -> Out {
        let theirs: Vec<&Entry> = ENTRIES.iter().filter(|e| lender(e) == Some(from)).collect();
        Out::O(vec![
            ("entries", Out::A(theirs.iter().map(|e| row(e, e.role.family(e.literal))).collect())),
            ("literals", Out::A(theirs.iter().map(|e| Out::S(e.literal.to_string())).collect())),
        ])
    };
    let pairs = PAIRS.iter().map(|(l, roles)| Out::O(vec![("literal", Out::S(l.to_string())), ("roles", Out::A(roles.iter().map(|r| Out::S(r.family(l).to_string())).collect()))])).collect();
    let mut b = crate::json::write(&Out::O(vec![
        ("schema", Out::S("chelek-family-literals/1".to_string())),
        ("family", Out::S(crate::FAMILY.to_string())),
        ("says", Out::S("CHELEK's family literal register, generated from crates/chelek-literals/src/registry.rs (the one place it lives); entries are this family's own, foreign.zikaron and foreign.eravon are literals of those families CHELEK reads and never claims.".to_string())),
        ("roles", Out::A(ROLES.iter().map(|r| Out::S(r.to_string())).collect())),
        ("entries", Out::A(entries)),
        ("pairs", Out::A(pairs)),
        ("foreign", Out::O(vec![(lit::VENUE_TAGS[0], lent(lit::VENUE_TAGS[0])), ("zikaron", lent("zikaron"))])),
    ]));
    b.push(b'\n');
    b
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn registry_passes_its_own_three_questions() {
        assert_eq!(self_check(), Ok(()));
    }

    #[test]
    fn every_role_of_the_closed_set_is_used() {
        for r in Role::ALL {
            assert!(ENTRIES.iter().any(|x| x.role == r), "a role with no literal: {}", r.name());
        }
    }

    #[test]
    fn each_closed_list_is_registered_whole() {
        let n = |r: Role| ENTRIES.iter().filter(|x| x.role == r).count();
        assert_eq!(n(Role::DocumentVersion), lit::DOCUMENT_VERSIONS.len());
        assert_eq!(n(Role::TypedDataType), lit::TYPE_STRINGS.len());
        assert_eq!(n(Role::DeploySalt), lit::DEPLOY_SALTS.len());
        assert_eq!(n(Role::StructuralCall), lit::STRUCTURAL.len());
        assert_eq!(n(Role::CompanyView), lit::COMPANY_VIEWS.len());
        assert_eq!(n(Role::BookNote), lit::BOOK_NOTE.len());
        assert_eq!(n(Role::OriginalKind), lit::ORIGINAL_KINDS.len());
        assert_eq!(n(Role::AgreedLine), lit::AGREED_LINES.len());
        assert_eq!(n(Role::RoomHead), lit::ROOM_HEADS.len());
        assert_eq!(n(Role::ConsentRole), lit::CONSENT_ROLES.len());
        assert_eq!(n(Role::LocalDataKind), lit::LOCAL_DATA_KINDS.len());
        assert_eq!(n(Role::NameKind), lit::NAME_KINDS.len());
        assert_eq!((n(Role::VenueWord), n(Role::ZikaronSeam)), (14, 5), "what is read from the two other families");
        assert_eq!(ENTRIES.len(), 180);
    }
}
