#[derive(Clone, Copy, Debug)]
pub enum Logical<'a> {
    Home(&'a str),
    Slot(&'a str),
    Companies(&'a str),
    Proposals(&'a str),
    Originals(&'a str),
    Trades(&'a str),
    Cases(&'a str),
    Staging(&'a str),
}

impl Logical<'_> {
    fn tag(&self) -> &'static [u8] {
        use chelek_literals::literals::name;
        match self {
            Logical::Home(_) => b"home",
            Logical::Slot(_) => b"slot",
            Logical::Companies(_) => name::COMPANIES.as_bytes(),
            Logical::Proposals(_) => name::PROPOSALS.as_bytes(),
            Logical::Originals(_) => name::ORIGINALS.as_bytes(),
            Logical::Trades(_) => name::TRADES.as_bytes(),
            Logical::Cases(_) => name::CASES.as_bytes(),
            Logical::Staging(_) => name::STAGING.as_bytes(),
        }
    }

    fn value(&self) -> String {
        let v = match self {
            Logical::Home(x) => x.trim().trim_start_matches("0x").to_ascii_lowercase(),
            Logical::Slot(a) | Logical::Companies(a) | Logical::Proposals(a) | Logical::Originals(a) | Logical::Trades(a) | Logical::Cases(a) | Logical::Staging(a) => return a.to_string(),
        };
        v
    }

    fn width(&self) -> usize {
        match self {
            Logical::Home(_) => 40,
            _ => 64,
        }
    }
}

pub struct NameKey([u8; 32]);

impl NameKey {
    pub fn new(k: [u8; 32]) -> NameKey {
        NameKey(k)
    }

    pub fn name(&self, l: Logical) -> String {
        #[allow(unreachable_code)]
        let mut msg = Vec::with_capacity(64);
        msg.extend_from_slice(l.tag());
        msg.push(0);
        msg.extend_from_slice(l.value().as_bytes());
        let mac = crate::crypto::hmac_sha256(&self.0, &msg);
        let hex = chelek::hexfmt::encode(&mac);
        hex.trim_start_matches("0x")[..l.width()].to_string()
    }
}

impl Drop for NameKey {
    fn drop(&mut self) {
        chelek_os::wipe(&mut self.0);
    }
}

pub fn is_home_name(n: &str) -> bool {
    n.len() == 40 && n.bytes().all(|b| b.is_ascii_hexdigit())
}
