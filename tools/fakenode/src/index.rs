use std::sync::{Arc, Mutex};

use zikaron::cryptox::keccak256;
use zikaron_anchor::wire::W;

use crate::http::{Reply, Server};
use crate::node::{each_ask, log_json, Filter};
use crate::world::{FLog, World};

pub const HELD_BEFORE: [&str; 2] = ["Founded(bytes32,uint256,uint256,uint256,address,address)", "Swept(address,address,uint256)"];

pub const OURS: [&str; 36] = [
    "Proposed(uint256,address,bytes32,bytes32,uint256,uint256,bool)",
    "Objected(uint256,address)",
    "Finalized(uint256)",
    "Affirmed(uint256,address)",
    "Executed(uint256,address)",
    "Booked(address,uint256,uint256)",
    "Withdrawn(address,address,address,uint256)",
    "Transferred(address,address,uint256)",
    "SeatsApproved(address,address,uint256)",
    "SeatsHeld(address,address,uint256)",
    "Minted(address,uint256,address,uint256)",
    "Bound(address,address,address)",
    "FundingAccepted(address,address)",
    "ScheduleSet(uint256,uint256)",
    "IssueConsented(uint256,address)",
    "SuccessorSet(address)",
    "Appointed(address,uint32,string[])",
    "Dismissed(address,address)",
    "RetentionSet(address,uint16,uint256,uint32)",
    "Rescued(address,uint256)",
    "Paid(address,address,uint256)",
    "Pulled(address,address,uint256)",
    "Allowed(address,address,uint256)",
    "Funded(address)",
    "BidPlaced(uint256,address,address,uint256,uint256,address,uint256)",
    "Filled(uint256,address,address,uint256,uint256)",
    "Withdrawn(uint256,address,uint256)",
    "Restored(uint256,uint256,uint256)",
    "Subscribed(uint256,bytes32,address,uint256,uint256)",
    "Frozen(uint256,bytes32,address,address,uint256,uint256)",
    "Released(uint256,bytes32)",
    "Thawed(uint256,bytes32)",
    "Locked(uint256,bytes32,address,address,uint256,address,uint256)",
    "Collected(uint256,bytes32)",
    "Unlocked(uint256,bytes32)",
    "MintFired(uint256,bytes32)",
];

pub fn topic0(signature: &str) -> [u8; 32] {
    keccak256(signature.as_bytes())
}

#[derive(Clone, Debug, Default)]
pub struct Rules {
    pub events: Vec<[u8; 32]>,
    pub contracts: Vec<[u8; 20]>,
}

impl Rules {
    pub fn ours() -> Rules {
        Rules { events: HELD_BEFORE.iter().chain(&OURS).map(|s| topic0(s)).collect(), contracts: Vec::new() }
    }

    fn hold(&self, f: &Filter) -> bool {
        (!f.addresses.is_empty() && f.addresses.iter().all(|a| self.contracts.contains(a))) || f.topics.first().is_some_and(|k| !k.is_empty() && k.iter().all(|t| self.events.contains(t)))
    }
}

const UPSTREAM: u64 = 200_000;

struct Script {
    head: u64,
    step: u64,
    off: bool,
    strict: bool,
    without: Vec<[u8; 32]>,
    extra: Vec<FLog>,
    forged: Vec<([u8; 32], String)>,
    asked: Vec<(String, String)>,
}

enum Source {
    World(Arc<Mutex<World>>),
    Node(String),
}

pub struct Index {
    source: Source,
    rules: Rules,
    script: Mutex<Script>,
    server: Mutex<Option<Server>>,
}

fn held<T>(m: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

impl Index {
    pub fn start(world: &Arc<Mutex<World>>, head: u64, rules: Rules) -> Arc<Index> {
        Index::of(Source::World(world.clone()), head, rules)
    }

    pub fn over(node: &str, rules: Rules) -> Arc<Index> {
        Index::of(Source::Node(node.to_string()), u64::MAX, rules)
    }

    fn of(source: Source, head: u64, rules: Rules) -> Arc<Index> {
        let script = Script { head, step: 0, off: false, strict: false, without: Vec::new(), extra: Vec::new(), forged: Vec::new(), asked: Vec::new() };
        let index = Arc::new(Index { source, rules, script: Mutex::new(script), server: Mutex::new(None) });
        let me = Arc::downgrade(&index);
        *held(&index.server) = Some(Server::start(move |body| me.upgrade().map_or(Reply::Drop, |n| n.reply(body))));
        index
    }

    pub fn url(&self) -> String {
        held(&self.server).as_ref().map(Server::url).unwrap_or_default()
    }

    pub fn head(&self, at: u64) {
        held(&self.script).head = at;
    }

    pub fn climbs(&self, step: u64) {
        held(&self.script).step = step;
    }

    pub fn off(&self, off: bool) {
        held(&self.script).off = off;
    }

    pub fn refuses_what_it_does_not_hold(&self) {
        held(&self.script).strict = true;
    }

    pub fn leaves_out(&self, tx: [u8; 32]) {
        held(&self.script).without.push(tx);
    }

    pub fn adds(&self, l: FLog) {
        held(&self.script).extra.push(l);
    }

    pub fn forges(&self, kind: [u8; 32], log: &str) {
        held(&self.script).forged.push((kind, log.to_string()));
    }

    pub fn honest(&self) {
        held(&self.script).forged.clear();
    }

    pub fn asked(&self) -> Vec<(String, String)> {
        held(&self.script).asked.clone()
    }

    fn reply(&self, body: &str) -> Reply {
        if held(&self.script).off {
            return Reply::Drop;
        }
        each_ask(body, &mut |m, p| self.answer(m, p)).map_or(Reply::Status(400, "{}".into()), Reply::Json)
    }

    fn answer(&self, method: &str, params: &W) -> Result<String, String> {
        let mut s = held(&self.script);
        s.asked.push((method.to_string(), zikaron_anchor::wire::write(params)));
        let world = match &self.source {
            Source::World(w) => w,
            Source::Node(at) => return self.over_a_node(at, method, params, &s),
        };
        let w = held(world);
        match method {
            "eth_chainId" => Ok(format!("\"0x{:x}\"", w.chain)),
            "eth_blockNumber" => {
                let said = s.head;
                s.head += s.step;
                Ok(format!("\"0x{said:x}\""))
            }
            "eth_getLogs" => {
                let f = params.as_arr().and_then(<[W]>::first).and_then(Filter::of).ok_or_else(|| r#"{"code":-32602,"message":"invalid argument"}"#.to_string())?;
                if !self.rules.hold(&f) && (s.strict || f.to.saturating_sub(f.from) + 1 > UPSTREAM) {
                    return Err(r#"{"code":-32005,"message":"block range over 200000 blocks for a filter this index does not hold"}"#.into());
                }
                let rows: Vec<String> = w.logs.iter().filter(|l| !s.without.contains(&l.tx)).chain(&s.extra).filter(|l| l.block <= s.head && f.admits(l)).map(|l| log_json(&w, l)).collect();
                Ok(format!("[{}]", rows.join(",")))
            }
            _ => Err(r#"{"code":-32601,"message":"Method not found"}"#.into()),
        }
    }

    fn over_a_node(&self, at: &str, method: &str, params: &W, s: &Script) -> Result<String, String> {
        let gone = || r#"{"code":-32603,"message":"upstream"}"#.to_string();
        let forward = |params: &str| -> Result<W, String> {
            let body = format!("{{\"id\":1,\"jsonrpc\":\"2.0\",\"method\":\"{method}\",\"params\":{params}}}");
            crate::http::post(at, &body).and_then(|t| zikaron_anchor::wire::parse(t.as_bytes())).and_then(|w| w.member("result").cloned()).ok_or_else(gone)
        };
        match method {
            "eth_chainId" | "eth_blockNumber" => forward("[]").map(|w| zikaron_anchor::wire::write(&w)),
            "eth_getLogs" => {
                let f = params.as_arr().and_then(<[W]>::first).and_then(Filter::of).ok_or_else(|| r#"{"code":-32602,"message":"invalid argument"}"#.to_string())?;
                if !self.rules.hold(&f) && (s.strict || f.to.saturating_sub(f.from) + 1 > UPSTREAM) {
                    return Err(r#"{"code":-32005,"message":"block range over 200000 blocks for a filter this index does not hold"}"#.into());
                }
                let got = forward(&zikaron_anchor::wire::write(params))?;
                let left_out = |l: &W| l.member("transactionHash").and_then(W::as_str).and_then(zikaron::hexfmt::decode).is_some_and(|h| s.without.iter().any(|x| x[..] == h[..]));
                let rows: Vec<String> = got.as_arr().ok_or_else(gone)?.iter().filter(|l| !left_out(l)).map(zikaron_anchor::wire::write).chain(s.forged.iter().filter(|(k, _)| f.topics.first().is_some_and(|t| t.contains(k))).map(|(_, l)| l.clone())).collect();
                Ok(format!("[{}]", rows.join(",")))
            }
            _ => Err(r#"{"code":-32601,"message":"Method not found"}"#.into()),
        }
    }
}
