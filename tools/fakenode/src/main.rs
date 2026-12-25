#![forbid(unsafe_code)]

use std::io::{BufRead, Write};
use std::sync::{Arc, Mutex};

use fakenode::{topic0, Broadcast, Final, Index, Json, Node, Rules, World};
use zikaron::hexfmt;

const USAGE: &str = "chelek-fakenode <scene.json>: stands up the nodes and the log index of the scene, prints one line of JSON, then takes one order a line until its input closes
  node N head B | node N climbs STEP CEILING | node N final B|unknown | node N off on|yes | node N broadcast hold|mine|silent|forget | node N follows
  index head B | index climbs STEP | index off yes|no
  chelek-fakenode --over <node>: a log index over that node; orders: leave-out TX | forge EVENT LOG | honest | off yes|no | asked METHOD
  gas N | nonce ADDRESS N | balance ADDRESS BLOCK N | view TO DATA FROM ANSWER | mine TX | mined | count METHOD | asked METHOD";

fn number(w: Option<&Json>) -> Option<u64> {
    w.and_then(Json::as_u64)
}

fn text(w: Option<&Json>) -> Option<&str> {
    w.and_then(Json::as_str)
}

fn fixed<const N: usize>(s: &str) -> Option<[u8; N]> {
    hexfmt::decode(s)?.try_into().ok()
}

fn list<'a>(w: &'a Json, k: &str) -> &'a [Json] {
    w.member(k).and_then(Json::as_arr).unwrap_or(&[])
}

fn word(s: &str) -> Option<[u8; 32]> {
    if s.contains('(') { Some(topic0(s)) } else { fixed(s) }
}

fn broadcast(s: &str) -> Option<Broadcast> {
    Some(match s {
        "hold" => Broadcast::Hold,
        "mine" => Broadcast::Mine,
        "silent" => Broadcast::MineSilently,
        "forget" => Broadcast::Forget,
        _ => return None,
    })
}

struct Scene {
    world: Arc<Mutex<World>>,
    nodes: Vec<Arc<Node>>,
    index: Option<Arc<Index>>,
    logs: Vec<[u8; 32]>,
}

fn set_up(s: &Json) -> Option<Scene> {
    let heads: Vec<u64> = list(s, "nodes").iter().map(|n| number(n.member("head"))).collect::<Option<_>>()?;
    let mut w = World::new(number(s.member("chain"))?, heads.iter().copied().max()?);
    for c in list(s, "code") {
        w.code.insert(fixed(c.as_str()?)?, (0, vec![0x60]));
    }
    for v in list(s, "views") {
        let (to, data, from) = (fixed(text(v.member("to"))?)?, hexfmt::decode(text(v.member("data"))?)?, number(v.member("from")).unwrap_or(0));
        match (text(v.member("answer")), text(v.member("refuse"))) {
            (Some(a), _) => w.view(to, &data, from, hexfmt::decode(a)?),
            (None, Some(e)) => w.refuse(to, &data, from, e),
            _ => return None,
        }
    }
    let mut logs = Vec::new();
    for l in list(s, "logs") {
        let topics: Vec<[u8; 32]> = list(l, "topics").iter().map(|t| word(t.as_str()?)).collect::<Option<_>>()?;
        logs.push(w.log(fixed(text(l.member("at"))?)?, &topics, &hexfmt::decode(text(l.member("data")).unwrap_or("0x"))?, number(l.member("block"))?));
    }
    for t in list(s, "carried") {
        let tx = logs.get(usize::try_from(number(t.member("log"))?).ok()?)?;
        let held = w.txs.get_mut(tx)?;
        held.to = Some(fixed(text(t.member("to"))?)?);
        held.input = hexfmt::decode(text(t.member("input"))?)?;
    }
    if let Some(g) = number(s.member("gas")) {
        w.gas = Ok(g);
    }
    if let Some(f) = number(s.member("dataFee")) {
        w.data_fee = f.into();
        w.code.insert(fakenode::ORACLE, (0, vec![0x60]));
    }
    let world = Arc::new(Mutex::new(w));
    let nodes: Vec<Arc<Node>> = heads.iter().map(|h| Node::start(&world, *h)).collect();
    for (n, spec) in nodes.iter().zip(list(s, "nodes")) {
        if let Some(f) = number(spec.member("final")) {
            n.finalized(Final::At(f));
        }
        if let Some(b) = number(spec.member("width")) {
            n.widest(b);
        }
        if let Some(b) = text(spec.member("broadcast")) {
            n.on_broadcast(broadcast(b)?);
        }
        if spec.member("follows").is_some() {
            n.follows();
        }
        for l in list(spec, "lies") {
            let l = l.as_arr()?;
            n.lies(l.first()?.as_str()?, l.get(1)?.as_str()?, l.get(2)?.as_str()?);
        }
    }
    let index = s.member("index").filter(|i| !i.is_null()).and_then(|i| number(i.member("head"))).map(|h| Index::start(&world, h, Rules::ours()));
    Some(Scene { world, nodes, index, logs })
}

fn order(s: &Scene, line: &str) -> Option<String> {
    let w: Vec<&str> = line.split_whitespace().collect();
    let n = |x: &str| x.parse::<u64>().ok();
    let done = || Some("{\"ok\":true}".to_string());
    let world = || s.world.lock().unwrap_or_else(|e| e.into_inner());
    match w.as_slice() {
        ["node", i, rest @ ..] => {
            let node = s.nodes.get(i.parse::<usize>().ok()?)?;
            match rest {
                ["head", b] => node.head(n(b)?),
                ["climbs", a, b] => node.climbs(n(a)?, n(b)?),
                ["final", "unknown"] => node.finalized(Final::Unknown),
                ["final", b] => node.finalized(Final::At(n(b)?)),
                ["off", x] => node.off(*x == "yes"),
                ["broadcast", x] => node.on_broadcast(broadcast(x)?),
                ["follows"] => node.follows(),
                _ => return None,
            }
            done()
        }
        ["index", rest @ ..] => {
            let index = s.index.as_ref()?;
            match rest {
                ["head", b] => index.head(n(b)?),
                ["climbs", a] => index.climbs(n(a)?),
                ["off", x] => index.off(*x == "yes"),
                _ => return None,
            }
            done()
        }
        ["gas", g] => {
            world().gas = Ok(n(g)?);
            done()
        }
        ["nonce", a, x] => {
            world().nonces.insert(fixed(a)?, n(x)?);
            done()
        }
        ["balance", a, b, x] => {
            world().balances.entry(fixed(a)?).or_default().push((n(b)?, x.parse().ok()?));
            done()
        }
        ["view", to, data, from, answer] => {
            world().view(fixed(to)?, &hexfmt::decode(data)?, n(from)?, hexfmt::decode(answer)?);
            done()
        }
        ["mine", tx] => {
            let h: [u8; 32] = fixed(tx)?;
            let at = s.nodes.iter().find(|n| n.holds(&h)).and_then(|n| n.mine(&h))?;
            Some(format!("{{\"block\":{at},\"ok\":true}}"))
        }
        ["undo", tx] => {
            world().txs.get_mut(&fixed::<32>(tx)?)?.ok = false;
            done()
        }
        ["mined"] => {
            let seeded = s.logs.len();
            let all = world().txs.values().filter(|t| t.block.is_some()).count();
            Some(format!("{{\"count\":{},\"ok\":true}}", all - seeded))
        }
        ["count", method] => Some(format!("{{\"counts\":[{}],\"ok\":true}}", s.nodes.iter().map(|n| n.count(method).to_string()).collect::<Vec<_>>().join(","))),
        ["asked", method] => {
            let rows: Vec<String> = s.nodes.iter().flat_map(|n| n.asked()).filter(|(m, _)| m == method).map(|(_, p)| p).collect();
            Some(format!("{{\"asked\":[{}],\"ok\":true}}", rows.join(",")))
        }
        _ => None,
    }
}

fn say(line: &str) {
    let mut o = std::io::stdout();
    let _ = writeln!(o, "{line}").and_then(|()| o.flush());
}

fn over(node: &str) {
    let index = Index::over(node, Rules::ours());
    say(&format!("{{\"index\":\"{}\",\"ok\":true}}", index.url()));
    let order = |line: &str| -> Option<String> {
        let w: Vec<&str> = line.splitn(3, ' ').collect();
        match w.as_slice() {
            ["leave-out", tx] => index.leaves_out(fixed(tx)?),
            ["forge", kind, log] => index.forges(word(kind)?, log),
            ["honest"] => index.honest(),
            ["off", x] => index.off(*x == "yes"),
            ["asked", method] => {
                let rows: Vec<String> = index.asked().into_iter().filter(|(m, _)| m == method).map(|(_, p)| p).collect();
                return Some(format!("{{\"asked\":[{}],\"ok\":true}}", rows.join(",")));
            }
            _ => return None,
        }
        Some("{\"ok\":true}".into())
    };
    for line in std::io::stdin().lock().lines().map_while(Result::ok).filter(|l| !l.trim().is_empty()) {
        say(&order(line.trim()).unwrap_or_else(|| "{\"ok\":false}".into()));
    }
}

fn main() {
    let argv: Vec<String> = std::env::args().skip(1).collect();
    if let [flag, node] = argv.as_slice() {
        if flag == "--over" {
            return over(node);
        }
    }
    let Some(at) = std::env::args().nth(1) else {
        eprintln!("{USAGE}");
        std::process::exit(2);
    };
    let scene = std::fs::read(&at).ok().and_then(|b| zikaron_anchor::wire::parse(&b)).and_then(|v| set_up(&v));
    let Some(s) = scene else {
        eprintln!("chelek-fakenode: {at} does not read as a scene\n{USAGE}");
        std::process::exit(2);
    };
    let q = |x: &str| format!("\"{x}\"");
    let urls: Vec<String> = s.nodes.iter().enumerate().map(|(i, n)| q(&if i % 2 == 0 { n.url() } else { n.named() })).collect();
    let logs: Vec<String> = s.logs.iter().map(|t| q(&hexfmt::encode(t))).collect();
    say(&format!("{{\"index\":{},\"logs\":[{}],\"nodes\":[{}],\"ok\":true}}", s.index.as_ref().map_or("null".into(), |i| q(&i.url())), logs.join(","), urls.join(",")));
    for line in std::io::stdin().lock().lines().map_while(Result::ok).filter(|l| !l.trim().is_empty()) {
        say(&order(&s, &line).unwrap_or_else(|| "{\"ok\":false}".into()));
    }
}
