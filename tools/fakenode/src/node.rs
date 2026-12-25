use std::collections::BTreeSet;
use std::sync::{Arc, Mutex, MutexGuard};

use zikaron::hexfmt;
use zikaron_anchor::wire::{self, W};
use zikaron_anchor::{rlp, tx};

use crate::http::{Reply, Server};
use crate::world::{FLog, FTx, World};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Final {
    At(u64),
    Unknown,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Broadcast {
    Hold,
    Mine,
    MineSilently,
    Forget,
    Refuse(String),
}

struct Script {
    head: u64,
    step: u64,
    ceiling: u64,
    follows: bool,
    finalized: Final,
    width: Option<u64>,
    missing: BTreeSet<String>,
    lies: Vec<(String, String, String)>,
    no_receipts_before: u64,
    off: bool,
    slow: std::time::Duration,
    broadcast: Broadcast,
    pool: BTreeSet<[u8; 32]>,
    asked: Vec<(String, String)>,
}

type Hook = Box<dyn Fn(&str) + Send + Sync>;

pub struct Node {
    world: Arc<Mutex<World>>,
    script: Mutex<Script>,
    server: Mutex<Option<Server>>,
    hook: Mutex<Option<Hook>>,
}

impl Script {
    fn moves(&mut self, w: &mut World) {
        self.head = self.head.saturating_add(self.step).min(self.ceiling.max(self.head));
        w.top = w.top.max(self.head);
        if self.follows {
            self.head = w.top;
        }
    }
}

fn held<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

fn hex(b: &[u8]) -> String {
    format!("\"{}\"", hexfmt::encode(b))
}

fn quantity(n: u128) -> String {
    format!("\"0x{n:x}\"")
}

fn error(code: i64, message: &str) -> Result<String, String> {
    Err(format!("{{\"code\":{code},\"message\":\"{message}\"}}"))
}

pub(crate) fn log_json(w: &World, l: &FLog) -> String {
    let topics: Vec<String> = l.topics.iter().map(|t| hex(t)).collect();
    format!(
        "{{\"address\":{},\"blockHash\":{},\"blockNumber\":{},\"data\":{},\"logIndex\":{},\"removed\":false,\"topics\":[{}],\"transactionHash\":{},\"transactionIndex\":\"0x0\"}}",
        hex(&l.address),
        hex(&w.hash_of(l.block)),
        quantity(l.block.into()),
        hex(&l.data),
        quantity(l.index.into()),
        topics.join(","),
        hex(&l.tx)
    )
}

pub(crate) struct Filter {
    pub from: u64,
    pub to: u64,
    pub addresses: Vec<[u8; 20]>,
    pub topics: Vec<Vec<[u8; 32]>>,
}

impl Filter {
    pub(crate) fn of(w: &W) -> Option<Filter> {
        let n = |k: &str| w.member(k).and_then(tx::hex_qty);
        fn many<const N: usize>(w: Option<&W>) -> Option<Vec<[u8; N]>> {
            let one = |x: &W| -> Option<[u8; N]> { hexfmt::decode(x.as_str()?)?.try_into().ok() };
            match w {
                None => Some(Vec::new()),
                Some(x) if x.is_null() => Some(Vec::new()),
                Some(x) => match x.as_arr() {
                    Some(a) => a.iter().map(one).collect(),
                    None => Some(vec![one(x)?]),
                },
            }
        }
        let topics = match w.member("topics") {
            None => Vec::new(),
            Some(t) => t.as_arr()?.iter().map(|x| many::<32>(Some(x))).collect::<Option<_>>()?,
        };
        Some(Filter { from: n("fromBlock")?, to: n("toBlock")?, addresses: many::<20>(w.member("address"))?, topics })
    }

    pub(crate) fn admits(&self, l: &FLog) -> bool {
        (self.from..=self.to).contains(&l.block)
            && (self.addresses.is_empty() || self.addresses.contains(&l.address))
            && self.topics.iter().enumerate().all(|(i, any)| any.is_empty() || l.topics.get(i).is_some_and(|t| any.contains(t)))
    }
}

pub(crate) fn each_ask(body: &str, one: &mut dyn FnMut(&str, &W) -> Result<String, String>) -> Option<String> {
    let v = wire::parse(body.as_bytes())?;
    let mut answer = |q: &W| -> Option<String> {
        let id = wire::write(q.member("id")?);
        let none = W::of(wire::Body::Arr(Vec::new()));
        let got = one(q.member("method")?.as_str()?, q.member("params").unwrap_or(&none));
        Some(match got {
            Ok(r) => format!("{{\"id\":{id},\"jsonrpc\":\"2.0\",\"result\":{r}}}"),
            Err(e) => format!("{{\"error\":{e},\"id\":{id},\"jsonrpc\":\"2.0\"}}"),
        })
    };
    match v.as_arr() {
        Some(qs) => Some(format!("[{}]", qs.iter().map(&mut answer).collect::<Option<Vec<_>>>()?.join(","))),
        None => answer(&v),
    }
}

impl Node {
    pub fn start(world: &Arc<Mutex<World>>, head: u64) -> Arc<Node> {
        let script = Script {
            head,
            step: 0,
            ceiling: u64::MAX,
            follows: false,
            finalized: Final::At(head),
            width: None,
            missing: BTreeSet::new(),
            lies: Vec::new(),
            no_receipts_before: 0,
            off: false,
            slow: std::time::Duration::ZERO,
            broadcast: Broadcast::Mine,
            pool: BTreeSet::new(),
            asked: Vec::new(),
        };
        let node = Arc::new(Node { world: world.clone(), script: Mutex::new(script), server: Mutex::new(None), hook: Mutex::new(None) });
        let me = Arc::downgrade(&node);
        let server = Server::start(move |body| me.upgrade().map_or(Reply::Drop, |n| n.reply(body)));
        *held(&node.server) = Some(server);
        node
    }

    pub fn url(&self) -> String {
        held(&self.server).as_ref().map(Server::url).unwrap_or_default()
    }

    pub fn named(&self) -> String {
        held(&self.server).as_ref().map(Server::named).unwrap_or_default()
    }

    pub fn head(&self, at: u64) {
        held(&self.script).head = at;
    }

    pub fn climbs(&self, step: u64, ceiling: u64) {
        let mut s = held(&self.script);
        s.step = step;
        s.ceiling = ceiling;
    }

    pub fn follows(&self) {
        held(&self.script).follows = true;
    }

    pub fn finalized(&self, f: Final) {
        held(&self.script).finalized = f;
    }

    pub fn widest(&self, blocks: u64) {
        held(&self.script).width = Some(blocks);
    }

    pub fn lacks(&self, method: &str) {
        held(&self.script).missing.insert(method.to_string());
    }

    pub fn lies(&self, method: &str, containing: &str, result: &str) {
        held(&self.script).lies.push((method.into(), containing.into(), result.into()));
    }

    pub fn honest(&self) {
        let mut s = held(&self.script);
        s.lies.clear();
        s.missing.clear();
    }

    pub fn keeps_receipts_from(&self, block: u64) {
        held(&self.script).no_receipts_before = block;
    }

    pub fn off(&self, off: bool) {
        held(&self.script).off = off;
    }

    pub fn slow(&self, by: std::time::Duration) {
        held(&self.script).slow = by;
    }

    pub fn on_broadcast(&self, b: Broadcast) {
        held(&self.script).broadcast = b;
    }

    pub fn when_heard(&self, f: impl Fn(&str) + Send + Sync + 'static) {
        *held(&self.hook) = Some(Box::new(f));
    }

    pub fn asked(&self) -> Vec<(String, String)> {
        held(&self.script).asked.clone()
    }

    pub fn count(&self, method: &str) -> usize {
        held(&self.script).asked.iter().filter(|(m, _)| m == method).count()
    }

    pub fn forget_asked(&self) {
        held(&self.script).asked.clear();
    }

    pub fn holds(&self, tx: &[u8; 32]) -> bool {
        held(&self.script).pool.contains(tx)
    }

    pub fn mine(&self, tx: &[u8; 32]) -> Option<u64> {
        let at = held(&self.world).mine(tx);
        let mut s = held(&self.script);
        s.pool.remove(tx);
        if let Some(at) = at {
            s.head = s.head.max(at);
        }
        at
    }

    pub fn drop_pool(&self) {
        held(&self.script).pool.clear();
    }

    fn reply(&self, body: &str) -> Reply {
        if held(&self.script).off {
            return Reply::Drop;
        }
        let slow = held(&self.script).slow;
        if !slow.is_zero() {
            std::thread::sleep(slow);
        }
        let mut drops = false;
        let out = each_ask(body, &mut |m, p| self.answer(m, p, &mut drops));
        match out {
            _ if drops => Reply::Drop,
            Some(t) => Reply::Json(t),
            None => Reply::Status(400, "{}".into()),
        }
    }

    fn block_named(&self, s: &Script, w: Option<&W>) -> Result<u64, String> {
        let at = match w.and_then(W::as_str) {
            Some("latest" | "pending") => s.head,
            Some("finalized") => match s.finalized {
                Final::At(n) => n,
                Final::Unknown => return error(-32602, "invalid block tag").map(|_| 0),
            },
            _ => w.and_then(tx::hex_qty).ok_or_else(|| r#"{"code":-32602,"message":"invalid argument"}"#.to_string())?,
        };
        if at > s.head { error(-32000, "header not found").map(|_| 0) } else { Ok(at) }
    }

    fn answer(&self, method: &str, params: &W, drops: &mut bool) -> Result<String, String> {
        let text = wire::write(params);
        let mut s = held(&self.script);
        s.asked.push((method.to_string(), text.clone()));
        if s.missing.contains(method) {
            return error(-32601, "Method not found");
        }
        if let Some((_, _, r)) = s.lies.iter().find(|(m, c, _)| m == method && text.contains(c.as_str())) {
            return match r.strip_prefix("error:") {
                Some(e) => Err(e.to_string()),
                None => Ok(r.clone()),
            };
        }
        let empty: Vec<W> = Vec::new();
        let ps = params.as_arr().unwrap_or(&empty);
        let address = |w: Option<&W>| -> [u8; 20] { w.and_then(W::as_str).and_then(hexfmt::decode).and_then(|b| b.try_into().ok()).unwrap_or([0; 20]) };
        let hash = || -> [u8; 32] { ps.first().and_then(W::as_str).and_then(hexfmt::decode).and_then(|b| b.try_into().ok()).unwrap_or([0; 32]) };
        let mut w = held(&self.world);
        match method {
            "eth_chainId" => Ok(quantity(w.chain.into())),
            "eth_blockNumber" => {
                let said = s.head;
                s.moves(&mut w);
                Ok(quantity(said.into()))
            }
            "eth_getBlockByNumber" => {
                let n = match self.block_named(&s, ps.first()) {
                    Ok(n) => n,
                    Err(e) if e.contains("header not found") => return Ok("null".into()),
                    Err(e) => return Err(e),
                };
                Ok(format!(
                    "{{\"baseFeePerGas\":{},\"gasLimit\":\"0x1c9c380\",\"hash\":{},\"number\":{},\"parentHash\":{},\"timestamp\":{},\"transactions\":[]}}",
                    quantity(w.base_fee.into()),
                    hex(&w.hash_of(n)),
                    quantity(n.into()),
                    hex(&w.hash_of(n.wrapping_sub(1))),
                    quantity(w.time_of(n).into())
                ))
            }
            "eth_feeHistory" => Ok(r#"{"baseFeePerGas":["0x3e8","0x3e8"],"gasUsedRatio":[0.5],"oldestBlock":"0x1","reward":[["0x64"]]}"#.into()),
            "eth_getCode" => {
                let at = self.block_named(&s, ps.get(1))?;
                Ok(hex(&w.code_at(&address(ps.first()), at)))
            }
            "eth_getBalance" => {
                let at = self.block_named(&s, ps.get(1))?;
                Ok(quantity(w.balance_at(&address(ps.first()), at)))
            }
            "eth_getStorageAt" => {
                self.block_named(&s, ps.get(2))?;
                let slot: [u8; 32] = ps.get(1).and_then(W::as_str).and_then(hexfmt::decode).and_then(|b| b.try_into().ok()).unwrap_or([0; 32]);
                Ok(hex(w.storage.get(&(address(ps.first()), slot)).unwrap_or(&[0; 32])))
            }
            "eth_call" => {
                let at = self.block_named(&s, ps.get(1))?;
                let c = ps.first();
                let data = c.and_then(|c| c.member("data")).and_then(W::as_str).and_then(hexfmt::decode).unwrap_or_default();
                w.call(&address(c.and_then(|c| c.member("to"))), &data, at).map(|b| hex(&b))
            }
            "eth_estimateGas" => {
                self.block_named(&s, ps.get(1))?;
                w.gas.clone().map(|n| quantity(n.into()))
            }
            "eth_gasPrice" => Ok(quantity(w.base_fee.into())),
            "eth_getTransactionCount" => {
                let who = address(ps.first());
                let mined = w.mined_nonce(&who, s.head);
                let waiting = if ps.get(1).and_then(W::as_str) == Some("pending") { s.pool.iter().filter(|h| w.txs.get(*h).is_some_and(|t| t.from == who && t.block.is_none() && t.nonce >= mined)).count() as u64 } else { 0 };
                Ok(quantity((mined + waiting).into()))
            }
            "eth_getTransactionByHash" => {
                let h = hash();
                let known = w.txs.get(&h).filter(|t| t.block.is_some_and(|b| b <= s.head) || (t.block.is_none() && s.pool.contains(&h)));
                Ok(known.map_or("null".into(), |t| tx_json(&w, &h, t)))
            }
            "eth_getTransactionReceipt" => {
                let h = hash();
                s.moves(&mut w);
                let mined = w.txs.get(&h).and_then(|t| t.block.filter(|b| *b <= s.head && *b >= s.no_receipts_before).map(|b| (t, b)));
                Ok(mined.map_or("null".into(), |(t, b)| receipt_json(&w, &h, t, b)))
            }
            "eth_getLogs" => {
                let f = ps.first().and_then(Filter::of).ok_or_else(|| r#"{"code":-32602,"message":"invalid argument"}"#.to_string())?;
                if let Some(width) = s.width {
                    if f.to.saturating_sub(f.from) + 1 > width {
                        return Err(format!("{{\"code\":-32602,\"message\":\"query spans {} blocks, but only {width} are allowed for this request; narrow the block range\"}}", f.to - f.from + 1));
                    }
                }
                let rows: Vec<String> = w.logs.iter().filter(|l| l.block <= s.head && f.admits(l)).map(|l| log_json(&w, l)).collect();
                Ok(format!("[{}]", rows.join(",")))
            }
            "eth_getProof" => Ok(format!("{{\"accountProof\":[],\"address\":{},\"balance\":\"0x0\",\"storageHash\":{},\"storageProof\":[{{\"key\":\"0x0\",\"proof\":[\"0xf800\"],\"value\":\"0x1\"}}]}}", hex(&address(ps.first())), hex(&[7; 32]))),
            "eth_sendRawTransaction" => {
                let raw = ps.first().and_then(W::as_str).and_then(hexfmt::decode).unwrap_or_default();
                if let Some(f) = held(&self.hook).as_ref() {
                    f(&hexfmt::encode(&raw));
                }
                let how = s.broadcast.clone();
                if let Broadcast::Refuse(e) = &how {
                    return Err(e.clone());
                }
                let (h, t) = read_raw(&raw).ok_or_else(|| r#"{"code":-32000,"message":"rlp: value size exceeds available input length"}"#.to_string())?;
                let known = w.txs.get(&h).map(|t| t.block);
                if known.is_some_and(|b| b.is_some()) || t.nonce < w.mined_nonce(&t.from, u64::MAX) {
                    return error(-32000, "nonce too low");
                }
                if s.pool.contains(&h) {
                    return error(-32000, "already known");
                }
                if u128::from(t.max_fee) < u128::from(w.base_fee) {
                    return error(-32000, "max fee per gas less than block base fee");
                }
                let same: Vec<[u8; 32]> = s.pool.iter().filter(|x| w.txs.get(*x).is_some_and(|o| o.from == t.from && o.nonce == t.nonce)).copied().collect();
                if same.iter().any(|x| w.txs.get(x).is_some_and(|o| u128::from(t.max_fee) * 10 < u128::from(o.max_fee) * 11)) {
                    return error(-32000, "replacement transaction underpriced");
                }
                for x in same {
                    s.pool.remove(&x);
                }
                if how != Broadcast::Forget {
                    w.txs.insert(h, t);
                    s.pool.insert(h);
                }
                if matches!(how, Broadcast::Mine | Broadcast::MineSilently) {
                    if let Some(at) = w.mine(&h) {
                        s.pool.remove(&h);
                        s.head = s.head.max(at);
                    }
                }
                *drops = how == Broadcast::MineSilently;
                Ok(hex(&h))
            }
            _ => error(-32601, "Method not found"),
        }
    }
}

fn read_raw(raw: &[u8]) -> Option<([u8; 32], FTx)> {
    let t = tx::from_raw(raw)?;
    let items = rlp::decode_all(raw.get(1..)?)?;
    let cells = items.list()?;
    let value = cells.get(6)?.bytes()?.iter().fold(0u128, |n, b| (n << 8) | u128::from(*b));
    Some((t.hash, FTx { nonce: cells.get(1)?.u64()?, from: t.sender?, to: t.to, value, input: t.input, block: None, ok: true, max_fee: cells.get(3)?.u64()? }))
}

fn tx_json(w: &World, h: &[u8; 32], t: &FTx) -> String {
    let at = |f: &dyn Fn(u64) -> String| t.block.map_or("null".to_string(), f);
    format!(
        "{{\"blockHash\":{},\"blockNumber\":{},\"from\":{},\"hash\":{},\"input\":{},\"nonce\":{},\"to\":{},\"value\":{}}}",
        at(&|b| hex(&w.hash_of(b))),
        at(&|b| quantity(b.into())),
        hex(&t.from),
        hex(h),
        hex(&t.input),
        quantity(t.nonce.into()),
        t.to.map_or("null".into(), |a| hex(&a)),
        quantity(t.value)
    )
}

fn receipt_json(w: &World, h: &[u8; 32], t: &FTx, b: u64) -> String {
    let logs: Vec<String> = w.logs.iter().filter(|l| l.tx == *h).map(|l| log_json(w, l)).collect();
    let fee = if w.data_fee > 0 { format!("\"l1Fee\":{},", quantity(w.data_fee)) } else { String::new() };
    format!(
        "{{\"blockHash\":{},\"blockNumber\":{},\"contractAddress\":null,\"effectiveGasPrice\":\"0x3e8\",\"from\":{},\"gasUsed\":\"0xc350\",{fee}\"logs\":[{}],\"status\":{},\"to\":{},\"transactionHash\":{},\"transactionIndex\":\"0x0\"}}",
        hex(&w.hash_of(b)),
        quantity(b.into()),
        hex(&t.from),
        logs.join(","),
        quantity(u128::from(t.ok)),
        t.to.map_or("null".into(), |a| hex(&a)),
        hex(h)
    )
}

