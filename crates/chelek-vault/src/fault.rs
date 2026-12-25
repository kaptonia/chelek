#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Known {
    FontMissing,
    FileMissing,
    Denied,
    NotAFolder,
    KeychainMissing,
    Entropy,
    KeyMalformed,
    SignFailed,
    KeystoreParams,
    KeystoreShape,
    BadPassword,
    NoHomeDir,
    SettingsShape,
    AddressShape,
    AddressMismatch,
    Occupied,
    CopyMismatch,
    Landing,
    ReadOnly,
    Locked,
    LockedOut,
    PinWrong,
    PinShape,
    PinSet,
    KeyboxMissing,
    KeyboxShape,
    KeyboxSlot,
    KeyboxNotEmpty,
    KeyboxLocked,
    KdfBelowFloor,
    MachineShape,
    InsufficientFunds,
    NonceUsed,
    AlreadyPending,
    NotIncluded,
    Underpriced,
    GasTooLow,
    ContractRefused,
    RateLimited,
    MethodMissing,
    NodeAuth,
    ServiceUnserved,
    ServiceKeyMissing,
    WrongChain,
    NodeRefused,
    NodeTls,
    ProxyUnreachable,
    ProxyCredentialsMissing,
    ProxyCredentialsRefused,
    NodeTimeout,
    AnswerTooLong,
    AnswerNotJson,
    SeatUnseated,
    BackupNotLanded,
    RecoveryNoMatch,
    PathRelative,
    NoEndpoint,
    Unreachable,
    Disagree,
    ChainShape,
    RestorePartial,
    CannotLay,
    NotAHome,
    NoHome,
    KeyNotStored,
    Broken,
    GasRefused,
    ScanRefused,
    FieldMissing,
    WorkerPanicked,
    OutcomeLost,
    IdentityExists,
    IdentityHereAs,
    IdentityNameTaken,
    NoIdentity,
    PhraseWords,
    PhraseInvalid,
    PhraseConfirm,
    NoWords,
    DeleteUnbacked,
    PasswordsDiffer,
    PasswordShort,
    PasswordLong,
    IdentitiesShape,
    TraceFull,
    LocalSeal,
    RecoveryNotPrimary,
    PrimaryDelete,
    PrimaryNoKeyFile,
    PrimaryAlready,
    BackupPassword,
    BackupNotOurs,
    BackupTooNew,
    BackupShape,
    Rekeying,
    HomeUnreachable,
    BusyForRekey,
    DialogUnavailable,
    LocalSetAside,
    NetworkListed,
    InsideHome,
    DoorShut,
    DoorUnread,
    InFlight,
    CliPathTaken,
    CliPathCancelled,
    CliPathNotAllowed,
    CliPathUnsupported,
    CredentialExpired,
    CredentialMissing,
    CredentialShape,
    MachineHeld,
    CliAloneOn,
    CliAnchorGrey,
    CliAloneDropped,
    ChainTransport,
    ChainEndpoint,
    ChainExecution,
    ChainDisagree,
    ChainWrong,
    ChainUsage,
    ChainUnread,
    ChainEcho,
    VIo,
    VMissing,
    VExists,
    VState,
    VPrecheck,
    VDown,
    VNotYet,
    VReverted,
    VUnconfirmed,
    VArg,
    VOnDesktop,
    VSentVoid,
    A3Form,
    A1Form,
    A1Abi,
    A1Codehash,
    StoreRoot,
    StoreName,
    StoreKind,
    StoreVersion,
    StoreForm,
    StoreMissing,
    StoreExists,
    StoreIo,
    StoreLocked,
    StoreArchive,
    StoreMirror,
    StoreTime,
    StoreCap,
    StoreNoKey,
    StoreSealed,
    StoreUnread,
    StoreStale,
    StoreOtherMachine,
    StoreMachine,
    VaultRule,
    VaultPasscode,
    VaultDead,
    VaultLocked,
    VaultMnemonic,
    VaultSealed,
    VaultForm,
    VaultKdfBound,
    VaultPath,
    VaultIo,
    VaultKeyfileBroken,
    VaultExists,
    VaultNoIdentity,
    VaultAddress,
    VaultNotBackup,
    VaultBackupPassword,
    VaultBackupVersion,
    VaultKeystoreParams,
    VaultPasswordLong,
    VaultBackupNotLanded,
    VaultKdfFloor,
    VaultBackupShape,
    FundsNothing,
    FundsShort,
    ChainNoEndpoint,
    StandardNoCode,
    P7Amount,
    P7Decimals,
    P7Keep,
    P7Over,
    P7Receipt,
    P7Stale,
    ReadsUnkept,
    CredentialPassMissing,
    CredentialPassUnknown,
    CredentialNote,
    CredentialFull,
    CredentialRowGone,
    CredentialReclaimed,
    ChainNotAdded,
    NotInList,
    TestModeFixed,
    ChainKept,
    ContractCheck,
    CliQueueOnly,
}

impl Known {
    pub fn of_str(code: &str) -> Option<Known> {
        Known::ALL.iter().copied().find(|k| k.as_str() == code)
    }

    pub const NETWORK: [Known; 23] = [
        Known::Unreachable,
        Known::NoEndpoint,
        Known::Disagree,
        Known::ScanRefused,
        Known::ChainShape,
        Known::NodeTls,
        Known::ProxyUnreachable,
        Known::ProxyCredentialsMissing,
        Known::ProxyCredentialsRefused,
        Known::NodeTimeout,
        Known::AnswerTooLong,
        Known::AnswerNotJson,
        Known::RateLimited,
        Known::MethodMissing,
        Known::NodeAuth,
        Known::ServiceUnserved,
        Known::ServiceKeyMissing,
        Known::WrongChain,
        Known::NodeRefused,
        Known::ChainTransport,
        Known::ChainEndpoint,
        Known::ChainDisagree,
        Known::ChainUnread,
    ];

    pub fn unanswered(self) -> bool {
        Known::NETWORK.contains(&self)
    }

    pub const ALL: [Known; 203] = [
        Known::FontMissing,
        Known::FileMissing,
        Known::Denied,
        Known::NotAFolder,
        Known::KeychainMissing,
        Known::Entropy,
        Known::KeyMalformed,
        Known::SignFailed,
        Known::KeystoreParams,
        Known::KeystoreShape,
        Known::BadPassword,
        Known::NoHomeDir,
        Known::SettingsShape,
        Known::AddressShape,
        Known::AddressMismatch,
        Known::Occupied,
        Known::CopyMismatch,
        Known::Landing,
        Known::ReadOnly,
        Known::Locked,
        Known::LockedOut,
        Known::PinWrong,
        Known::PinShape,
        Known::PinSet,
        Known::KeyboxMissing,
        Known::KeyboxShape,
        Known::KeyboxSlot,
        Known::KeyboxNotEmpty,
        Known::KeyboxLocked,
        Known::KdfBelowFloor,
        Known::MachineShape,
        Known::InsufficientFunds,
        Known::NonceUsed,
        Known::AlreadyPending,
        Known::NotIncluded,
        Known::Underpriced,
        Known::GasTooLow,
        Known::ContractRefused,
        Known::RateLimited,
        Known::MethodMissing,
        Known::NodeAuth,
        Known::ServiceUnserved,
        Known::ServiceKeyMissing,
        Known::WrongChain,
        Known::NodeRefused,
        Known::NodeTls,
        Known::ProxyUnreachable,
        Known::ProxyCredentialsMissing,
        Known::ProxyCredentialsRefused,
        Known::NodeTimeout,
        Known::AnswerTooLong,
        Known::AnswerNotJson,
        Known::SeatUnseated,
        Known::BackupNotLanded,
        Known::RecoveryNoMatch,
        Known::PathRelative,
        Known::NoEndpoint,
        Known::Unreachable,
        Known::Disagree,
        Known::ChainShape,
        Known::RestorePartial,
        Known::CannotLay,
        Known::NotAHome,
        Known::NoHome,
        Known::KeyNotStored,
        Known::Broken,
        Known::GasRefused,
        Known::ScanRefused,
        Known::FieldMissing,
        Known::WorkerPanicked,
        Known::OutcomeLost,
        Known::IdentityExists,
        Known::IdentityHereAs,
        Known::IdentityNameTaken,
        Known::NoIdentity,
        Known::PhraseWords,
        Known::PhraseInvalid,
        Known::PhraseConfirm,
        Known::NoWords,
        Known::DeleteUnbacked,
        Known::PasswordsDiffer,
        Known::PasswordShort,
        Known::PasswordLong,
        Known::IdentitiesShape,
        Known::TraceFull,
        Known::LocalSeal,
        Known::RecoveryNotPrimary,
        Known::PrimaryDelete,
        Known::PrimaryNoKeyFile,
        Known::PrimaryAlready,
        Known::BackupPassword,
        Known::BackupNotOurs,
        Known::BackupTooNew,
        Known::BackupShape,
        Known::Rekeying,
        Known::HomeUnreachable,
        Known::BusyForRekey,
        Known::DialogUnavailable,
        Known::LocalSetAside,
        Known::NetworkListed,
        Known::InsideHome,
        Known::DoorShut,
        Known::DoorUnread,
        Known::InFlight,
        Known::CliPathTaken,
        Known::CliPathCancelled,
        Known::CliPathNotAllowed,
        Known::CliPathUnsupported,
        Known::CredentialExpired,
        Known::CredentialMissing,
        Known::CredentialShape,
        Known::MachineHeld,
        Known::CliAloneOn,
        Known::CliAnchorGrey,
        Known::CliAloneDropped,
        Known::ChainTransport,
        Known::ChainEndpoint,
        Known::ChainExecution,
        Known::ChainDisagree,
        Known::ChainWrong,
        Known::ChainUsage,
        Known::ChainUnread,
        Known::ChainEcho,
        Known::VIo,
        Known::VMissing,
        Known::VExists,
        Known::VState,
        Known::VPrecheck,
        Known::VDown,
        Known::VNotYet,
        Known::VReverted,
        Known::VUnconfirmed,
        Known::VArg,
        Known::VOnDesktop,
        Known::VSentVoid,
        Known::A3Form,
        Known::A1Form,
        Known::A1Abi,
        Known::A1Codehash,
        Known::StoreRoot,
        Known::StoreName,
        Known::StoreKind,
        Known::StoreVersion,
        Known::StoreForm,
        Known::StoreMissing,
        Known::StoreExists,
        Known::StoreIo,
        Known::StoreLocked,
        Known::StoreArchive,
        Known::StoreMirror,
        Known::StoreTime,
        Known::StoreCap,
        Known::StoreNoKey,
        Known::StoreSealed,
        Known::StoreUnread,
        Known::StoreStale,
        Known::StoreOtherMachine,
        Known::StoreMachine,
        Known::VaultRule,
        Known::VaultPasscode,
        Known::VaultDead,
        Known::VaultLocked,
        Known::VaultMnemonic,
        Known::VaultSealed,
        Known::VaultForm,
        Known::VaultKdfBound,
        Known::VaultPath,
        Known::VaultIo,
        Known::VaultKeyfileBroken,
        Known::VaultExists,
        Known::VaultNoIdentity,
        Known::VaultAddress,
        Known::VaultNotBackup,
        Known::VaultBackupPassword,
        Known::VaultBackupVersion,
        Known::VaultKeystoreParams,
        Known::VaultPasswordLong,
        Known::VaultBackupNotLanded,
        Known::VaultKdfFloor,
        Known::VaultBackupShape,
        Known::FundsNothing,
        Known::FundsShort,
        Known::ChainNoEndpoint,
        Known::StandardNoCode,
        Known::P7Amount,
        Known::P7Decimals,
        Known::P7Keep,
        Known::P7Over,
        Known::P7Receipt,
        Known::P7Stale,
        Known::ReadsUnkept,
        Known::CredentialPassMissing,
        Known::CredentialPassUnknown,
        Known::CredentialNote,
        Known::CredentialFull,
        Known::CredentialRowGone,
        Known::CredentialReclaimed,
        Known::ChainNotAdded,
        Known::NotInList,
        Known::TestModeFixed,
        Known::ChainKept,
        Known::ContractCheck,
        Known::CliQueueOnly,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Known::FontMissing => "FONT_MISSING",
            Known::FileMissing => "E_APP_FILE_MISSING",
            Known::Denied => "E_APP_DENIED",
            Known::NotAFolder => "NOT_A_FOLDER",
            Known::KeychainMissing => "KEYCHAIN_MISSING",
            Known::Entropy => "ENTROPY",
            Known::KeyMalformed => "KEY_MALFORMED",
            Known::SignFailed => "SIGN_FAILED",
            Known::KeystoreParams => "KEYSTORE_PARAMS",
            Known::KeystoreShape => "KEYSTORE_SHAPE",
            Known::BadPassword => "BAD_PASSWORD",
            Known::NoHomeDir => "NO_HOME_DIR",
            Known::SettingsShape => "SETTINGS_SHAPE",
            Known::AddressShape => "ADDRESS_SHAPE",
            Known::AddressMismatch => "ADDRESS_MISMATCH",
            Known::Occupied => "OCCUPIED",
            Known::CopyMismatch => "COPY_MISMATCH",
            Known::Landing => "LANDING",
            Known::ReadOnly => "READ_ONLY",
            Known::Locked => "LOCKED",
            Known::LockedOut => "LOCKED_OUT",
            Known::PinWrong => "PIN_WRONG",
            Known::PinShape => "PIN_SHAPE",
            Known::PinSet => "PIN_SET",
            Known::KeyboxMissing => "KEYBOX_MISSING",
            Known::KeyboxShape => "KEYBOX_SHAPE",
            Known::KeyboxSlot => "KEYBOX_SLOT",
            Known::KeyboxNotEmpty => "KEYBOX_NOT_EMPTY",
            Known::KeyboxLocked => "KEYBOX_LOCKED",
            Known::KdfBelowFloor => "KDF_BELOW_FLOOR",
            Known::MachineShape => "MACHINE_SHAPE",
            Known::InsufficientFunds => "INSUFFICIENT_FUNDS",
            Known::NonceUsed => "NONCE_USED",
            Known::AlreadyPending => "ALREADY_PENDING",
            Known::NotIncluded => "NOT_INCLUDED",
            Known::Underpriced => "UNDERPRICED",
            Known::GasTooLow => "GAS_TOO_LOW",
            Known::ContractRefused => "CONTRACT_REFUSED",
            Known::RateLimited => "RATE_LIMITED",
            Known::MethodMissing => "METHOD_MISSING",
            Known::NodeAuth => "NODE_AUTH",
            Known::ServiceUnserved => "SERVICE_UNSERVED",
            Known::ServiceKeyMissing => "SERVICE_KEY_MISSING",
            Known::WrongChain => "WRONG_CHAIN",
            Known::NodeRefused => "NODE_REFUSED",
            Known::NodeTls => "NODE_TLS",
            Known::ProxyUnreachable => "PROXY_UNREACHABLE",
            Known::ProxyCredentialsMissing => "PROXY_CREDENTIALS_MISSING",
            Known::ProxyCredentialsRefused => "PROXY_CREDENTIALS_REFUSED",
            Known::NodeTimeout => "NODE_TIMEOUT",
            Known::AnswerTooLong => "ANSWER_TOO_LONG",
            Known::AnswerNotJson => "ANSWER_NOT_JSON",
            Known::SeatUnseated => "SEAT_UNSEATED",
            Known::BackupNotLanded => "BACKUP_NOT_LANDED",
            Known::RecoveryNoMatch => "RECOVERY_NO_MATCH",
            Known::PathRelative => "PATH_RELATIVE",
            Known::NoEndpoint => "NO_ENDPOINT",
            Known::Unreachable => "UNREACHABLE",
            Known::Disagree => "DISAGREE",
            Known::ChainShape => "CHAIN_SHAPE",
            Known::RestorePartial => "RESTORE_PARTIAL",
            Known::CannotLay => "CANNOT_LAY",
            Known::NotAHome => "NOT_A_HOME",
            Known::NoHome => "NO_HOME",
            Known::KeyNotStored => "KEY_NOT_STORED",
            Known::Broken => "BROKEN",
            Known::GasRefused => "GAS_REFUSED",
            Known::ScanRefused => "SCAN_REFUSED",
            Known::FieldMissing => "FIELD_MISSING",
            Known::WorkerPanicked => "WORKER_PANICKED",
            Known::OutcomeLost => "OUTCOME_LOST",
            Known::IdentityExists => "IDENTITY_EXISTS",
            Known::IdentityHereAs => "IDENTITY_HERE_AS",
            Known::IdentityNameTaken => "IDENTITY_NAME_TAKEN",
            Known::NoIdentity => "NO_IDENTITY",
            Known::PhraseWords => "PHRASE_WORDS",
            Known::PhraseInvalid => "PHRASE_INVALID",
            Known::PhraseConfirm => "PHRASE_CONFIRM",
            Known::NoWords => "NO_WORDS",
            Known::DeleteUnbacked => "DELETE_UNBACKED",
            Known::PasswordsDiffer => "PASSWORDS_DIFFER",
            Known::PasswordShort => "PASSWORD_SHORT",
            Known::PasswordLong => "PASSWORD_LONG",
            Known::IdentitiesShape => "IDENTITIES_SHAPE",
            Known::TraceFull => "E_APP_TRACE_FULL",
            Known::LocalSeal => "LOCAL_SEAL",
            Known::RecoveryNotPrimary => "RECOVERY_NOT_PRIMARY",
            Known::PrimaryDelete => "PRIMARY_DELETE",
            Known::PrimaryNoKeyFile => "PRIMARY_NO_KEYFILE",
            Known::PrimaryAlready => "PRIMARY_ALREADY",
            Known::BackupPassword => "BACKUP_PASSWORD",
            Known::BackupNotOurs => "BACKUP_NOT_OURS",
            Known::BackupTooNew => "BACKUP_TOO_NEW",
            Known::BackupShape => "BACKUP_SHAPE",
            Known::Rekeying => "REKEYING",
            Known::HomeUnreachable => "HOME_UNREACHABLE",
            Known::BusyForRekey => "BUSY_FOR_REKEY",
            Known::DialogUnavailable => "DIALOG_UNAVAILABLE",
            Known::LocalSetAside => "LOCAL_SET_ASIDE",
            Known::NetworkListed => "NETWORK_LISTED",
            Known::InsideHome => "INSIDE_HOME",
            Known::DoorShut => "DOOR_SHUT",
            Known::DoorUnread => "DOOR_UNREAD",
            Known::InFlight => "IN_FLIGHT",
            Known::CliPathTaken => "E_CLI_PATH_TAKEN",
            Known::CliPathCancelled => "E_CLI_PATH_CANCELLED",
            Known::CliPathNotAllowed => "E_CLI_PATH_NOT_ALLOWED",
            Known::CliPathUnsupported => "E_CLI_PATH_UNSUPPORTED",
            Known::CredentialExpired => "CREDENTIAL_EXPIRED",
            Known::CredentialMissing => "CREDENTIAL_MISSING",
            Known::CredentialShape => "CREDENTIAL_SHAPE",
            Known::MachineHeld => "MACHINE_HELD",
            Known::CliAloneOn => "CLI_ALONE_ON",
            Known::CliAnchorGrey => "E_APP_CLI_ANCHOR_GREY",
            Known::CliAloneDropped => "CLI_ALONE_DROPPED",
            Known::ChainTransport => "E_CHAIN_TRANSPORT",
            Known::ChainEndpoint => "E_CHAIN_ENDPOINT",
            Known::ChainExecution => "E_CHAIN_EXECUTION",
            Known::ChainDisagree => "E_CHAIN_DISAGREE",
            Known::ChainWrong => "E_CHAIN_WRONG",
            Known::ChainUsage => "E_CHAIN_USAGE",
            Known::ChainUnread => "E_CHAIN_UNREAD",
            Known::ChainEcho => "E_CHAIN_ECHO",
            Known::VIo => "E_V_IO",
            Known::VMissing => "E_V_MISSING",
            Known::VExists => "E_V_EXISTS",
            Known::VState => "E_V_STATE",
            Known::VPrecheck => "E_V_PRECHECK",
            Known::VDown => "E_V_DOWN",
            Known::VNotYet => "E_V_NOT_YET",
            Known::VReverted => "E_V_REVERTED",
            Known::VUnconfirmed => "E_V_UNCONFIRMED",
            Known::VArg => "E_V_ARG",
            Known::VOnDesktop => "E_V_ON_DESKTOP",
            Known::VSentVoid => "E_V_SENT_VOID",
            Known::A3Form => "E_A3_FORM",
            Known::A1Form => "E_A1_FORM",
            Known::A1Abi => "E_A1_ABI",
            Known::A1Codehash => "E_A1_CODEHASH",
            Known::StoreRoot => "E_STORE_ROOT",
            Known::StoreName => "E_STORE_NAME",
            Known::StoreKind => "E_STORE_KIND",
            Known::StoreVersion => "E_STORE_VERSION",
            Known::StoreForm => "E_STORE_FORM",
            Known::StoreMissing => "E_STORE_MISSING",
            Known::StoreExists => "E_STORE_EXISTS",
            Known::StoreIo => "E_STORE_IO",
            Known::StoreLocked => "E_STORE_LOCKED",
            Known::StoreArchive => "E_STORE_ARCHIVE",
            Known::StoreMirror => "E_STORE_MIRROR",
            Known::StoreTime => "E_STORE_TIME",
            Known::StoreCap => "E_STORE_CAP",
            Known::StoreNoKey => "E_STORE_NO_KEY",
            Known::StoreSealed => "E_STORE_SEALED",
            Known::StoreUnread => "E_STORE_UNREAD",
            Known::StoreStale => "E_STORE_STALE",
            Known::StoreOtherMachine => "E_STORE_OTHER_MACHINE",
            Known::StoreMachine => "E_STORE_MACHINE",
            Known::VaultRule => "E_VAULT_RULE",
            Known::VaultPasscode => "E_VAULT_PASSCODE",
            Known::VaultDead => "E_VAULT_DEAD",
            Known::VaultLocked => "E_VAULT_LOCKED",
            Known::VaultMnemonic => "E_VAULT_MNEMONIC",
            Known::VaultSealed => "E_VAULT_SEALED",
            Known::VaultForm => "E_VAULT_FORM",
            Known::VaultKdfBound => "E_VAULT_KDF_BOUND",
            Known::VaultPath => "E_VAULT_PATH",
            Known::VaultIo => "E_VAULT_IO",
            Known::VaultKeyfileBroken => "E_VAULT_KEYFILE_BROKEN",
            Known::VaultExists => "E_VAULT_EXISTS",
            Known::VaultNoIdentity => "E_VAULT_NO_IDENTITY",
            Known::VaultAddress => "E_VAULT_ADDRESS",
            Known::VaultNotBackup => "E_VAULT_NOT_BACKUP",
            Known::VaultBackupPassword => "E_VAULT_BACKUP_PASSWORD",
            Known::VaultBackupVersion => "E_VAULT_BACKUP_VERSION",
            Known::VaultKeystoreParams => "E_VAULT_KEYSTORE_PARAMS",
            Known::VaultPasswordLong => "E_VAULT_PASSWORD_LONG",
            Known::VaultBackupNotLanded => "E_VAULT_BACKUP_NOT_LANDED",
            Known::VaultKdfFloor => "E_VAULT_KDF_FLOOR",
            Known::VaultBackupShape => "E_VAULT_BACKUP_SHAPE",
            Known::FundsNothing => "E_FUNDS_NOTHING",
            Known::FundsShort => "E_FUNDS_SHORT",
            Known::ChainNoEndpoint => "E_NO_ENDPOINT",
            Known::StandardNoCode => "E_CONTRACT_CHECK",
            Known::P7Amount => "E_P7_AMOUNT",
            Known::P7Decimals => "E_P7_DECIMALS",
            Known::P7Keep => "E_P7_KEEP",
            Known::P7Over => "E_P7_OVER",
            Known::P7Receipt => "E_P7_RECEIPT",
            Known::P7Stale => "E_P7_STALE",
            Known::ReadsUnkept => "READS_UNKEPT",
            Known::CredentialPassMissing => "CREDENTIAL_PASS_MISSING",
            Known::CredentialPassUnknown => "CREDENTIAL_PASS_UNKNOWN",
            Known::CredentialNote => "CREDENTIAL_NOTE",
            Known::CredentialFull => "CREDENTIAL_FULL",
            Known::CredentialRowGone => "CREDENTIAL_ROW_GONE",
            Known::CredentialReclaimed => "CREDENTIAL_RECLAIMED",
            Known::ChainNotAdded => "CHAIN_NOT_ADDED",
            Known::NotInList => "NOT_IN_LIST",
            Known::TestModeFixed => "TEST_MODE_FIXED",
            Known::ChainKept => "CHAIN_KEPT",
            Known::ContractCheck => "CONTRACT_CHECK",
            Known::CliQueueOnly => "CLI_QUEUE_ONLY",
        }
    }
}

impl Known {
    pub fn what(self) -> crate::lang::Key {
        use crate::lang::Key as L;
        match self {
            Known::FontMissing => L::FaultWhatFontMissing,
            Known::FileMissing => L::ErrEAPPFILEMISSINGNext,
            Known::Denied => L::ErrEAPPDENIEDNext,
            Known::NotAFolder => L::FaultWhatNotAFolder,
            Known::KeychainMissing => L::FaultWhatKeychainMissing,
            Known::Entropy => L::FaultWhatEntropy,
            Known::KeyMalformed => L::FaultWhatKeyMalformed,
            Known::SignFailed => L::FaultWhatSignFailed,
            Known::KeystoreParams => L::FaultWhatKeystoreParams,
            Known::KeystoreShape => L::FaultWhatKeystoreShape,
            Known::BadPassword => L::FaultWhatBadPassword,
            Known::NoHomeDir => L::FaultWhatNoHomeDir,
            Known::SettingsShape => L::FaultWhatSettingsShape,
            Known::AddressShape => L::FaultWhatAddressShape,
            Known::AddressMismatch => L::FaultWhatAddressMismatch,
            Known::Occupied => L::FaultWhatOccupied,
            Known::CopyMismatch => L::FaultWhatCopyMismatch,
            Known::Landing => L::FaultWhatLanding,
            Known::ReadOnly => L::FaultWhatReadOnly,
            Known::Locked => L::FaultWhatLocked,
            Known::LockedOut => L::FaultWhatLockedOut,
            Known::PinWrong => L::FaultWhatPinWrong,
            Known::PinShape => L::FaultWhatPinShape,
            Known::PinSet => L::FaultWhatPinSet,
            Known::KeyboxMissing => L::FaultWhatKeyboxMissing,
            Known::KeyboxShape => L::FaultWhatKeyboxShape,
            Known::KeyboxSlot => L::FaultWhatKeyboxSlot,
            Known::KeyboxNotEmpty => L::FaultWhatKeyboxNotEmpty,
            Known::KeyboxLocked => L::FaultWhatKeyboxLocked,
            Known::KdfBelowFloor => L::FaultWhatKdfBelowFloor,
            Known::MachineShape => L::FaultWhatMachineShape,
            Known::InsufficientFunds => L::FaultWhatInsufficientFunds,
            Known::NonceUsed => L::FaultWhatNonceUsed,
            Known::AlreadyPending => L::FaultWhatAlreadyPending,
            Known::NotIncluded => L::FaultWhatNotIncluded,
            Known::Underpriced => L::FaultWhatUnderpriced,
            Known::GasTooLow => L::FaultWhatGasTooLow,
            Known::ContractRefused => L::FaultWhatContractRefused,
            Known::RateLimited => L::FaultWhatRateLimited,
            Known::MethodMissing => L::FaultWhatMethodMissing,
            Known::NodeAuth => L::FaultWhatNodeAuth,
            Known::ServiceUnserved => L::FaultWhatServiceUnserved,
            Known::ServiceKeyMissing => L::FaultWhatServiceKeyMissing,
            Known::WrongChain => L::FaultWhatWrongChain,
            Known::NodeRefused => L::FaultWhatNodeRefused,
            Known::NodeTls => L::FaultWhatNodeTls,
            Known::ProxyUnreachable => L::FaultWhatProxyUnreachable,
            Known::ProxyCredentialsMissing => L::FaultWhatProxyCredentialsMissing,
            Known::ProxyCredentialsRefused => L::FaultWhatProxyCredentialsRefused,
            Known::NodeTimeout => L::FaultWhatNodeTimeout,
            Known::AnswerTooLong => L::FaultWhatAnswerTooLong,
            Known::AnswerNotJson => L::FaultWhatAnswerNotJson,
            Known::SeatUnseated => L::FaultWhatSeatUnseated,
            Known::BackupNotLanded => L::FaultWhatBackupNotLanded,
            Known::RecoveryNoMatch => L::FaultWhatRecoveryNoMatch,
            Known::PathRelative => L::FaultWhatPathRelative,
            Known::NoEndpoint => L::FaultWhatNoEndpoint,
            Known::Unreachable => L::FaultWhatUnreachable,
            Known::Disagree => L::FaultWhatDisagree,
            Known::ChainShape => L::FaultWhatChainShape,
            Known::RestorePartial => L::FaultWhatRestorePartial,
            Known::CannotLay => L::FaultWhatCannotLay,
            Known::NotAHome => L::FaultWhatNotAHome,
            Known::NoHome => L::FaultWhatNoHome,
            Known::KeyNotStored => L::FaultWhatKeyNotStored,
            Known::Broken => L::FaultWhatBroken,
            Known::GasRefused => L::FaultWhatGasRefused,
            Known::ScanRefused => L::FaultWhatScanRefused,
            Known::FieldMissing => L::FaultWhatFieldMissing,
            Known::WorkerPanicked => L::FaultWhatWorkerPanicked,
            Known::OutcomeLost => L::FaultWhatOutcomeLost,
            Known::IdentityExists => L::FaultWhatIdentityExists,
            Known::IdentityHereAs => L::FaultWhatIdentityHereAs,
            Known::IdentityNameTaken => L::FaultWhatIdentityNameTaken,
            Known::NoIdentity => L::FaultWhatNoIdentity,
            Known::PhraseWords => L::FaultWhatPhraseWords,
            Known::PhraseInvalid => L::FaultWhatPhraseInvalid,
            Known::PhraseConfirm => L::FaultWhatPhraseConfirm,
            Known::NoWords => L::FaultWhatNoWords,
            Known::DeleteUnbacked => L::FaultWhatDeleteUnbacked,
            Known::PasswordsDiffer => L::FaultWhatPasswordsDiffer,
            Known::PasswordShort => L::FaultWhatPasswordShort,
            Known::PasswordLong => L::FaultWhatPasswordLong,
            Known::IdentitiesShape => L::FaultWhatIdentitiesShape,
            Known::TraceFull => L::ErrEAPPTRACEFULLNext,
            Known::LocalSeal => L::FaultWhatLocalSeal,
            Known::RecoveryNotPrimary => L::FaultWhatRecoveryNotPrimary,
            Known::PrimaryDelete => L::FaultWhatPrimaryDelete,
            Known::PrimaryNoKeyFile => L::FaultWhatPrimaryNoKeyFile,
            Known::PrimaryAlready => L::FaultWhatPrimaryAlready,
            Known::BackupPassword => L::FaultWhatBackupPassword,
            Known::BackupNotOurs => L::FaultWhatBackupNotOurs,
            Known::BackupTooNew => L::FaultWhatBackupTooNew,
            Known::BackupShape => L::FaultWhatBackupShape,
            Known::Rekeying => L::FaultWhatRekeying,
            Known::HomeUnreachable => L::FaultWhatHomeUnreachable,
            Known::BusyForRekey => L::FaultWhatBusyForRekey,
            Known::DialogUnavailable => L::FaultWhatDialogUnavailable,
            Known::LocalSetAside => L::FaultWhatLocalSetAside,
            Known::NetworkListed => L::FaultWhatNetworkListed,
            Known::InsideHome => L::FaultWhatInsideHome,
            Known::DoorShut => L::FaultWhatDoorShut,
            Known::DoorUnread => L::FaultWhatDoorUnread,
            Known::InFlight => L::FaultWhatInFlight,
            Known::CliPathTaken => L::ErrECLIPATHTAKENNext,
            Known::CliPathCancelled => L::ErrECLIPATHCANCELLEDNext,
            Known::CliPathNotAllowed => L::ErrECLIPATHNOTALLOWEDNext,
            Known::CliPathUnsupported => L::ErrECLIPATHUNSUPPORTEDNext,
            Known::CredentialExpired => L::FaultWhatCredentialExpired,
            Known::CredentialMissing => L::FaultWhatCredentialMissing,
            Known::CredentialShape => L::FaultWhatCredentialShape,
            Known::MachineHeld => L::FaultWhatMachineHeld,
            Known::CliAloneOn => L::SetCliDesktopGrey,
            Known::CliAnchorGrey => L::SetCliAnchorGrey,
            Known::CliAloneDropped => L::FaultWhatCliAloneDropped,
            Known::ChainTransport => L::ErrECHAINTRANSPORTNext,
            Known::ChainEndpoint => L::ErrEA1ABINext,
            Known::ChainExecution => L::ErrECHAINEXECUTIONNext,
            Known::ChainDisagree => L::ErrECHAINDISAGREENext,
            Known::ChainWrong => L::ErrECHAINWRONGNext,
            Known::ChainUsage => L::ErrECHAINUSAGENext,
            Known::ChainUnread => L::ErrECHAINUNREADNext,
            Known::ChainEcho => L::ErrECHAINECHONext,
            Known::VIo => L::ErrEVIONext,
            Known::VMissing => L::ErrEVMISSINGNext,
            Known::VExists => L::ErrEVEXISTSNext,
            Known::VState => L::ErrEVSTATENext,
            Known::VPrecheck => L::ErrEVPRECHECKNext,
            Known::VDown => L::ErrECHAINEXECUTIONNext,
            Known::VNotYet => L::ErrEVNOTYETNext,
            Known::VReverted => L::ErrEVREVERTEDNext,
            Known::VUnconfirmed => L::ErrEVUNCONFIRMEDNext,
            Known::VArg => L::ErrEVARGNext,
            Known::VOnDesktop => L::ErrEVONDESKTOPNext,
            Known::VSentVoid => L::ErrEVSENTVOIDNext,
            Known::A3Form => L::ErrEA3FORMNext,
            Known::A1Form => L::ErrEVARGNext,
            Known::A1Abi => L::ErrEA1ABINext,
            Known::A1Codehash => L::ErrEA1CODEHASHNext,
            Known::StoreRoot => L::ErrESTOREROOTNext,
            Known::StoreName => L::ErrESTORENAMENext,
            Known::StoreKind => L::ErrESTOREKINDNext,
            Known::StoreVersion => L::ErrESTOREVERSIONNext,
            Known::StoreForm => L::ErrESTOREKINDNext,
            Known::StoreMissing => L::ErrEVMISSINGNext,
            Known::StoreExists => L::ErrESTOREEXISTSNext,
            Known::StoreIo => L::ErrESTOREIONext,
            Known::StoreLocked => L::ErrESTORELOCKEDNext,
            Known::StoreArchive => L::ErrESTOREARCHIVENext,
            Known::StoreMirror => L::ErrESTOREMIRRORNext,
            Known::StoreTime => L::ErrESTORETIMENext,
            Known::StoreCap => L::ErrESTORECAPNext,
            Known::StoreNoKey => L::ErrEVAULTLOCKEDNext,
            Known::StoreSealed => L::ErrESTOREKINDNext,
            Known::StoreUnread => L::ErrESTOREUNREADNext,
            Known::StoreStale => L::ErrESTORESTALENext,
            Known::StoreOtherMachine => L::ErrESTOREOTHERMACHINENext,
            Known::StoreMachine => L::ErrESTOREMACHINENext,
            Known::VaultRule => L::ErrEVAULTRULENext,
            Known::VaultPasscode => L::ErrESTORESTALENext,
            Known::VaultDead => L::ErrEVAULTDEADNext,
            Known::VaultLocked => L::ErrEVAULTLOCKEDNext,
            Known::VaultMnemonic => L::ErrEVAULTMNEMONICNext,
            Known::VaultSealed => L::ErrEVAULTSEALEDNext,
            Known::VaultForm => L::ErrESTOREKINDNext,
            Known::VaultKdfBound => L::ErrEVAULTKDFBOUNDNext,
            Known::VaultPath => L::ErrEVAULTPATHNext,
            Known::VaultIo => L::ErrESTOREIONext,
            Known::VaultKeyfileBroken => L::ErrEVAULTKEYFILEBROKENNext,
            Known::VaultExists => L::ErrECANDSEXISTSNext,
            Known::VaultNoIdentity => L::ErrEVAULTNOIDENTITYNext,
            Known::VaultAddress => L::ErrEVAULTADDRESSNext,
            Known::VaultNotBackup => L::ErrEVAULTNOTBACKUPNext,
            Known::VaultBackupPassword => L::ErrEVAULTBACKUPPASSWORDNext,
            Known::VaultBackupVersion => L::ErrEVAULTBACKUPVERSIONNext,
            Known::VaultKeystoreParams => L::ErrEVAULTKEYFILEBROKENNext,
            Known::VaultPasswordLong => L::ErrEVAULTPASSWORDLONGNext,
            Known::VaultBackupNotLanded => L::ErrEVAULTBACKUPNOTLANDEDNext,
            Known::VaultKdfFloor => L::ErrEVAULTKDFBOUNDNext,
            Known::VaultBackupShape => L::ErrEVAULTBACKUPSHAPENext,
            Known::FundsNothing => L::FaultWhatFundsNothing,
            Known::FundsShort => L::FaultWhatFundsShort,
            Known::ChainNoEndpoint => L::ErrECHAINUSAGENext,
            Known::StandardNoCode => L::ErrER1FORMNext,
            Known::P7Amount => L::ErrEP7AMOUNTNext,
            Known::P7Decimals => L::ErrEP6NOPAYOUTNext,
            Known::P7Keep => L::ErrEP7KEEPNext,
            Known::P7Over => L::ErrEP7OVERNext,
            Known::P7Receipt => L::ErrEP7RECEIPTNext,
            Known::P7Stale => L::ErrESTORESTALENext,
            Known::ReadsUnkept => L::FaultWhatReadsUnkept,
            Known::CredentialPassMissing => L::FaultWhatCredentialPassMissing,
            Known::CredentialPassUnknown => L::FaultWhatCredentialPassUnknown,
            Known::CredentialNote => L::FaultWhatCredentialNote,
            Known::CredentialFull => L::FaultWhatCredentialFull,
            Known::CredentialRowGone => L::FaultWhatCredentialRowGone,
            Known::CredentialReclaimed => L::FaultWhatCredentialReclaimed,
            Known::ChainNotAdded => L::FaultWhatChainNotAdded,
            Known::NotInList => L::FaultWhatNotInList,
            Known::TestModeFixed => L::FaultWhatTestModeFixed,
            Known::ChainKept => L::FaultWhatChainKept,
            Known::ContractCheck => L::FaultWhatContractCheck,
            Known::CliQueueOnly => L::FaultWhatCliQueueOnly,
        }
    }

    pub fn next(self) -> Option<crate::lang::Key> {
        use crate::lang::Key as L;
        match self {
            Known::FontMissing => Some(L::FaultNextFontMissing),
            Known::ProxyUnreachable => Some(L::FaultNextProxyUnreachable),
            Known::ProxyCredentialsMissing => Some(L::FaultNextProxyCredentialsMissing),
            Known::ProxyCredentialsRefused => Some(L::FaultNextProxyCredentialsRefused),
            Known::FileMissing => Some(L::ErrEAPPFILEMISSINGNext),
            Known::Denied => Some(L::ErrEAPPDENIEDNext),
            Known::NotAFolder => Some(L::FaultNextNotAFolder),
            Known::KeychainMissing => Some(L::FaultNextKeychainMissing),
            Known::Entropy => Some(L::FaultNextEntropy),
            Known::KeyMalformed => Some(L::FaultNextKeyMalformed),
            Known::SignFailed => Some(L::FaultNextSignFailed),
            Known::KeystoreParams => Some(L::FaultNextKeystoreParams),
            Known::KeystoreShape => Some(L::FaultNextKeystoreShape),
            Known::BadPassword => Some(L::FaultNextBadPassword),
            Known::NoHomeDir => Some(L::FaultNextNoHomeDir),
            Known::SettingsShape => Some(L::FaultNextSettingsShape),
            Known::AddressShape => Some(L::FaultNextAddressShape),
            Known::AddressMismatch => Some(L::FaultNextAddressMismatch),
            Known::Occupied => Some(L::FaultNextOccupied),
            Known::CopyMismatch => Some(L::FaultNextCopyMismatch),
            Known::Landing => Some(L::FaultNextLanding),
            Known::ReadOnly => Some(L::FaultNextReadOnly),
            Known::Locked => Some(L::FaultNextLocked),
            Known::LockedOut => Some(L::FaultNextLockedOut),
            Known::PinWrong => Some(L::FaultNextPinWrong),
            Known::PinShape => Some(L::FaultNextPinShape),
            Known::PinSet => Some(L::FaultNextPinSet),
            Known::KeyboxMissing => Some(L::FaultNextKeyboxMissing),
            Known::KeyboxShape => Some(L::FaultNextKeyboxShape),
            Known::KeyboxSlot => Some(L::FaultNextKeyboxSlot),
            Known::KeyboxNotEmpty => Some(L::FaultNextKeyboxNotEmpty),
            Known::KeyboxLocked => Some(L::FaultNextKeyboxLocked),
            Known::KdfBelowFloor => Some(L::FaultNextKdfBelowFloor),
            Known::MachineShape => Some(L::FaultNextMachineShape),
            Known::InsufficientFunds => Some(L::FaultNextInsufficientFunds),
            Known::NonceUsed => Some(L::FaultNextNonceUsed),
            Known::AlreadyPending => Some(L::FaultNextAlreadyPending),
            Known::NotIncluded => Some(L::FaultNextNotIncluded),
            Known::Underpriced => Some(L::FaultNextUnderpriced),
            Known::GasTooLow => Some(L::FaultNextGasTooLow),
            Known::ContractRefused => Some(L::FaultNextContractRefused),
            Known::RateLimited => Some(L::FaultNextRateLimited),
            Known::MethodMissing => Some(L::FaultNextMethodMissing),
            Known::NodeAuth => Some(L::FaultNextNodeAuth),
            Known::ServiceUnserved => Some(L::FaultNextServiceUnserved),
            Known::ServiceKeyMissing => Some(L::FaultNextServiceKeyMissing),
            Known::WrongChain => Some(L::FaultNextWrongChain),
            Known::NodeRefused => Some(L::FaultNextNodeRefused),
            Known::NodeTls => Some(L::FaultNextNodeTls),
            Known::NodeTimeout => Some(L::FaultNextNodeTimeout),
            Known::AnswerTooLong => Some(L::FaultNextAnswerTooLong),
            Known::AnswerNotJson => Some(L::FaultNextAnswerNotJson),
            Known::SeatUnseated => Some(L::FaultNextSeatUnseated),
            Known::BackupNotLanded => Some(L::FaultNextBackupNotLanded),
            Known::RecoveryNoMatch => Some(L::FaultNextRecoveryNoMatch),
            Known::PathRelative => Some(L::FaultNextPathRelative),
            Known::NoEndpoint => Some(L::FaultNextNoEndpoint),
            Known::Unreachable => Some(L::FaultNextUnreachable),
            Known::Disagree => Some(L::FaultNextDisagree),
            Known::ChainShape => Some(L::FaultNextChainShape),
            Known::RestorePartial => Some(L::FaultNextRestorePartial),
            Known::CannotLay => Some(L::FaultNextCannotLay),
            Known::NotAHome => Some(L::FaultNextNotAHome),
            Known::NoHome => Some(L::FaultNextNoHome),
            Known::KeyNotStored => Some(L::FaultNextKeyNotStored),
            Known::Broken => Some(L::FaultNextBroken),
            Known::GasRefused => Some(L::FaultNextGasRefused),
            Known::ScanRefused => Some(L::FaultNextScanRefused),
            Known::FieldMissing => Some(L::FaultNextFieldMissing),
            Known::WorkerPanicked => Some(L::FaultNextWorkerPanicked),
            Known::OutcomeLost => Some(L::FaultNextOutcomeLost),
            Known::IdentityExists => Some(L::FaultNextIdentityExists),
            Known::IdentityHereAs => Some(L::FaultNextIdentityHereAs),
            Known::IdentityNameTaken => Some(L::FaultNextIdentityNameTaken),
            Known::NoIdentity => Some(L::FaultNextNoIdentity),
            Known::PhraseWords => Some(L::FaultNextPhraseWords),
            Known::PhraseInvalid => Some(L::FaultNextPhraseInvalid),
            Known::PhraseConfirm => Some(L::FaultNextPhraseConfirm),
            Known::NoWords => Some(L::FaultNextNoWords),
            Known::DeleteUnbacked => Some(L::FaultNextDeleteUnbacked),
            Known::PasswordsDiffer => Some(L::FaultNextPasswordsDiffer),
            Known::PasswordShort => Some(L::FaultNextPasswordShort),
            Known::PasswordLong => Some(L::FaultNextPasswordLong),
            Known::IdentitiesShape => Some(L::FaultNextIdentitiesShape),
            Known::TraceFull => Some(L::ErrEAPPTRACEFULLNext),
            Known::LocalSeal => Some(L::FaultNextLocalSeal),
            Known::RecoveryNotPrimary => Some(L::FaultNextRecoveryNotPrimary),
            Known::PrimaryDelete => Some(L::FaultNextPrimaryDelete),
            Known::PrimaryNoKeyFile => Some(L::FaultNextPrimaryNoKeyFile),
            Known::PrimaryAlready => Some(L::FaultNextPrimaryAlready),
            Known::BackupPassword => Some(L::FaultNextBackupPassword),
            Known::BackupNotOurs => Some(L::FaultNextBackupNotOurs),
            Known::BackupTooNew => Some(L::FaultNextBackupTooNew),
            Known::BackupShape => Some(L::FaultNextBackupShape),
            Known::Rekeying => Some(L::FaultNextRekeying),
            Known::HomeUnreachable => Some(L::FaultNextHomeUnreachable),
            Known::BusyForRekey => Some(L::FaultNextBusyForRekey),
            Known::DialogUnavailable => Some(L::FaultNextDialogUnavailable),
            Known::LocalSetAside => Some(L::FaultNextLocalSetAside),
            Known::NetworkListed => Some(L::FaultNextNetworkListed),
            Known::InsideHome => Some(L::FaultNextInsideHome),
            Known::DoorShut => Some(L::FaultNextDoorShut),
            Known::DoorUnread => Some(L::FaultNextDoorUnread),
            Known::InFlight => Some(L::FaultNextInFlight),
            Known::CliPathTaken => Some(L::ErrECLIPATHTAKENNext),
            Known::CliPathCancelled => Some(L::ErrECLIPATHCANCELLEDNext),
            Known::CliPathNotAllowed => Some(L::ErrECLIPATHNOTALLOWEDNext),
            Known::CliPathUnsupported => Some(L::ErrECLIPATHUNSUPPORTEDNext),
            Known::CredentialExpired => Some(L::FaultNextCredentialExpired),
            Known::CredentialMissing => Some(L::FaultNextCredentialMissing),
            Known::CredentialShape => Some(L::FaultNextCredentialShape),
            Known::MachineHeld => Some(L::FaultNextMachineHeld),
            Known::CliAloneOn => Some(L::FaultNextCliAloneOn),
            Known::CliAnchorGrey => Some(L::FaultNextCliAnchorGrey),
            Known::CliAloneDropped => None,
            Known::ChainTransport => Some(L::ErrECHAINTRANSPORTNext),
            Known::ChainEndpoint => Some(L::ErrEA1ABINext),
            Known::ChainExecution => Some(L::ErrECHAINEXECUTIONNext),
            Known::ChainDisagree => Some(L::ErrECHAINDISAGREENext),
            Known::ChainWrong => Some(L::ErrECHAINWRONGNext),
            Known::ChainUsage => Some(L::ErrECHAINUSAGENext),
            Known::ChainUnread => Some(L::ErrECHAINUNREADNext),
            Known::ChainEcho => Some(L::ErrECHAINECHONext),
            Known::VIo => Some(L::ErrEVIONext),
            Known::VMissing => Some(L::ErrEVMISSINGNext),
            Known::VExists => Some(L::ErrEVEXISTSNext),
            Known::VState => Some(L::ErrEVSTATENext),
            Known::VPrecheck => Some(L::ErrEVPRECHECKNext),
            Known::VDown => Some(L::ErrECHAINEXECUTIONNext),
            Known::VNotYet => Some(L::ErrEVNOTYETNext),
            Known::VReverted => Some(L::ErrEVREVERTEDNext),
            Known::VUnconfirmed => Some(L::ErrEVUNCONFIRMEDNext),
            Known::VArg => Some(L::ErrEVARGNext),
            Known::VOnDesktop => Some(L::ErrEVONDESKTOPNext),
            Known::VSentVoid => Some(L::ErrEVSENTVOIDNext),
            Known::A3Form => Some(L::ErrEA3FORMNext),
            Known::A1Form => Some(L::ErrEVARGNext),
            Known::A1Abi => Some(L::ErrEA1ABINext),
            Known::A1Codehash => Some(L::ErrEA1CODEHASHNext),
            Known::StoreRoot => Some(L::ErrESTOREROOTNext),
            Known::StoreName => Some(L::ErrESTORENAMENext),
            Known::StoreKind => Some(L::ErrESTOREKINDNext),
            Known::StoreVersion => Some(L::ErrESTOREVERSIONNext),
            Known::StoreForm => Some(L::ErrESTOREKINDNext),
            Known::StoreMissing => Some(L::ErrEVMISSINGNext),
            Known::StoreExists => Some(L::ErrESTOREEXISTSNext),
            Known::StoreIo => Some(L::ErrESTOREIONext),
            Known::StoreLocked => Some(L::ErrESTORELOCKEDNext),
            Known::StoreArchive => Some(L::ErrESTOREARCHIVENext),
            Known::StoreMirror => Some(L::ErrESTOREMIRRORNext),
            Known::StoreTime => Some(L::ErrESTORETIMENext),
            Known::StoreCap => Some(L::ErrESTORECAPNext),
            Known::StoreNoKey => Some(L::ErrEVAULTLOCKEDNext),
            Known::StoreSealed => Some(L::ErrESTOREKINDNext),
            Known::StoreUnread => Some(L::ErrESTOREUNREADNext),
            Known::StoreStale => Some(L::ErrESTORESTALENext),
            Known::StoreOtherMachine => Some(L::ErrESTOREOTHERMACHINENext),
            Known::StoreMachine => Some(L::ErrESTOREMACHINENext),
            Known::VaultRule => Some(L::ErrEVAULTRULENext),
            Known::VaultPasscode => Some(L::ErrESTORESTALENext),
            Known::VaultDead => Some(L::ErrEVAULTDEADNext),
            Known::VaultLocked => Some(L::ErrEVAULTLOCKEDNext),
            Known::VaultMnemonic => Some(L::ErrEVAULTMNEMONICNext),
            Known::VaultSealed => Some(L::ErrEVAULTSEALEDNext),
            Known::VaultForm => Some(L::ErrESTOREKINDNext),
            Known::VaultKdfBound => Some(L::ErrEVAULTKDFBOUNDNext),
            Known::VaultPath => Some(L::ErrEVAULTPATHNext),
            Known::VaultIo => Some(L::ErrESTOREIONext),
            Known::VaultKeyfileBroken => Some(L::ErrEVAULTKEYFILEBROKENNext),
            Known::VaultExists => Some(L::ErrECANDSEXISTSNext),
            Known::VaultNoIdentity => Some(L::ErrEVAULTNOIDENTITYNext),
            Known::VaultAddress => Some(L::ErrEVAULTADDRESSNext),
            Known::VaultNotBackup => Some(L::ErrEVAULTNOTBACKUPNext),
            Known::VaultBackupPassword => Some(L::ErrEVAULTBACKUPPASSWORDNext),
            Known::VaultBackupVersion => Some(L::ErrEVAULTBACKUPVERSIONNext),
            Known::VaultKeystoreParams => Some(L::ErrEVAULTKEYFILEBROKENNext),
            Known::VaultPasswordLong => Some(L::ErrEVAULTPASSWORDLONGNext),
            Known::VaultBackupNotLanded => Some(L::ErrEVAULTBACKUPNOTLANDEDNext),
            Known::VaultKdfFloor => Some(L::ErrEVAULTKDFBOUNDNext),
            Known::VaultBackupShape => Some(L::ErrEVAULTBACKUPSHAPENext),
            Known::FundsNothing => Some(L::FaultNextFundsNothing),
            Known::FundsShort => Some(L::FaultNextFundsShort),
            Known::ChainNoEndpoint => Some(L::ErrECHAINUSAGENext),
            Known::StandardNoCode => Some(L::ErrER1FORMNext),
            Known::P7Amount => Some(L::ErrEP7AMOUNTNext),
            Known::P7Decimals => Some(L::ErrEP6NOPAYOUTNext),
            Known::P7Keep => Some(L::ErrEP7KEEPNext),
            Known::P7Over => Some(L::ErrEP7OVERNext),
            Known::P7Receipt => Some(L::ErrEP7RECEIPTNext),
            Known::P7Stale => Some(L::ErrESTORESTALENext),
            Known::ReadsUnkept => None,
            Known::CredentialPassMissing => None,
            Known::CredentialPassUnknown => None,
            Known::CredentialNote => None,
            Known::CredentialFull => Some(L::FaultNextCredentialFull),
            Known::CredentialRowGone => None,
            Known::CredentialReclaimed => Some(L::FaultNextCredentialReclaimed),
            Known::ChainNotAdded => None,
            Known::NotInList => Some(L::FaultNextNotInList),
            Known::TestModeFixed => None,
            Known::ChainKept => None,
            Known::ContractCheck => None,
            Known::CliQueueOnly => Some(L::FaultNextCliQueueOnly),
        }
    }
}

pub(crate) fn spoken((zh, en): (&'static str, &'static str)) -> &'static str {
    match crate::lang::lang() {
        crate::lang::Lang::Zh => zh,
        crate::lang::Lang::En => en,
    }
}

pub fn translate(k: Known) -> (&'static str, &'static str) {
    match k {
        Known::FontMissing => ("系统中未找到该字体,界面已改用替代字体", "The system lacks this font; the interface uses a fallback font"),
        Known::FileMissing => ("文件不在磁盘上", "The file is not on disk"),
        Known::Denied => ("没有读写该位置的权限", "No permission to read or write this location"),
        Known::NotAFolder => ("路径中的某一级不是文件夹", "A part of the path is not a folder"),
        Known::KeychainMissing => ("本机密钥库中尚无此密钥", "This key is not yet in the local key store"),
        Known::Entropy => ("本次无法从系统熵生成可用的密钥", "No usable key could be made from system entropy this time"),
        Known::KeyMalformed => ("取回的密钥格式无效,未使用", "The key read back has the wrong format and was not used"),
        Known::SignFailed => ("无法用此密钥签名", "This key could not sign"),
        Known::KeystoreParams => ("该 keystore 的 scrypt 参数格式无效", "This keystore's scrypt parameters are malformed"),
        Known::KeystoreShape => ("该 keystore 的格式不符合 V3", "This keystore is not in V3 format"),
        Known::BadPassword => ("密码错误:该 keystore 的校验值不一致", "Wrong password: the keystore's check value does not match"),
        Known::NoHomeDir => ("环境中没有 HOME,无法确定数据目录的位置", "HOME is not set, so the data folder's place is unknown"),
        Known::SettingsShape => ("设置文件格式无效", "The settings file is malformed"),
        Known::AddressShape => ("粘贴的内容不是地址", "What was pasted is not an address"),
        Known::AddressMismatch => ("文件中的地址与解出的密钥不一致", "The address in the file does not match the key it opens to"),
        Known::Occupied => ("该路径上已有内容,未覆盖", "Something is already at that path; it was not overwritten"),
        Known::CopyMismatch => ("复制后逐个核对字节,有文件不一致", "Bytes were compared after copying, and some files differ"),
        Known::Landing => ("保存文件失败,原因见错误详情", "Saving the file failed; the reason is in the error details"),
        Known::ReadOnly => ("此数据目录已由另一个写入者打开,本窗口只读", "Another writer has this data folder open; this window is read-only"),
        Known::Locked => ("密钥库已锁定,使用密钥前请先解锁", "The key store is locked; unlock it before using a key"),
        Known::LockedOut => ("口令连续错误次数已满,只能用助记词或密钥文件恢复", "Too many wrong passcodes in a row; only the recovery phrase or a key file can recover now"),
        Known::PinWrong => ("口令错误", "Wrong passcode"),
        Known::PinShape => ("口令不符合规则", "The passcode does not meet the rules"),
        Known::PinSet => ("本机已设置口令", "This machine already has a passcode"),
        Known::KeyboxMissing => ("本机尚无密钥库", "This machine has no key store yet"),
        Known::KeyboxShape => ("密钥库文件格式无效", "The key store file is malformed"),
        Known::KeyboxSlot => ("密钥库中的槽位与主钥不一致", "A key store slot does not match the master key"),
        Known::KeyboxNotEmpty => ("密钥库不为空,未重置", "The key store is not empty; it was not reset"),
        Known::KeyboxLocked => ("无法获取密钥库的锁", "The key store's lock could not be taken"),
        Known::KdfBelowFloor => ("密钥库文件声明的加密参数低于本机的下限,未据此打开或加密", "The key store file declares encryption parameters below this machine's floor; it was neither opened nor sealed with them"),
        Known::MachineShape => ("本机设置文件格式无效", "The machine settings file is malformed"),
        Known::InsufficientFunds => ("签名地址的余额不足以支付该交易的费用上限", "The signing address cannot cover this transaction's fee cap"),
        Known::NonceUsed => ("节点返回:该交易的序号已被使用", "The node reports this transaction's nonce is already used"),
        Known::AlreadyPending => ("节点返回:同一交易已在交易池中", "The node reports the same transaction is already in its pool"),
        Known::NotIncluded => ("该交易已发出,在等待时限内尚未上链", "The transaction was sent and is not in a block within the wait"),
        Known::Underpriced => ("节点返回:该交易的出价过低", "The node reports this transaction is underpriced"),
        Known::GasTooLow => ("节点说这一笔给的 Gas 太少", "The node reports this transaction's gas is too low"),
        Known::ContractRefused => ("登记合约拒绝了该交易(执行回滚)", "The registry contract refused this transaction (execution reverted)"),
        Known::RateLimited => ("节点限制了请求频率", "The node is rate-limiting requests"),
        Known::MethodMissing => ("该节点不支持此方法", "This node does not offer this method"),
        Known::NodeAuth => ("节点需要凭据", "The node requires credentials"),
        Known::ServiceUnserved => ("REST 服务不支持此请求", "The REST service does not serve this request"),
        Known::ServiceKeyMissing => ("本机没有该 REST 服务的密钥", "This machine has no key for that REST service"),
        Known::WrongChain => ("节点的链号与所选网络不一致", "The node's chain id does not match the chosen network"),
        Known::NodeRefused => ("节点拒绝了请求,原文见错误详情", "The node refused; its own words are in the error details"),
        Known::NodeTls => ("未能与节点建立安全连接(出错的层级见错误详情)", "A secure connection to the node failed (the failing layer is in the error details)"),
        Known::ProxyUnreachable => ("无法经代理连接(代理及原因见错误详情)", "Could not connect through the proxy (the proxy and the reason are in the error details)"),
        Known::ProxyCredentialsMissing => ("代理需要用户名与密码,但未提供(代理及原文见错误详情)", "The proxy needs a user name and password, and none were given (the proxy and its words are in the error details)"),
        Known::ProxyCredentialsRefused => ("代理拒绝了所给的用户名与密码(代理及原文见错误详情)", "The proxy refused the user name and password given (the proxy and its words are in the error details)"),
        Known::NodeTimeout => ("节点未在时限内完成响应", "The node did not finish responding in time"),
        Known::AnswerTooLong => ("节点的响应超过字节上限", "The node's response passed the byte limit"),
        Known::AnswerNotJson => ("节点的响应不是 JSON", "The node's response is not JSON"),
        Known::SeatUnseated => ("当前身份没有密钥", "The current identity has no key"),
        Known::BackupNotLanded => ("密钥文件未能写入磁盘", "The key file was not written to disk"),
        Known::RecoveryNoMatch => ("所给内容无法打开本机的密钥库", "What was given does not open this machine's key store"),
        Known::PathRelative => ("保存位置为空或是相对路径", "The save location is empty or a relative path"),
        Known::NoEndpoint => ("尚未配置任何链节点", "No chain node is set up yet"),
        Known::Unreachable => ("已配置的节点均无法连接", "None of the set-up nodes could be reached"),
        Known::Disagree => ("节点之间结果不一致,无法得出可依据的读数", "The nodes' results differ, so no reading can be relied on"),
        Known::ChainShape => ("链上返回的内容格式无效", "What came back from the chain is malformed"),
        Known::RestorePartial => ("恢复只完成了一部分,已写入的条目见错误详情", "The restore finished only in part; the entries written are in the error details"),
        Known::CannotLay => ("无法创建数据目录:磁盘上未写入任何内容", "The data folder could not be made: nothing was written to disk"),
        Known::NotAHome => ("该位置既不是数据目录也不是空文件夹,未打开也未在其中创建", "This place is neither a data folder nor an empty folder; it was neither opened nor built in"),
        Known::NoHome => ("尚未打开数据目录", "No data folder is open yet"),
        Known::KeyNotStored => ("本机密钥库报告已保存,但取回的不是同一密钥", "The key store reported the key saved, but a different key was read back"),
        Known::Broken => ("此账本已断链:账本转为只读,请先恢复", "This ledger is broken: it is read-only until it is restored"),
        Known::GasRefused => ("节点无法估算该交易的 gas:交易会回滚", "The node could not estimate this transaction's gas: it would revert"),
        Known::ScanRefused => ("本次链上扫描未完成(原因见错误详情)", "The chain scan did not finish this time (the reason is in the error details)"),
        Known::FieldMissing => ("该栏为必填,尚未填写", "This field is required and still empty"),
        Known::WorkerPanicked => ("后台任务意外中止", "A background task stopped unexpectedly"),
        Known::OutcomeLost => ("后台任务已完成,但结果未返回到应用", "A background task finished, but its result never reached the app"),
        Known::IdentityExists => ("此身份已在本机", "This identity is already on this machine"),
        Known::IdentityHereAs => ("此身份已在本机,名称见错误详情,未改名", "This identity is already on this machine under the name in the error details; it was not renamed"),
        Known::IdentityNameTaken => ("本机另一个身份已使用该名称,未写入任何内容", "Another identity on this machine already uses this name; nothing was written"),
        Known::NoIdentity => ("身份登记表中没有此身份", "This identity is not in the identity registry"),
        Known::PhraseWords => ("助记词的词数有误", "The recovery phrase has the wrong number of words"),
        Known::PhraseInvalid => ("助记词中有词不在英文词表中,或校验值不一致", "A recovery word is not in the English word list, or the checksum does not match"),
        Known::PhraseConfirm => ("确认时填写的词与助记词不一致", "The words entered to confirm do not match the recovery phrase"),
        Known::NoWords => ("此身份没有助记词", "This identity has no recovery phrase"),
        Known::DeleteUnbacked => ("此身份既未备份,也未写过移交", "This identity was never backed up and has no handover written"),
        Known::PasswordsDiffer => ("两次输入的不一样", "The 2 passwords entered do not match"),
        Known::PasswordShort => ("密码太短", "The password is too short"),
        Known::PasswordLong => ("密码太长,超出口令格的长度", "The password is too long for the passcode field"),
        Known::IdentitiesShape => ("身份登记表格式无效", "The identity registry is malformed"),
        Known::TraceFull => ("日志文件已写满,后续日志不再记录", "The trace file reached its limit; nothing more is written to it"),
        Known::LocalSeal => ("本机数据中有一个文件无法打开", "A local data file cannot be opened"),
        Known::RecoveryNotPrimary => ("这是次要身份的助记词或密钥文件", "These are the recovery words or key file of a secondary identity"),
        Known::PrimaryDelete => ("主身份不能直接删除", "The primary identity cannot be deleted directly"),
        Known::PrimaryNoKeyFile => ("此身份尚未导出过密钥文件", "This identity has not exported its key file yet"),
        Known::PrimaryAlready => ("它已是主身份", "It is already the primary identity"),
        Known::BackupPassword => ("备份密码错误", "Wrong backup password"),
        Known::BackupNotOurs => ("不是 Chelek 备份", "Not a Chelek backup"),
        Known::BackupTooNew => ("备份来自更新的版本", "The backup comes from a newer version"),
        Known::BackupShape => ("备份内容格式无效", "The backup contents are malformed"),
        Known::Rekeying => ("正在重新加密或替换此数据,暂不接受其他操作", "This data is being resealed or replaced; other actions wait"),
        Known::HomeUnreachable => ("有一个数据目录当前不在原位置(外置磁盘未连接?)", "A data folder is not where it was (an external disk not attached?)"),
        Known::BusyForRekey => ("还有后台任务在运行,更换主钥、恢复与取回并替换需等它完成", "A background task is still running; changing the master key, restoring, and fetching and replacing wait for it"),
        Known::DialogUnavailable => ("本机无法打开系统的文件选择框", "The system file dialog cannot open on this machine"),
        Known::LocalSetAside => ("旧的本机数据加密所用的密钥已无法找回,无法打开,已原样移到一旁", "The old local data was sealed under a key that is gone; it could not be opened and was moved aside as it was"),
        Known::NetworkListed => ("该网络已在只读网络中", "This network is already among the read-only networks"),
        Known::InsideHome => ("新位置在当前数据目录内部", "The new place is inside the current data folder"),
        Known::DoorShut => ("桌面一侧无法打开命令行入口", "The desktop could not open the command line's entrance"),
        Known::DoorUnread => ("无法读取入口收到的请求,未执行", "A request at the entrance could not be read; nothing was done"),
        Known::InFlight => ("同类后台任务正在运行,本次未开始", "A background task of the same kind is running; this one was not started"),
        Known::CliPathTaken => ("命令行的安装位置已被其他安装占用,未覆盖", "Another install already occupies the command line's place; it was not overwritten"),
        Known::CliPathCancelled => ("系统授权已取消,未做任何更改", "The system's administrator dialog was cancelled; the command line's place was not changed"),
        Known::CliPathNotAllowed => ("系统不允许修改命令行的安装位置,未做任何更改", "The system does not allow changing the command line's place"),
        Known::CliPathUnsupported => ("当前启动方式不支持启用命令行", "An app opened this way cannot join the terminal's command path"),
        Known::CredentialExpired => ("命令行凭据已过期,已删除", "The command line credential expired and was removed"),
        Known::CredentialMissing => ("本机没有命令行凭据", "This machine has no command line credential"),
        Known::CredentialShape => ("无法读取或打开命令行凭据", "The command line credential cannot be read or opened"),
        Known::MachineHeld => ("其他程序正持有本机数据目录中的一个锁", "Another program holds a lock in this machine's data folder"),
        Known::CliAloneOn => ("纯命令行写入已开启,无法切换为经桌面写入", "Command-line-only writing is on, so writing through the desktop cannot be switched on"),
        Known::CliAnchorGrey => ("命令行不经桌面写入,「命令行上链」不生效、不可拨", "The command line does not write through the desktop, so “put on chain from the command line” has no effect and cannot be changed"),
        Known::CliAloneDropped => ("主钥已更换,命令行凭据失效,纯命令行写入已关闭", "The master key changed, so the command line credential lapsed and command-line-only writing is off"),
        Known::ChainTransport => ("无法连接节点", "The node could not be reached"),
        Known::ChainEndpoint => ("节点响应异常", "The node responded abnormally"),
        Known::ChainExecution => ("链上拒绝了该交易", "The chain rejected the transaction"),
        Known::ChainDisagree => ("节点返回的结果不一致", "The nodes returned different results"),
        Known::ChainWrong => ("节点在另一条链上", "The node is on another chain"),
        Known::ChainUsage => ("节点设置不完整", "The node settings are incomplete"),
        Known::ChainUnread => ("该项尚未读取", "Not read yet"),
        Known::ChainEcho => ("节点返回的交易哈希不符", "The node returned a different transaction hash"),
        Known::VIo => ("磁盘打不开", "The disk could not be opened"),
        Known::VMissing => ("该项不存在", "It does not exist"),
        Known::VExists => ("已存在", "It already exists"),
        Known::VState => ("当前无法执行此操作", "This cannot be done now"),
        Known::VPrecheck => ("本地预检未通过", "The local pre-check failed"),
        Known::VDown => ("底层服务拒绝了请求", "The service below refused the request"),
        Known::VNotYet => ("此处暂不支持该操作", "This is not supported here yet"),
        Known::VReverted => ("交易被链回滚", "The chain reverted the transaction"),
        Known::VUnconfirmed => ("交易已发送,结果未知", "The transaction was sent; its result is unknown"),
        Known::VArg => ("参数不对", "An argument is malformed"),
        Known::VOnDesktop => ("该操作需在桌面端执行", "This must be done on the desktop"),
        Known::VSentVoid => ("此前直接发送的交易已作废,本次未发送", "The transaction sent directly before was voided; nothing was sent this time"),
        Known::A3Form => ("扫描到的数据格式无效", "The data the scan found is malformed"),
        Known::A1Form => ("表单里这一项不成形", "This field of the form is malformed"),
        Known::A1Abi => ("无法解析合约返回的数据", "The data the contract returned cannot be read"),
        Known::A1Codehash => ("该合约不是标准合约", "This contract is not the standard contract"),
        Known::StoreRoot => ("数据目录不可用", "The data folder cannot be used"),
        Known::StoreName => ("名称不对", "The name is malformed"),
        Known::StoreKind => ("记录类型无效", "The record type is invalid"),
        Known::StoreVersion => ("无法识别文件格式版本", "The file format version is not recognised"),
        Known::StoreForm => ("文件已损坏", "The file is damaged"),
        Known::StoreMissing => ("存储里没有这一份", "Not in storage"),
        Known::StoreExists => ("目标位置已有内容", "Something is already at the destination"),
        Known::StoreIo => ("写入磁盘失败", "Writing to disk failed"),
        Known::StoreLocked => ("本机另一个窗口正在写入", "Another window on this device is writing"),
        Known::StoreArchive => ("数据包已损坏", "The data package is damaged"),
        Known::StoreMirror => ("当前为只读副本", "This is a read-only copy"),
        Known::StoreTime => ("时间超出范围", "The time is out of range"),
        Known::StoreCap => ("已到上限", "The limit has been reached"),
        Known::StoreNoKey => ("已锁定,存储取不到钥", "Locked; storage has no key"),
        Known::StoreSealed => ("无法读取本机数据", "The data on this device cannot be read"),
        Known::StoreUnread => ("无法读取文件,未覆盖", "The file cannot be read and was not overwritten"),
        Known::StoreStale => ("状态已变化,操作未执行", "The state changed; nothing was done"),
        Known::StoreOtherMachine => ("另一台设备正在写入该数据", "Another device is writing this data"),
        Known::StoreMachine => ("无法读取本机标记", "This device's mark cannot be read"),
        Known::VaultRule => ("口令不符合要求", "The passcode does not meet the requirements"),
        Known::VaultPasscode => ("本机金库的口令不对", "The vault passcode on this device is wrong"),
        Known::VaultDead => ("已锁死", "Locked for good"),
        Known::VaultLocked => ("已锁定", "Locked"),
        Known::VaultMnemonic => ("助记词不正确", "The recovery words are wrong"),
        Known::VaultSealed => ("无法打开:口令错误或文件已被改动", "Cannot open: the passcode is wrong or the file was changed"),
        Known::VaultForm => ("密钥库文件异常", "The key store file is abnormal"),
        Known::VaultKdfBound => ("该密钥库的加密参数超出上限", "This key store's encryption settings exceed the limit"),
        Known::VaultPath => ("派生表中没有该项", "The derivation table has no such entry"),
        Known::VaultIo => ("金库档写盘没成", "Writing the vault file failed"),
        Known::VaultKeyfileBroken => ("密钥文件已损坏", "The key file is damaged"),
        Known::VaultExists => ("该身份已在本机", "This identity is already on this device"),
        Known::VaultNoIdentity => ("该身份不存在", "This identity does not exist"),
        Known::VaultAddress => ("收款地址无效", "The payout address is invalid"),
        Known::VaultNotBackup => ("不是本应用的整机备份", "Not a whole-device backup of this app"),
        Known::VaultBackupPassword => ("备份密码错误,或文件已被改动", "The backup password is wrong, or the file was changed"),
        Known::VaultBackupVersion => ("整机备份来自更新的版本", "The whole-device backup comes from a newer version"),
        Known::VaultKeystoreParams => ("密钥文件的参数超出上限", "The key file's settings exceed the limit"),
        Known::VaultPasswordLong => ("密码太长", "The password is too long"),
        Known::VaultBackupNotLanded => ("备份未写入成功", "The backup was not written"),
        Known::VaultKdfFloor => ("该密钥库的加密参数低于下限", "This key store's encryption settings are below the minimum"),
        Known::VaultBackupShape => ("备份文件头已损坏", "The backup file's header is damaged"),
        Known::FundsNothing => ("没有可处理的余额", "Nothing to process"),
        Known::FundsShort => ("余额不足", "Not enough balance"),
        Known::ChainNoEndpoint => ("未配置节点", "No nodes set up"),
        Known::StandardNoCode => ("合约不存在", "The contract does not exist"),
        Known::P7Amount => ("金额是零", "The amount is zero"),
        Known::P7Decimals => ("无法读取币的小数位", "The coin's decimals cannot be read"),
        Known::P7Keep => ("已上链,但回执未保存", "On chain, but the receipt was not saved"),
        Known::P7Over => ("超过可用余额", "Over the balance available"),
        Known::P7Receipt => ("交易回执缺少字段", "The transaction receipt lacks a field"),
        Known::P7Stale => ("钱包情况已变,这一手没有执行", "The wallet changed; nothing was done"),
        Known::ReadsUnkept => ("本机未能保存本次读链确定的部分,下次仍从头读取", "This machine could not keep what this chain read settled; the next read starts over"),
        Known::CredentialPassMissing => ("命令行没有提供程序钥", "The command line gave no program key"),
        Known::CredentialPassUnknown => ("所提供的程序钥无法打开凭据", "The program key given does not open the credential"),
        Known::CredentialNote => ("程序钥的备注不符合要求:须为一行,1 至 40 个字", "The program key's note does not fit: it must be one line of 1 to 40 characters"),
        Known::CredentialFull => ("程序钥已达上限", "The program keys are at their limit"),
        Known::CredentialRowGone => ("没有该程序钥(已删除)", "No such program key (it was deleted)"),
        Known::CredentialReclaimed => ("命令行凭据格式无效(或来自旧版本),已删除,纯命令行写入已关闭", "The command line credential was malformed (or from an old version); it was removed and command-line-only writing is off"),
        Known::ChainNotAdded => ("此数据目录没有添加该链", "This data folder has not added this chain"),
        Known::NotInList => ("所指的项不在列表中", "The item named is not in the list"),
        Known::TestModeFixed => ("测试模式的家可以添加自定义网络;不能添加正式网络(以太坊主网、OP、Base、Arbitrum)、移除预置的测试网或更换家链", "A home in test mode can add custom networks; it cannot add a main network (Ethereum mainnet, OP, Base, Arbitrum), remove a preset test network or change its home chain"),
        Known::ChainKept => ("这条链不给移除", "The write chain and earlier write chains cannot be removed"),
        Known::ContractCheck => ("必要合约未通过检测,该链未添加", "A required contract did not pass the check; the chain was not added"),
        Known::CliQueueOnly => ("命令行上链设为仅加入队列:命令行不签同意书", "Putting on chain from the command line is set to queue only: the command line does not sign consents"),
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Fault {
    class: Class,
    said: String,
    tail: String,
    say: Option<crate::lang::Key>,
    then: Option<crate::lang::Key>,
    landing: Option<crate::landwire::Trouble>,
    place: Option<String>,
    status: Option<u16>,
    script: Option<chelek_net::PacTrouble>,
    tails: Option<Box<crate::lang::Words>>,
    each: Vec<crate::lang::Words>,
    nodes: Vec<chelek_send::Why>,
    no_answer: bool,
    words: Option<Box<crate::lang::Words>>,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Class {
    Known,
    Unknown,
}

impl Class {
    pub fn as_str(self) -> &'static str {
        match self {
            Class::Known => "known",
            Class::Unknown => "unknown",
        }
    }
}

impl Fault {
    pub fn known(k: Known, tail: impl Into<crate::lang::Words>) -> Fault {
        let w: crate::lang::Words = tail.into();
        let tail = w.spoken().to_string();
        let tails = (w.zh != w.en).then(|| Box::new(w));
        Fault {
            class: Class::Known,
            said: format!("{}:{}", k.as_str(), spoken(translate(k))),
            tail,
            tails,
            each: Vec::new(),
            nodes: Vec::new(),
            say: None,
            then: None,
            landing: None,
            place: None,
            status: None,
            script: None,
            no_answer: false,
            words: None,
        }
    }

    pub fn landing(code: &str, subject: impl AsRef<str>) -> Fault {
        use crate::lang::Key as L;
        let (say, then) = match code {
            "E_IO" => (Some(L::LandIoSay), Some(L::LandIoNext)),
            "E_OCCUPIED" => (Some(L::LandOccupiedSay), Some(L::LandOccupiedNext)),
            "E_BAD_PATH" => (Some(L::LandBadPathSay), Some(L::LandBadPathNext)),
            "E_DUPLICATE_PATH" => (Some(L::LandDuplicateSay), Some(L::LandDuplicateNext)),
            "E_KIT" => (Some(L::LandVerifySay), Some(L::LandVerifyNext)),
            _ => (None, None),
        };
        Fault { say, then, ..Fault::known(Known::Landing, format!("{code}: {}", subject.as_ref())) }
    }

    pub fn of_landing(t: impl Into<crate::landwire::Trouble>) -> Fault {
        let t = t.into();
        Fault { landing: Some(t.clone()), ..Fault::landing(t.code(), t.subject()) }
    }

    pub fn at_place(mut self, place: impl Into<String>) -> Fault {
        if self.place.is_none() {
            self.place = Some(place.into());
        }
        self
    }

    pub fn without_script(mut self, x: chelek_net::PacTrouble) -> Fault {
        self.script = Some(x);
        self
    }

    pub fn retold(mut self, tail: impl Into<crate::lang::Words>) -> Fault {
        let w: crate::lang::Words = tail.into();
        self.tail = w.spoken().to_string();
        self.tails = (w.zh != w.en).then(|| Box::new(w));
        self
    }

    pub fn with_status(mut self, status: u16) -> Fault {
        self.status = Some(status);
        self
    }

    pub fn status(&self) -> Option<u16> {
        self.status
    }

    pub fn place(&self) -> Option<&str> {
        self.place.as_deref()
    }

    pub fn landing_trouble(&self) -> Option<&crate::landwire::Trouble> {
        self.landing.as_ref()
    }

    pub fn scan_refused(tail: impl Into<crate::lang::Words>, rs: &[chelek_chain::scan::Refusal]) -> Fault {
        let over = rs.iter().find(|r| r.over_asks().is_some());
        Fault { say: over.or(rs.first()).map(scan_refusal_say), then: over.map(|_| crate::lang::Key::FaultNextOverAsks), ..Fault::known(Known::ScanRefused, tail) }
    }

    pub fn scan_tail(r: &chelek_chain::scan::Refusal) -> String {
        format!("{}:{}", r.code(), r.detail())
    }

    pub fn unknown(tail: impl Into<String>) -> Fault {
        let tail = tail.into();
        Fault { class: Class::Unknown, said: tail.clone(), tail, say: None, then: None, landing: None, place: None, status: None, script: None, tails: None, each: Vec::new(), nodes: Vec::new(), no_answer: false, words: None }
    }

    pub fn class(&self) -> Class {
        self.class
    }

    pub fn said(&self) -> &str {
        &self.said
    }

    pub fn no_answer(self) -> Fault {
        Fault { no_answer: true, ..self }
    }

    pub fn unanswered(&self) -> bool {
        self.no_answer || self.which().is_some_and(Known::unanswered)
    }

    pub fn worded(self, say: Option<crate::lang::Key>, then: Option<crate::lang::Key>) -> Fault {
        Fault { say: say.or(self.say), then: then.or(self.then), ..self }
    }

    pub fn said_as(self, words: Option<crate::lang::Words>) -> Fault {
        Fault { words: words.map(Box::new).or(self.words), ..self }
    }

    pub fn then_key(&self) -> Option<crate::lang::Key> {
        self.then
    }

    pub fn what_key(&self) -> Option<crate::lang::Key> {
        match (self.which(), self.say) {
            (Some(_), Some(said)) => Some(said),
            (Some(k), None) => Some(k.what()),
            (None, _) => None,
        }
    }

    pub fn human(&self) -> &str {
        if let (Some(_), Some(w)) = (self.which(), self.words.as_deref()) {
            return w.spoken();
        }
        match (self.which(), self.say) {
            (Some(_), Some(said)) => crate::lang::t(said),
            (Some(k), None) => crate::lang::t(k.what()),
            (None, _) => &self.said,
        }
    }

    pub fn next(&self) -> String {
        use crate::lang::{fill1, t, Key};
        if let Some(x) = self.script {
            return match x {
                chelek_net::PacTrouble::RemoteHttp => t(Key::PacNextRemoteHttp).to_string(),
                chelek_net::PacTrouble::Unfetched => t(Key::PacNextUnfetched).to_string(),
                other => fill1(Key::PacNextFailed, other.code()),
            };
        }
        match self.which() {
            Some(_) if self.then.is_some() => self.then.map(|then| fill1(then, &self.tail)).unwrap_or_default(),
            Some(k) => k.next().map(t).unwrap_or("").to_string(),
            None => t(Key::FaultNextUnknown).to_string(),
        }
    }

    pub fn raw(&self) -> String {
        match self.which() {
            Some(k) if self.tail.is_empty() => k.as_str().to_string(),
            Some(k) => format!("{} · {}", k.as_str(), self.tail),
            None => self.tail.clone(),
        }
    }

    pub fn line(&self) -> String {
        [self.human().to_string(), self.shown()].into_iter().filter(|x| !x.is_empty()).collect::<Vec<_>>().join(" \u{b7} ")
    }

    pub fn shown(&self) -> String {
        if !self.nodes.is_empty() {
            return crate::chainx::plain_of(&self.nodes).join("\n");
        }
        self.tail.split(" · ").map(str::trim).filter(|p| !p.is_empty() && !code_like(p) && !p.contains("{\"")).collect::<Vec<_>>().join(" · ")
    }

    pub fn which(&self) -> Option<Known> {
        if self.class != Class::Known {
            return None;
        }
        Known::of_str(self.said.split_once(':').map(|(c, _)| c).unwrap_or(&self.said))
    }

    pub fn evidence(&self) -> String {
        format!("{} · {}", self.said, self.tail)
    }

    pub fn tail(&self) -> &str {
        &self.tail
    }

    pub fn nodes(&self) -> &[chelek_send::Why] {
        &self.nodes
    }

    pub fn each(&self) -> Vec<&str> {
        self.each.iter().map(|w| w.spoken()).collect()
    }

    pub fn tail_in(&self, l: crate::lang::Lang) -> &str {
        match &self.tails {
            Some(w) => w.of(l),
            None => &self.tail,
        }
    }

    pub fn passthrough(&self) -> bool {
        self.class == Class::Unknown && self.said == self.tail
    }
}

pub fn scan_refusal_say(r: &chelek_chain::scan::Refusal) -> crate::lang::Key {
    use crate::lang::Key as L;
    use chelek_chain::rpc::Broke;
    use chelek_chain::scan::{Asked, Refusal as R};
    match r {
        R::ChainIdMismatch { .. } => L::TokScanChainId,
        R::NoEndpoint(_) => L::TokScanNoEndpoint,
        R::Unanswered { asked: Asked::Broke { broke: Broke::NoKey { .. }, .. }, .. } => L::TokScanNoKey,
        R::Unanswered { asked: Asked::Broke { broke: Broke::Unserved { .. }, .. }, .. } => L::TokScanUnserved,
        R::Unanswered { asked: Asked::Declined { width: Some(_), .. }, .. } => L::TokScanTooWide,
        R::Unanswered { asked: Asked::OverAsks { .. }, .. } => L::TokScanOverAsks,
        R::Unanswered { .. } => L::TokScanUnanswered,
        R::TxNotItself(_) => L::TokScanTxNotItself,
        R::Malformed(_) => L::TokScanMalformed,
    }
}

pub fn whole_within_ceiling(typed: &str, not_a_number: crate::lang::Key) -> Result<u64, Fault> {
    let t = typed.trim();
    let digits = t.strip_prefix('+').unwrap_or(t);
    let past = || Fault::known(Known::SettingsShape, crate::lang::both_of(|| crate::lang::filln(crate::lang::Key::TailPastIntCeiling, &[t])));
    match t.parse::<u64>() {
        Ok(n) if n <= chelek::json::MAX_INT => Ok(n),
        Ok(_) => Err(past()),
        Err(_) if !digits.is_empty() && digits.bytes().all(|b| b.is_ascii_digit()) => Err(past()),
        Err(_) => Err(Fault::known(Known::SettingsShape, crate::lang::both_of(|| crate::lang::filln(not_a_number, &[&format!("{t:?}")])))),
    }
}

pub fn classify(e: &std::io::Error, subject: &str) -> Fault {
    Fault::from(chelek_seal::Trouble::io(e, subject))
}

pub fn known_of_sealed(c: chelek_seal::Code) -> Option<Known> {
    use chelek_seal::Code as C;
    Some(match c {
        C::FileMissing => Known::FileMissing,
        C::Denied => Known::Denied,
        C::NotAFolder => Known::NotAFolder,
        C::Unknown => return None,
        C::Locked => Known::Locked,
        C::LockedOut => Known::LockedOut,
        C::KeyboxMissing => Known::KeyboxMissing,
        C::KeyboxShape => Known::KeyboxShape,
        C::KeyboxSlot => Known::KeyboxSlot,
        C::KeyboxLocked => Known::KeyboxLocked,
        C::KeyboxNotEmpty => Known::KeyboxNotEmpty,
        C::KdfBelowFloor => Known::KdfBelowFloor,
        C::KeystoreParams => Known::KeystoreParams,
        C::PinSet => Known::PinSet,
        C::PinShape => Known::PinShape,
        C::PinWrong => Known::PinWrong,
        C::RecoveryNoMatch => Known::RecoveryNoMatch,
        C::RecoveryNotPrimary => Known::RecoveryNotPrimary,
        C::LocalSeal => Known::LocalSeal,
        C::SettingsShape => Known::SettingsShape,
        C::MachineShape => Known::MachineShape,
        C::IdentitiesShape => Known::IdentitiesShape,
        C::CredentialExpired => Known::CredentialExpired,
        C::CredentialMissing => Known::CredentialMissing,
        C::CredentialShape => Known::CredentialShape,
        C::CredentialPassMissing => Known::CredentialPassMissing,
        C::CredentialPassUnknown => Known::CredentialPassUnknown,
        C::CredentialNote => Known::CredentialNote,
        C::CredentialFull => Known::CredentialFull,
        C::CredentialRowGone => Known::CredentialRowGone,
    })
}

fn code_like(p: &str) -> bool {
    p.len() >= 2 && p.chars().all(|c| c.is_ascii_uppercase() || c.is_ascii_digit() || c == '_') && p.chars().any(|c| c.is_ascii_uppercase())
}

impl From<chelek_seal::Trouble> for Fault {
    fn from(t: chelek_seal::Trouble) -> Fault {
        match known_of_sealed(t.code) {
            Some(k) => Fault::known(k, t.tail),
            None => Fault::unknown(t.tail),
        }
    }
}

pub fn refusal_words(code: &str) -> String {
    Known::of_str(code).map(|k| crate::lang::t(k.what()).to_string()).unwrap_or_else(|| code.to_string())
}

pub fn known_of_sent(c: chelek_send::Code) -> Known {
    use chelek_send::Code as C;
    match c {
        C::NoEndpoint => Known::NoEndpoint,
        C::SettingsShape => Known::SettingsShape,
        C::Unreachable => Known::Unreachable,
        C::Disagree => Known::Disagree,
        C::ChainShape => Known::ChainShape,
        C::WrongChain => Known::WrongChain,
        C::InsufficientFunds => Known::InsufficientFunds,
        C::NonceUsed => Known::NonceUsed,
        C::AlreadyPending => Known::AlreadyPending,
        C::Underpriced => Known::Underpriced,
        C::GasTooLow => Known::GasTooLow,
        C::ContractRefused => Known::ContractRefused,
        C::RateLimited => Known::RateLimited,
        C::MethodMissing => Known::MethodMissing,
        C::NodeAuth => Known::NodeAuth,
        C::ServiceUnserved => Known::ServiceUnserved,
        C::ServiceKeyMissing => Known::ServiceKeyMissing,
        C::NodeRefused => Known::NodeRefused,
        C::NodeTls => Known::NodeTls,
        C::NodeTimeout => Known::NodeTimeout,
        C::AnswerTooLong => Known::AnswerTooLong,
        C::AnswerNotJson => Known::AnswerNotJson,
        C::ProxyUnreachable => Known::ProxyUnreachable,
        C::ProxyCredentialsMissing => Known::ProxyCredentialsMissing,
        C::ProxyCredentialsRefused => Known::ProxyCredentialsRefused,
        C::ScanRefused => Known::ScanRefused,
        C::GasRefused => Known::GasRefused,
        C::KeyMalformed => Known::KeyMalformed,
        C::AddressMismatch => Known::AddressMismatch,
        C::Broken => Known::Broken,
        C::NotIncluded => Known::NotIncluded,
        C::ContentShape
        | C::QueueEmpty
        | C::AuditInput
        | C::NoChainId
        | C::NoRegistry
        | C::OnChain
        | C::TooEarly
        | C::HandedOff
        | C::NotFetched
        | C::NewerElsewhere
        | C::NoNoticeVenue
        | C::NoticeContract
        | C::BookCode
        | C::RootNotInBook
        | C::NotAcceded
        | C::OfficeElsewhere
        | C::OfficeIsContract
        | C::RegistryCode => Known::NodeRefused,
    }
}

impl From<chelek_send::Trouble> for Fault {
    fn from(t: chelek_send::Trouble) -> Fault {
        let f = match (&t.code, &t.why) {
            (chelek_send::Code::ScanRefused, chelek_send::Why::Scan { refused, .. }) => Fault::scan_refused(crate::lang::both_of(|| crate::chainx::said_of(&t.why)), refused),
            _ => Fault::known(known_of_sent(t.code), crate::lang::both_of(|| crate::chainx::said_of(&t.why))),
        };
        let f = Fault { each: nodes_said(&t.why).iter().map(|w| crate::lang::both_of(|| crate::chainx::said_of(w))).collect(), nodes: nodes_said(&t.why).to_vec(), ..f };
        let f = if f.which() == Some(Known::Unreachable) && reached_and_refused(nodes_said(&t.why)) { f.worded(Some(crate::lang::Key::FaultWhatUnanswered), Some(crate::lang::Key::FaultNextUnanswered)) } else { f };
        match t.script {
            Some(x) => f.without_script(x),
            None => f,
        }
    }
}

pub fn reached_and_refused(nodes: &[chelek_send::Why]) -> bool {
    nodes.iter().any(|w| matches!(w, chelek_send::Why::Node { trouble: chelek_chain::rpc::Trouble::Node(_), .. }))
}

fn nodes_said(w: &chelek_send::Why) -> &[chelek_send::Why] {
    match w {
        chelek_send::Why::Each(xs) => xs,
        chelek_send::Why::Node { trouble: chelek_chain::rpc::Trouble::Node(_), .. } => std::slice::from_ref(w),
        _ => &[],
    }
}

impl chelek_seal::Coded for Fault {
    fn sealed_code(&self) -> Option<chelek_seal::Code> {
        use chelek_seal::Code as C;
        let k = self.which()?;
        [
            C::FileMissing, C::Denied, C::NotAFolder, C::Locked, C::LockedOut, C::KeyboxMissing, C::KeyboxShape, C::KeyboxSlot, C::KeyboxLocked,
            C::KeyboxNotEmpty, C::KdfBelowFloor, C::KeystoreParams, C::PinSet, C::PinShape, C::PinWrong,
            C::RecoveryNoMatch, C::RecoveryNotPrimary, C::LocalSeal, C::SettingsShape, C::MachineShape, C::IdentitiesShape, C::CredentialExpired, C::CredentialMissing, C::CredentialShape, C::CredentialPassMissing, C::CredentialPassUnknown, C::CredentialNote, C::CredentialFull, C::CredentialRowGone,
        ]
        .into_iter()
        .find(|c| known_of_sealed(*c) == Some(k))
    }

    fn sealed_tail(&self) -> &str {
        self.tail()
    }
}

#[cfg(test)]
mod unanswered_tests {
    use super::*;

    #[test]
    fn a_node_reached_that_refused_is_never_said_unreachable() {
        use chelek_chain::rpc::{Broke, Trouble as R};
        use chelek_send::{Code, Trouble, Why};
        let closed = |n: &str| Why::Node { node: n.into(), trouble: R::Transport(Broke::Closed { node: n.into() }) };
        let refused = |n: &str| Why::Node { node: n.into(), trouble: R::Node("{\"code\":-32000,\"message\":\"logs unavailable\"}".into()) };
        let none: Fault = Trouble::new(Code::Unreachable, Why::Each(vec![closed("http://a"), closed("http://b")])).into();
        let one: Fault = Trouble::new(Code::Unreachable, Why::Each(vec![closed("http://a"), refused("http://b")])).into();
        let only: Fault = Trouble::new(Code::Unreachable, Why::Each(vec![refused("http://b")])).into();
        for f in [&none, &one, &only] {
            assert_eq!(f.which(), Some(Known::Unreachable), "the name stays: {f:?}");
        }
        assert_eq!((none.what_key(), none.next()), (Some(crate::lang::Key::FaultWhatUnreachable), crate::lang::t(crate::lang::Key::FaultNextUnreachable).to_string()));
        for f in [&one, &only] {
            assert_eq!((f.what_key(), f.next()), (Some(crate::lang::Key::FaultWhatUnanswered), crate::lang::t(crate::lang::Key::FaultNextUnanswered).to_string()), "{f:?}");
        }
        assert_eq!(one.nodes().len(), 2, "each node in the details, as before");
        assert!(!reached_and_refused(&[closed("http://a")]) && reached_and_refused(&[closed("http://a"), refused("http://b")]));
        let named: Fault = Trouble::new(Code::NodeRefused, Why::Each(vec![refused("http://b")])).into();
        assert_eq!(named.what_key(), Some(crate::lang::Key::FaultWhatNodeRefused));
    }
}

#[cfg(test)]
mod shown_tests {
    use super::*;

    #[test]
    fn every_refusal_whose_next_step_points_to_the_nodes_words_shows_them() {
        use chelek_chain::rpc::Trouble as R;
        use chelek_send::{Code, Trouble, Why};
        let words = "{\"code\":-32000,\"message\":\"account service is closed for maintenance\"}";
        let node = "http://127.0.0.1:5";
        let refused = || Why::Node { node: node.into(), trouble: R::Node(words.into()) };
        let pointing: Vec<Known> = Known::ALL.iter().copied().filter(|k| k.next() == Some(crate::lang::Key::FaultNextNodeRefused)).collect();
        assert!(!pointing.is_empty());
        for k in pointing {
            let codes: Vec<Code> = Code::ALL.iter().copied().filter(|c| known_of_sent(*c) == k).collect();
            assert!(!codes.is_empty(), "{k:?} comes from a node's answer");
            for c in codes {
                for why in [refused(), Why::Each(vec![refused()])] {
                    let f: Fault = Trouble::new(c, why.clone()).into();
                    assert!(f.shown().contains(words), "{c:?} {why:?}: {:?}", f.shown());
                }
            }
        }
        let nonce: Fault = chelek_send::node::said_trouble(node, &R::Node(words.into())).into();
        assert_eq!(nonce.next(), crate::lang::t(crate::lang::Key::FaultNextNodeRefused), "the refused question for the nonce");
        assert!(nonce.shown().contains(words), "{:?}", nonce.shown());
    }

    #[test]
    fn the_details_shown_carry_values_never_codes() {
        let missing = Fault::known(Known::FileMissing, "/p/a.txt");
        assert_eq!(missing.shown(), "/p/a.txt");
        assert!(missing.raw().starts_with(Known::FileMissing.as_str()), "the code stays in raw");
        assert_eq!(Fault::known(Known::FileMissing, "NOT_RECIPIENT").shown(), "", "a token alone shows nothing");
        assert_eq!(Fault::unknown(r#"NO_BYTES · /p/b · {"code":-32012,"message":"x"}"#).shown(), "/p/b");
    }
}
