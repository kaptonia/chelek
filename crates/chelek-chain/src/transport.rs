use crate::fault::{Fault, R};

pub trait Transport: Sync + Send + Clone + 'static {}

pub use chelek_net::Choice;

#[derive(Clone, Copy, Debug, Default)]
pub struct Http;

impl Transport for Http {}

#[derive(Clone, Copy, Debug, Default)]
pub struct Auto;

impl Auto {
    pub fn web_roots() -> R<Auto> {
        crate::nodes::wire()?;
        Ok(Auto)
    }
}

impl Transport for Auto {}

pub fn choice_of(text: &str) -> R<Choice> {
    match text.trim() {
        "system" => Ok(Choice::System),
        "none" => Ok(Choice::Off),
        typed => chelek_net::proxy_of(typed).map(Choice::Manual).map_err(|why| {
            let word = match why {
                chelek_net::NotAProxy::Shape => "shape",
                chelek_net::NotAProxy::Credentials => "credentials",
            };
            Fault::Usage(format!("{word} 出路只收 system、none 或 http、https、socks5、socks4 的 协议://[用户[:口令]@]主机:端口,给的那一串 {} 字节读不成", typed.len()))
        }),
    }
}

pub fn choice_word(c: &Choice) -> String {
    match c {
        Choice::System => "system".into(),
        Choice::Off => "none".into(),
        Choice::Manual(p) => p.spelled(),
    }
}

pub fn set_way(c: Choice) {
    zikaron_send::node::take_machine_route(Some(&choice_word(&c)));
}
