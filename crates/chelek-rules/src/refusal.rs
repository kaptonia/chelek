use chelek_literals::contract::{known, CALL_FAILED};

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Inner {
    Refused(Box<Refusal>),
    Bytes(Vec<u8>),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Refusal {
    name: &'static str,
    inner: Option<(u64, Inner)>,
}

impl Refusal {
    pub fn named(name: &str) -> Option<Refusal> {
        known(name).filter(|n| *n != CALL_FAILED).map(|name| Refusal { name, inner: None })
    }

    pub fn of_call(index: u64, inner: Inner) -> Refusal {
        Refusal { name: CALL_FAILED, inner: Some((index, inner)) }
    }

    pub fn outer(&self) -> &'static str {
        self.name
    }

    pub fn inner(&self) -> Option<&(u64, Inner)> {
        self.inner.as_ref()
    }

    pub fn last(&self) -> Option<&'static str> {
        match &self.inner {
            None => Some(self.name),
            Some((_, Inner::Refused(r))) => r.last(),
            Some((_, Inner::Bytes(_))) => None,
        }
    }

    pub fn path(&self) -> Vec<String> {
        let mut out = vec![self.name.to_string()];
        match &self.inner {
            None => {}
            Some((i, Inner::Refused(r))) => {
                out.push(i.to_string());
                out.extend(r.path());
            }
            Some((i, Inner::Bytes(b))) => out.extend([i.to_string(), chelek::hexfmt::encode(b)]),
        }
        out
    }
}
