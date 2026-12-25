use crate::fault::{self, Fault};
use crate::rpc;
use crate::seam::NodeAt;

pub use zikaron_anchor::said::*;
pub use zikaron_anchor::trouble::{Code, Trouble, Why};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Row {
    pub code: Code,
    pub word: &'static str,
    pub name: &'static str,
    pub token: Option<&'static str>,
}

const fn row(code: Code, word: &'static str, name: &'static str, token: Option<&'static str>) -> Row {
    Row { code, word, name, token }
}

const NOT_OURS: (&str, Option<&str>) = ("E_CHAIN_ENDPOINT", Some("node_refused"));

pub const ROWS: [Row; 49] = [
    row(Code::NoEndpoint, "no-endpoint", "E_NO_ENDPOINT", None),
    row(Code::SettingsShape, "settings-shape", NOT_OURS.0, NOT_OURS.1),
    row(Code::Unreachable, "unreachable", "E_CHAIN_TRANSPORT", Some("unreachable")),
    row(Code::Disagree, "disagree", "E_CHAIN_DISAGREE", None),
    row(Code::ChainShape, "chain-shape", "E_CHAIN_SHAPE", None),
    row(Code::WrongChain, "wrong-chain", "E_CHAIN_WRONG", None),
    row(Code::InsufficientFunds, "funds", "E_INSUFFICIENT_FUNDS", None),
    row(Code::NonceUsed, "nonce-used", "E_NONCE_USED", None),
    row(Code::AlreadyPending, "held", "E_ALREADY_PENDING", None),
    row(Code::Underpriced, "underpriced", "E_UNDERPRICED", None),
    row(Code::GasTooLow, "gas-too-low", "E_GAS_TOO_LOW", None),
    row(Code::ContractRefused, "reverted", "E_CONTRACT_REFUSED", None),
    row(Code::RateLimited, "rate-limited", "E_CHAIN_ENDPOINT", Some("rate_limited")),
    row(Code::MethodMissing, "no-method", "E_METHOD_MISSING", None),
    row(Code::NodeAuth, "auth", "E_CHAIN_ENDPOINT", Some("node_auth")),
    row(Code::ServiceUnserved, "service-unserved", "E_SERVICE_UNSERVED", None),
    row(Code::ServiceKeyMissing, "service-key-missing", "E_SERVICE_KEY_MISSING", None),
    row(Code::NodeRefused, "other", "E_CHAIN_ENDPOINT", Some("node_refused")),
    row(Code::NodeTls, "node-tls", "E_CHAIN_TRANSPORT", Some("node_tls")),
    row(Code::NodeTimeout, "node-timeout", "E_CHAIN_TRANSPORT", Some("node_timeout")),
    row(Code::AnswerTooLong, "answer-too-long", "E_ANSWER_TOO_LONG", None),
    row(Code::AnswerNotJson, "answer-not-json", "E_CHAIN_ENDPOINT", Some("answer_not_json")),
    row(Code::ProxyUnreachable, "proxy-unreachable", "E_CHAIN_TRANSPORT", Some("proxy_unreachable")),
    row(Code::ProxyCredentialsMissing, "proxy-credentials-missing", "E_PROXY_CREDENTIALS_MISSING", None),
    row(Code::ProxyCredentialsRefused, "proxy-credentials-refused", "E_PROXY_CREDENTIALS_REFUSED", None),
    row(Code::GasRefused, "gas-refused", "E_GAS_REFUSED", None),
    row(Code::KeyMalformed, "key-malformed", "E_KEY", None),
    row(Code::AddressMismatch, "address-mismatch", "E_ADDRESS_MISMATCH", None),
    row(Code::ContentShape, "content-shape", NOT_OURS.0, NOT_OURS.1),
    row(Code::QueueEmpty, "queue-empty", NOT_OURS.0, NOT_OURS.1),
    row(Code::AuditInput, "audit-input", NOT_OURS.0, NOT_OURS.1),
    row(Code::ScanRefused, "scan-refused", "E_SCAN_REFUSED", None),
    row(Code::NoChainId, "no-chain-id", NOT_OURS.0, NOT_OURS.1),
    row(Code::NoRegistry, "no-registry", NOT_OURS.0, NOT_OURS.1),
    row(Code::OnChain, "on-chain", NOT_OURS.0, NOT_OURS.1),
    row(Code::TooEarly, "too-early", NOT_OURS.0, NOT_OURS.1),
    row(Code::Broken, "broken", NOT_OURS.0, NOT_OURS.1),
    row(Code::HandedOff, "handed-off", NOT_OURS.0, NOT_OURS.1),
    row(Code::NotFetched, "not-fetched", NOT_OURS.0, NOT_OURS.1),
    row(Code::NewerElsewhere, "newer-elsewhere", NOT_OURS.0, NOT_OURS.1),
    row(Code::NotIncluded, "not-included", "E_V_UNCONFIRMED", None),
    row(Code::NoNoticeVenue, "no-notice-venue", NOT_OURS.0, NOT_OURS.1),
    row(Code::NoticeContract, "notice-contract", NOT_OURS.0, NOT_OURS.1),
    row(Code::BookCode, "book-code", NOT_OURS.0, NOT_OURS.1),
    row(Code::RootNotInBook, "root-not-in-book", NOT_OURS.0, NOT_OURS.1),
    row(Code::NotAcceded, "not-acceded", NOT_OURS.0, NOT_OURS.1),
    row(Code::OfficeElsewhere, "office-elsewhere", NOT_OURS.0, NOT_OURS.1),
    row(Code::OfficeIsContract, "office-is-contract", NOT_OURS.0, NOT_OURS.1),
    row(Code::RegistryCode, "registry-code", NOT_OURS.0, NOT_OURS.1),
];

pub fn row_of(code: Code) -> &'static Row {
    ROWS.iter().find(|r| r.code == code).unwrap_or(&ROWS[17])
}

pub const NOT_REACHED: &str = "not-reached";
pub const ONE_NODE: &str = "one-node";
pub const OLD_RECEIPT: &str = "old-receipt";
pub const FOREIGN: &str = "foreign-pending";
pub const IN_FLIGHT: &str = "inflight";
pub const OVER_GAS: &str = "over-gas";
pub const DATA_FEE: &str = "data-fee";
pub const FEES_UNREAD: &str = "fees-unread";
pub const PEN_HELD: &str = "pen-held";
pub const PEN_ELSEWHERE: &str = "pen-elsewhere";
pub const PEN_UNREAD: &str = "pen-unread";

const OURS: [(&str, &str); 10] = [
    (ONE_NODE, "E_ONE_NODE"),
    (OLD_RECEIPT, "E_CHAIN_LOG_INDEX"),
    (FOREIGN, "E_SEND_FOREIGN"),
    (IN_FLIGHT, "E_V_PRECHECK"),
    (OVER_GAS, "E_TX_OVER_GAS"),
    (DATA_FEE, "E_L1_FEE"),
    (FEES_UNREAD, "E_CHAIN_UNREAD"),
    (PEN_HELD, "E_STORE_LOCKED"),
    (PEN_ELSEWHERE, "E_STORE_OTHER_MACHINE"),
    (PEN_UNREAD, "E_STORE_OTHER_MACHINE"),
];

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Named {
    pub name: &'static str,
    pub token: Option<&'static str>,
}

pub fn named(f: &Fault) -> Named {
    let detail = f.detail();
    let first = detail.split(' ').next().unwrap_or_default();
    if let Some((_, name)) = OURS.iter().find(|(w, _)| *w == first) {
        return Named { name, token: None };
    }
    match ROWS.iter().find(|r| r.word == first) {
        Some(r) => Named { name: r.name, token: r.token },
        None => Named { name: f.name(), token: None },
    }
}

fn first_heard(w: &Why) -> Option<(&str, &rpc::Trouble)> {
    match w {
        Why::Node { node, trouble } => Some((node, trouble)),
        Why::Each(all) => all.iter().find_map(first_heard),
        Why::AtChain { why, .. } => first_heard(why),
        _ => None,
    }
}

fn behind(w: &Why) -> bool {
    match w {
        Why::Behind { .. } => true,
        Why::Each(all) => all.iter().any(behind),
        _ => false,
    }
}

pub fn fault_of(t: &Trouble) -> Fault {
    let r = row_of(t.code);
    let words = zikaron_anchor::trouble::said(&t.why);
    let text = format!("{} {words}", r.word);
    match t.code {
        Code::Disagree if behind(&t.why) => Fault::Unread(format!("{NOT_REACHED} {words}")),
        Code::Disagree => Fault::Disagree(text),
        Code::WrongChain => Fault::WrongChain(text),
        Code::NoEndpoint => Fault::Usage(text),
        Code::Unreachable | Code::NodeTls | Code::NodeTimeout | Code::ProxyUnreachable | Code::ProxyCredentialsMissing | Code::ProxyCredentialsRefused => Fault::Transport(text),
        Code::ContractRefused | Code::NodeRefused | Code::GasRefused => match first_heard(&t.why) {
            Some((node, heard)) => match fault::of_trouble(&NodeAt::new(node), heard.clone(), None) {
                Fault::Execution(d) => Fault::Execution(d),
                _ if t.code == Code::NodeRefused => Fault::Endpoint(text),
                _ => Fault::Execution(text),
            },
            None if t.code == Code::NodeRefused => Fault::Endpoint(text),
            None => Fault::Execution(text),
        },
        Code::InsufficientFunds | Code::NonceUsed | Code::AlreadyPending | Code::Underpriced | Code::GasTooLow => match first_heard(&t.why).map(|(node, heard)| fault::of_trouble(&NodeAt::new(node), heard.clone(), None)) {
            Some(f) if fault::reverted(&f) => f,
            _ => Fault::Execution(text),
        },
        _ => Fault::Endpoint(text),
    }
}

pub fn words(f: &Fault, zh: &str, en: &str) -> (String, String) {
    let detail = f.detail();
    let first = detail.split(' ').next().unwrap_or_default();
    let s = |z: String, e: String| (z, e);
    match first {
        NOT_REACHED => return s(format!("{zh} 节点尚未同步到该交易 · 请稍后重试"), format!("The nodes on {en} have not reached this transaction yet / Please retry later")),
        ONE_NODE => return s(format!("{zh} 只有一个节点返回结果,无法确认 · 请再添加一个节点"), format!("Only one node answered on {en} / Please add another node")),
        FOREIGN => return s("该钥有另一笔交易等待上链 · 请在其上链后重试".into(), "Another transaction from this key is waiting / Please retry after it confirms".into()),
        "funds" => return s(format!("{zh} 的 ETH 不足以支付 Gas 费 · 请先向该地址转入 ETH"), format!("Not enough ETH for gas on {en} / Please transfer ETH to this address first")),
        PEN_HELD => {
            let mut rest = detail.splitn(3, ' ').skip(1);
            let (pid, who) = (rest.next().unwrap_or("-"), rest.next().unwrap_or_default());
            return match pid {
                "-" => s(format!("只读:{who}"), format!("Read-only: {who}")),
                pid => s(format!("只读:{who}(进程 {pid})"), format!("Read-only: {who} (process {pid})")),
            };
        }
        PEN_ELSEWHERE => return s("此数据由另一台设备写入,本机只读".into(), "Another machine is writing to this data; read-only here".into()),
        PEN_UNREAD => return s("此版本无法读取写入者标记,本机只读".into(), "Writer mark unreadable by this version; read-only here".into()),
        OLD_RECEIPT => {
            let node = detail.split(' ').nth(1).unwrap_or(zh);
            return s(format!("{node} 缺少较早的交易记录 · 请更换节点"), format!("{node} has no record of older transactions / Please replace the node"));
        }
        _ => {}
    }
    match f {
        Fault::Disagree(_) => s(format!("{zh} 读数不一致 · 请检查或更换节点"), format!("The nodes disagree on {en} / Please check or replace a node")),
        Fault::LogIndex(_) => s("日志索引节点读取失败 · 请稍后重试".into(), "The log index node could not be read / Please retry later".into()),
        _ => s(format!("{zh} 读取失败 · 请检查 设置 › 网络"), format!("Failed to read {en} / Please check Settings › Network")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_code_of_the_snapshot_has_one_row_and_one_name_here() {
        assert_eq!(ROWS.map(|r| r.code), Code::ALL, "victim: a script that branches on the reason and meets one nobody listed");
        let mut words: Vec<&str> = ROWS.iter().map(|r| r.word).chain(OURS.iter().map(|(w, _)| *w)).chain([NOT_REACHED]).collect();
        let n = words.len();
        words.sort_unstable();
        words.dedup();
        assert_eq!(words.len(), n, "each word names one reason");
        for r in ROWS {
            assert!(r.name.starts_with("E_") && !["E_UNREACHABLE", "E_NODE_TIMEOUT", "E_NODE_TLS", "E_PROXY_UNREACHABLE", "E_NODE_REFUSED", "E_NODE_AUTH", "E_RATE_LIMITED", "E_ANSWER_NOT_JSON", "E_DISAGREE", "E_WRONG_CHAIN"].contains(&r.name), "{}: one of the ten folded into E_CHAIN_*", r.name);
        }
    }

    #[test]
    fn a_reason_goes_through_a_fault_and_comes_back_by_its_name() {
        for r in ROWS {
            let f = fault_of(&Trouble::text(r.code, "x"));
            assert_eq!(named(&f), Named { name: r.name, token: r.token }, "{:?} {f:?}", r.code);
        }
        let behind = fault_of(&Trouble::new(Code::Disagree, Why::Behind { node: "https://n.example".into(), lag: 6, high: 51 }));
        assert!(matches!(&behind, Fault::Unread(d) if d.contains("https://n.example")), "{behind:?}");
        assert_eq!(words(&behind, "Base", "Base").0, "Base 节点尚未同步到该交易 · 请稍后重试");
        assert_eq!(named(&Fault::Usage("x".into())).name, "E_CHAIN_USAGE");
    }

    #[test]
    fn a_home_written_elsewhere_is_said_as_that_and_not_as_the_network() {
        use chelek_seal::pen::{Holder, NoPen};
        let held = crate::kept::no_pen(&NoPen::Held(Holder { pid: Some(41), who: "command line".into(), since: None }));
        assert_eq!((named(&held).name, words(&held, "Base", "Base")), ("E_STORE_LOCKED", ("只读:command line(进程 41)".into(), "Read-only: command line (process 41)".into())), "victim: one told to look at their network while their other window is writing");
        let other = crate::kept::no_pen(&NoPen::OtherMachine("ab".repeat(16)));
        assert_eq!((named(&other).name, words(&other, "Base", "Base").0.as_str()), ("E_STORE_OTHER_MACHINE", "此数据由另一台设备写入,本机只读"));
    }

    #[test]
    fn a_token_that_refuses_with_the_words_of_a_short_balance_is_the_contract_s_refusal() {
        let heard = rpc::Trouble::Node(r#"{"code":3,"message":"execution reverted: insufficient balance"}"#.into());
        let f = fault_of(&Trouble::new(Code::InsufficientFunds, Why::Node { node: "https://n.example".into(), trouble: heard }));
        assert_eq!(named(&f).name, "E_CONTRACT_REFUSED", "victim: one whose token balance is short, told to buy ETH");
    }
}
