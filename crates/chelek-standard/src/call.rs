use crate::abi::{self, Val};
use crate::fault::{Fault, R};
use crate::hexes as order;
use crate::sol;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Call {
    pub to: String,
    pub data: Vec<u8>,
}

impl Call {
    pub fn hex(&self) -> String {
        order::hex_of(&self.data)
    }
}

pub fn with(f: sol::Fun, args: &[Val]) -> R<Vec<u8>> {
    let open = f.sig.find('(').ok_or_else(|| Fault::Abi(format!("{} 的签名不成形", f.name)))?;
    abi::fits(&f.sig[open..], args).map_err(|e| Fault::Abi(format!("{}:{}", f.name, e.detail())))?;
    let mut d = f.selector().to_vec();
    d.extend_from_slice(&abi::encode(args));
    Ok(d)
}

pub fn erc20_transfer(token: &str, to: &str, amount: &[u8; 32]) -> R<Call> {
    let data = with(
        sol::ERC20_TRANSFER,
        &[Val::Addr(order::addr_of("收件地址", to)?), Val::B32(*amount)],
    )?;
    Ok(Call { to: order::addr_norm("结算币", token)?, data })
}

pub fn erc20_approve(token: &str, spender: &str, amount: &[u8; 32]) -> R<Call> {
    let data = with(sol::ERC20_APPROVE, &[Val::Addr(order::addr_of("被授权人", spender)?), Val::B32(*amount)])?;
    Ok(Call { to: order::addr_norm("结算币", token)?, data })
}

pub const ROUTER_ITSELF: &str = "0x0000000000000000000000000000000000000002";

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Single {
    pub token_in: String,
    pub token_out: String,
    pub fee: u32,
    pub amount_in: [u8; 32],
}

fn single_head(s: &Single) -> R<(Val, Val)> {
    Ok((Val::Addr(order::addr_of("付出的币", &s.token_in)?), Val::Addr(order::addr_of("换得的币", &s.token_out)?)))
}

fn nonzero(amount: &[u8; 32]) -> R<()> {
    if amount.iter().all(|b| *b == 0) {
        return Err(Fault::Form("兑换的数额不许为零".into()));
    }
    Ok(())
}

pub fn uni_quote(quoter: &str, s: &Single) -> R<Call> {
    nonzero(&s.amount_in)?;
    let (a, b) = single_head(s)?;
    let data = with(sol::UNI_QUOTE, &[Val::Tuple(vec![a, b, Val::B32(s.amount_in), Val::u64(u64::from(s.fee)), Val::u64(0)])])?;
    Ok(Call { to: order::addr_norm("报价合约", quoter)?, data })
}

pub fn uni_quoted(out: &[u8]) -> R<([u8; 32], u64)> {
    let v = abi::decode(&abi::tuple_types(sol::UNI_QUOTE_RETURNS)?, out)?;
    let amount = v.first().ok_or_else(|| Fault::Abi("报价答缺数额".into()))?.word()?;
    let gas = v.get(3).ok_or_else(|| Fault::Abi("报价答缺估气".into()))?.word()?;
    let small = if gas[..24].iter().any(|b| *b != 0) { u64::MAX } else { u64::from_be_bytes(gas[24..].try_into().unwrap_or([0u8; 8])) };
    Ok((amount, small))
}

pub fn uni_swap_step(s: &Single, recipient: &str, min_out: &[u8; 32]) -> R<Vec<u8>> {
    nonzero(&s.amount_in)?;
    let (a, b) = single_head(s)?;
    with(sol::UNI_SWAP, &[Val::Tuple(vec![a, b, Val::u64(u64::from(s.fee)), Val::Addr(order::addr_of("收款人", recipient)?), Val::B32(s.amount_in), Val::B32(*min_out), Val::u64(0)])])
}

pub fn uni_unwrap_step(min_out: &[u8; 32], recipient: &str) -> R<Vec<u8>> {
    with(sol::UNI_UNWRAP, &[Val::B32(*min_out), Val::Addr(order::addr_of("收款人", recipient)?)])
}

pub fn uni_self_permit_step(token: &str, p: &Permit) -> R<Vec<u8>> {
    let (v, r, s) = permit_vrs(&p.sig)?;
    with(sol::UNI_SELF_PERMIT, &[Val::Addr(order::addr_of("币", token)?), Val::B32(p.value), Val::u64(p.deadline), Val::u64(v), Val::B32(r), Val::B32(s)])
}

pub fn uni_multicall(router: &str, deadline: u64, steps: Vec<Vec<u8>>) -> R<Call> {
    if steps.is_empty() {
        return Err(Fault::Form("路由的一笔至少要一步".into()));
    }
    let data = with(sol::UNI_MULTICALL, &[Val::u64(deadline), Val::Arr(steps.into_iter().map(Val::Bytes).collect())])?;
    Ok(Call { to: order::addr_norm("路由合约", router)?, data })
}

pub fn weth_deposit(weth: &str) -> R<Call> {
    Ok(Call { to: order::addr_norm("WETH", weth)?, data: view(sol::WETH_DEPOSIT)? })
}

pub fn weth_withdraw(weth: &str, amount: &[u8; 32]) -> R<Call> {
    nonzero(amount)?;
    Ok(Call { to: order::addr_norm("WETH", weth)?, data: with(sol::WETH_WITHDRAW, &[Val::B32(*amount)])? })
}

fn permit_vrs(sig: &[u8]) -> R<(u64, [u8; 32], [u8; 32])> {
    if sig.len() != 65 {
        return Err(Fault::Form(format!("permit 签名要 65 字节,给的是 {}", sig.len())));
    }
    let mut r = [0u8; 32];
    let mut s = [0u8; 32];
    r.copy_from_slice(&sig[..32]);
    s.copy_from_slice(&sig[32..64]);
    let v = match sig[64] {
        0 | 1 => u64::from(sig[64]) + 27,
        x => u64::from(x),
    };
    Ok((v, r, s))
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Permit {
    pub owner: String,
    pub spender: String,
    pub value: [u8; 32],
    pub deadline: u64,
    pub sig: Vec<u8>,
}

pub const PERMIT_TYPE: &str = "Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)";

pub fn permit_digest(domain: &[u8; 32], owner: &str, spender: &str, value: &[u8; 32], nonce: &[u8; 32], deadline: u64) -> R<[u8; 32]> {
    let mut body = chelek::seam::keccak256(PERMIT_TYPE.as_bytes()).to_vec();
    body.extend_from_slice(&abi::encode(&[Val::Addr(order::addr_of("授权人", owner)?), Val::Addr(order::addr_of("被授权人", spender)?), Val::B32(*value)]));
    body.extend_from_slice(&permit_nonce(nonce));
    body.extend_from_slice(&abi::encode(&[Val::u64(deadline)]));
    let mut pre = vec![0x19u8, 0x01];
    pre.extend_from_slice(domain);
    pre.extend_from_slice(&chelek::seam::keccak256(&body));
    Ok(chelek::seam::keccak256(&pre))
}

fn permit_nonce(nonce: &[u8; 32]) -> Vec<u8> {
    nonce.to_vec()
}

pub fn erc20_permit(token: &str, p: &Permit) -> R<Call> {
    let (v, r, s) = permit_vrs(&p.sig)?;
    let data = with(
        sol::ERC20_PERMIT,
        &[
            Val::Addr(order::addr_of("授权人", &p.owner)?),
            Val::Addr(order::addr_of("被授权人", &p.spender)?),
            Val::B32(p.value),
            Val::u64(p.deadline),
            Val::u64(v),
            Val::B32(r),
            Val::B32(s),
        ],
    )?;
    Ok(Call { to: order::addr_norm("结算币", token)?, data })
}

pub fn erc20_nonces(owner: &[u8; 20]) -> R<Vec<u8>> {
    with(sol::ERC20_NONCES, &[Val::Addr(*owner)])
}

pub fn view(f: sol::Fun) -> R<Vec<u8>> {
    with(f, &[])
}

pub fn erc20_balance_of(who: &[u8; 20]) -> R<Vec<u8>> {
    with(sol::ERC20_BALANCE_OF, &[Val::Addr(*who)])
}

pub fn feed_decimals() -> R<Vec<u8>> {
    with(sol::FEED_DECIMALS, &[])
}

pub fn feed_latest_round() -> R<Vec<u8>> {
    with(sol::FEED_LATEST_ROUND, &[])
}

pub fn erc20_allowance(owner: &[u8; 20], spender: &[u8; 20]) -> R<Vec<u8>> {
    with(sol::ERC20_ALLOWANCE, &[Val::Addr(*owner), Val::Addr(*spender)])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_call_whose_arguments_do_not_fit_its_signature_is_refused_by_name() {
        for few in [vec![], vec![Val::Addr([2; 20])]] {
            match with(sol::company::TRANSFER_SEATS, &few) {
                Err(Fault::Abi(why)) => assert!(why.contains("transferSeats"), "{why}"),
                other => panic!("an argument short is refused: {other:?}"),
            }
        }
        assert!(with(sol::company::TRANSFER_SEATS, &[Val::Addr([2; 20]), Val::u64(1)]).is_ok());
    }
}
