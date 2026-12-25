use crate::check::Collision;
use crate::literals as lit;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Why {
    CommonStandard,
    ThisFamilysLaw,
    SuccessionBook,
    OneProtocol,
    NoProductName,
}

impl Why {
    pub const fn name(self) -> &'static str {
        match self {
            Why::CommonStandard => "common-standard",
            Why::ThisFamilysLaw => "this-familys-law",
            Why::SuccessionBook => "succession-book",
            Why::OneProtocol => "one-protocol",
            Why::NoProductName => "no-product-name",
        }
    }
}

pub const SHARED: &[(&str, Why)] = &[
    (lit::EIP712_DIGEST_PREFIX, Why::CommonStandard),
    (lit::PROXY_INITCODE_PREFIX, Why::CommonStandard),
    (lit::PROXY_INITCODE_SUFFIX, Why::CommonStandard),
    (lit::DOMAIN_VERSION, Why::CommonStandard),
    (lit::KIND_ABI, Why::CommonStandard),
    (lit::PROPOSAL_FILE, Why::CommonStandard),
    (lit::DOC_CHARTER, Why::ThisFamilysLaw),
    (lit::DOC_PROPOSAL, Why::ThisFamilysLaw),
    (lit::COMPANY_VIEWS[0], Why::ThisFamilysLaw),
    (lit::COMPANY_VIEWS[1], Why::ThisFamilysLaw),
    (lit::COMPANY_VIEWS[2], Why::ThisFamilysLaw),
    (lit::COMPANY_VIEWS[3], Why::ThisFamilysLaw),
    (lit::ABI_FILES[0], Why::ThisFamilysLaw),
    (lit::ABI_FILES[1], Why::ThisFamilysLaw),
    (lit::ABI_FILES[5], Why::SuccessionBook),
    ("casepost/1", Why::OneProtocol),
    ("casepost/1 key", Why::OneProtocol),
    ("casepost/1 binding", Why::OneProtocol),
    ("zikaron.face/1", Why::OneProtocol),
    ("zikaron:", Why::OneProtocol),
    ("zikaron-consent:", Why::OneProtocol),
    (".lock", Why::NoProductName),
    (".writer-mark", Why::NoProductName),
    (".mirror", Why::NoProductName),
    ("notify.log", Why::NoProductName),
    ("updates", Why::NoProductName),
    ("cli-credential-", Why::NoProductName),
    ("real-notify", Why::NoProductName),
];

pub fn why(literal: &str) -> Option<Why> {
    SHARED.iter().find(|(l, _)| *l == literal).map(|(_, w)| *w)
}

pub fn split(own: &str, found: Vec<Collision>) -> (Vec<Collision>, Vec<(Collision, Why)>) {
    let mut apart = Vec::new();
    let mut allowed = Vec::new();
    for c in found.into_iter().filter(|c| c.families.iter().any(|f| f == own)) {
        match why(&c.literal) {
            Some(w) => allowed.push((c, w)),
            None => apart.push(c),
        }
    }
    (apart, allowed)
}
