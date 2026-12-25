use chelek_chain as a2;
use chelek_chain::endpoints::Table;
use chelek_chain::transport::Transport;
use chelek_literals::law;

use crate::abi::{self, Ty, Val};
use crate::call;
use crate::fault::{Fault, R};
use crate::hexes as order;
use crate::sol;

#[derive(Clone, Debug)]
pub struct Read<T> {
    pub value: T,
    pub agreement: &'static str,
    pub endpoints: usize,
}

fn wrap<T>(v: T, r: &a2::read::Reading) -> Read<T> {
    Read { value: v, agreement: r.agreement.word(), endpoints: r.endpoints }
}

fn call_at<T: Transport>(
    t: &T,
    table: &Table,
    to: &str,
    data: &[u8],
) -> R<(Vec<u8>, a2::read::Reading)> {
    crate::mark::mark(crate::mark::FEATURE);
    let (hex, r) = a2::read::call(t, table, to, &order::hex_of(data), a2::seam::TAG_LATEST)?;
    Ok((order::bytes_of("答", &hex)?, r))
}

pub fn has_code<T: Transport>(t: &T, table: &Table, addr: &str) -> R<bool> {
    let (code, _) = a2::read::code(t, table, addr, a2::seam::TAG_LATEST)?;
    Ok(!code.is_empty())
}

pub fn ahead_views<T: Transport>(t: &T, table: &Table, views: &[(String, Vec<u8>)]) {
    let calls: Vec<(String, String)> = views.iter().map(|(to, d)| (to.clone(), order::hex_of(d))).collect();
    a2::read::ahead_calls(t, table, None, &calls, a2::seam::TAG_LATEST);
}

pub fn ahead_decimals<T: Transport>(t: &T, table: &Table, tokens: &[String]) {
    let Ok(data) = call::view(sol::ERC20_DECIMALS) else { return };
    ahead_views(t, table, &tokens.iter().map(|k| (k.clone(), data.clone())).collect::<Vec<_>>());
}

pub fn ahead_erc20_balances<T: Transport>(t: &T, table: &Table, held: &[(String, String)]) {
    let views: Vec<(String, Vec<u8>)> = held.iter().filter_map(|(k, who)| Some((k.clone(), call::erc20_balance_of(&order::addr_of("谁", who).ok()?).ok()?))).collect();
    ahead_views(t, table, &views);
}

pub fn entered<T: Transport>(t: &T, table: &Table, a: &str) -> R<Read<bool>> {
    let data = call::with(sol::succession::ENTERED, &[Val::Addr(order::addr_of("钥", a)?)])?;
    let (out, r) = call_at(t, table, law::SUCCESSION_BOOK, &data)?;
    let v = abi::decode(&abi::tuple_types(sol::succession::ENTERED_OUT)?, &out)?;
    Ok(wrap(v.first().ok_or_else(|| Fault::Abi("簿的答是空的".into()))?.boolean()?, &r))
}

pub fn call_raw<T: Transport>(t: &T, table: &Table, to: &str, data: &[u8]) -> R<Read<Vec<u8>>> {
    let (out, r) = call_at(t, table, to, data)?;
    Ok(wrap(out, &r))
}

pub fn call_read<T: Transport>(
    t: &T,
    table: &Table,
    to: &str,
    data: &[u8],
    tys: &[Ty],
) -> R<Read<Vec<Val>>> {
    let (out, r) = call_at(t, table, to, data)?;
    Ok(wrap(abi::decode(tys, &out)?, &r))
}

pub fn erc20_balance<T: Transport>(
    t: &T,
    table: &Table,
    token: &str,
    who: &str,
) -> R<Read<[u8; 32]>> {
    let data = call::erc20_balance_of(&order::addr_of("谁", who)?)?;
    let (out, r) = call_at(t, table, token, &data)?;
    if out.is_empty() {
        return Err(Fault::Abi(format!("{token} 上没有合约。请核对该代币的地址")));
    }
    let v = abi::decode(&abi::tuple_types(sol::src_abi::IERC20_BALANCE_OF_RETURNS)?, &out)?;
    Ok(wrap(v[0].word()?, &r))
}

pub fn erc20_allowance<T: Transport>(
    t: &T,
    table: &Table,
    token: &str,
    owner: &str,
    spender: &str,
) -> R<Read<[u8; 32]>> {
    let data = call::erc20_allowance(
        &order::addr_of("授权人", owner)?,
        &order::addr_of("被授权人", spender)?,
    )?;
    let (out, r) = call_at(t, table, token, &data)?;
    let v = abi::decode(&[Ty::Uint], &out)?;
    Ok(wrap(v[0].word()?, &r))
}

pub fn erc20_decimals<T: Transport>(t: &T, table: &Table, token: &str) -> Option<u64> {
    call_read(t, table, token, &call::view(sol::ERC20_DECIMALS).ok()?, &[Ty::Uint]).ok()?.value.first()?.small().ok().filter(|d| *d <= u64::from(chelek_literals::units::DECIMALS_MAX))
}

pub fn side_decimals<T: Transport>(t: &T, table: &Table, token: &str) -> Option<u64> {
    static KEPT: std::sync::Mutex<Vec<(String, u64)>> = std::sync::Mutex::new(Vec::new());
    let key = token.trim().to_ascii_lowercase();
    if let Some(d) = KEPT.lock().ok().and_then(|k| k.iter().find(|(a, _)| *a == key).map(|(_, d)| *d)) {
        return Some(d);
    }
    let d = erc20_decimals(t, table, &key)?;
    if let Ok(mut k) = KEPT.lock() {
        k.push((key, d));
    }
    Some(d)
}

pub fn reverted(e: &Fault) -> bool {
    matches!(e, Fault::Chain { token, detail } if a2::fault::reverted_word(token, detail))
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum TokenProbe {
    NoCode,
    Decimals { decimals: u8, single: bool },
    NoDecimals,
    Unreachable(String),
}

pub fn token_probe<T: Transport>(t: &T, table: &Table, token: &str) -> TokenProbe {
    match a2::read::code(t, table, token, a2::seam::TAG_LATEST) {
        Err(e) => return TokenProbe::Unreachable(format!("{}:{}", e.name(), e.detail())),
        Ok((code, _)) if code.is_empty() => return TokenProbe::NoCode,
        Ok(_) => {}
    }
    let data = match call::view(sol::ERC20_DECIMALS) {
        Ok(d) => d,
        Err(e) => return TokenProbe::Unreachable(format!("{}:{}", e.name(), e.detail())),
    };
    match call_read(t, table, token, &data, &[Ty::Uint]) {
        Ok(r) => match r.value.first().and_then(|v| v.small().ok()).filter(|d| *d <= u64::from(chelek_literals::units::DECIMALS_MAX)) {
            Some(d) => TokenProbe::Decimals { decimals: d as u8, single: r.agreement == "single" },
            None => TokenProbe::NoDecimals,
        },
        Err(e) if matches!(e, Fault::Abi(_)) || reverted(&e) => TokenProbe::NoDecimals,
        Err(e) => TokenProbe::Unreachable(format!("{}:{}", e.name(), e.detail())),
    }
}

pub fn permit_facts<T: Transport>(t: &T, table: &Table, token: &str, owner: &str) -> R<Option<([u8; 32], [u8; 32])>> {
    let no = |e: &Fault| matches!(e, Fault::Abi(_)) || reverted(e);
    let domain = match call_read(t, table, token, &call::view(sol::ERC20_DOMAIN_SEPARATOR)?, &[Ty::B32]) {
        Ok(r) => r.value[0].word()?,
        Err(e) if no(&e) => return Ok(None),
        Err(e) => return Err(e),
    };
    let nonce = match call_read(t, table, token, &call::erc20_nonces(&order::addr_of("授权人", owner)?)?, &[Ty::Uint]) {
        Ok(r) => r.value[0].word()?,
        Err(e) if no(&e) => return Ok(None),
        Err(e) => return Err(e),
    };
    Ok(Some((domain, nonce)))
}
