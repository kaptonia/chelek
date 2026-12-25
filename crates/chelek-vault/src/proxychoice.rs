pub use chelek_seal::machine::proxy::{NONE, SYSTEM};

pub fn choose(choice: &str, saved: Option<&str>) -> Result<String, crate::fault::Fault> {
    use crate::fault::{Fault, Known};
    let c = choice.trim();
    let shown_typed = chelek_net::proxy_text_shown(c).0;
    Ok(match c {
        SYSTEM | NONE => c.to_string(),
        typed => match chelek_net::proxy_of(typed) {
            Ok(mut p) => {
                let before = saved.and_then(|w| chelek_net::proxy_of(w).ok()).filter(|b| password_stays(b, &p));
                if let (Some(a), Some(b)) = (p.auth.as_mut(), before.and_then(|b| b.auth)) {
                    a.pass = b.pass;
                }
                p.written()
            }
            Err(chelek_net::NotAProxy::Credentials) => return Err(Fault::known(Known::SettingsShape, crate::lang::both_of(|| crate::lang::filln(crate::lang::Key::TailProxyCredentials, &[&shown_typed])))),
            Err(chelek_net::NotAProxy::Shape) => return Err(Fault::known(Known::SettingsShape, crate::lang::both_of(|| crate::lang::filln(crate::lang::Key::TailProxyShape, &[&shown_typed])))),
        },
    })
}

pub fn password_stays(saved: &chelek_net::Proxy, typed: &chelek_net::Proxy) -> bool {
    let same_proxy = (saved.kind, &saved.host, saved.port) == (typed.kind, &typed.host, typed.port);
    let same_user = match (&saved.auth, &typed.auth) {
        (Some(s), Some(t)) => s.user == t.user && s.pass.is_some() && t.pass.is_none(),
        _ => false,
    };
    typed.kind != chelek_net::Kind::Socks4 && same_proxy && same_user
}

pub fn shown(written: &str) -> String {
    chelek_net::proxy_text_shown(written).0
}
