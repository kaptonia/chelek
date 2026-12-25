#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Fault {
    Form(String),
    Upstream { token: String, detail: String },
}

impl Fault {
    pub fn name(&self) -> String {
        match self {
            Fault::Form(_) => "E_A3_FORM".into(),
            Fault::Upstream { token, .. } => token.clone(),
        }
    }
    pub fn detail(&self) -> String {
        match self {
            Fault::Form(s) => s.clone(),
            Fault::Upstream { detail, .. } => detail.clone(),
        }
    }
}

impl From<chelek_chain::fault::Fault> for Fault {
    fn from(f: chelek_chain::fault::Fault) -> Fault {
        Fault::Upstream { token: f.name().to_string(), detail: f.detail() }
    }
}

impl From<chelek_standard::fault::Fault> for Fault {
    fn from(f: chelek_standard::fault::Fault) -> Fault {
        Fault::Upstream { token: f.name(), detail: f.detail() }
    }
}

pub type R<T> = Result<T, Fault>;
