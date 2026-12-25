use std::collections::BTreeMap;

use zikaron::cryptox::keccak256;
use zikaron::hexfmt;

pub const MULTICALL3: [u8; 20] = [0xca, 0x11, 0xbd, 0xe0, 0x59, 0x77, 0xb3, 0x63, 0x11, 0x67, 0x02, 0x88, 0x62, 0xbe, 0x2a, 0x17, 0x39, 0x76, 0xca, 0x11];
pub const ORACLE: [u8; 20] = [0x42, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0f];

pub fn word(n: u64) -> Vec<u8> {
    let mut w = vec![0u8; 24];
    w.extend_from_slice(&n.to_be_bytes());
    w
}

#[derive(Clone, Debug)]
pub struct View {
    pub to: [u8; 20],
    pub data: Option<Vec<u8>>,
    pub from: u64,
    pub answer: Result<Vec<u8>, String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FLog {
    pub address: [u8; 20],
    pub topics: Vec<[u8; 32]>,
    pub data: Vec<u8>,
    pub block: u64,
    pub tx: [u8; 32],
    pub index: u64,
}

#[derive(Clone, Debug)]
pub struct FTx {
    pub nonce: u64,
    pub from: [u8; 20],
    pub to: Option<[u8; 20]>,
    pub value: u128,
    pub input: Vec<u8>,
    pub block: Option<u64>,
    pub ok: bool,
    pub max_fee: u64,
}

#[derive(Clone, Debug)]
pub struct World {
    pub chain: u64,
    pub top: u64,
    pub time0: u64,
    pub block_secs: u64,
    pub views: Vec<View>,
    pub code: BTreeMap<[u8; 20], (u64, Vec<u8>)>,
    pub balances: BTreeMap<[u8; 20], Vec<(u64, u128)>>,
    pub storage: BTreeMap<([u8; 20], [u8; 32]), [u8; 32]>,
    pub logs: Vec<FLog>,
    pub txs: BTreeMap<[u8; 32], FTx>,
    pub nonces: BTreeMap<[u8; 20], u64>,
    pub gas: Result<u64, String>,
    pub base_fee: u64,
    pub data_fee: u128,
    pub reverts: Vec<Vec<u8>>,
    pub emits: Vec<(Vec<u8>, FLog)>,
}

impl World {
    pub fn new(chain: u64, top: u64) -> World {
        World {
            chain,
            top,
            time0: 1_700_000_000,
            block_secs: 2,
            views: Vec::new(),
            code: BTreeMap::new(),
            balances: BTreeMap::new(),
            storage: BTreeMap::new(),
            logs: Vec::new(),
            txs: BTreeMap::new(),
            nonces: BTreeMap::new(),
            gas: Ok(50_000),
            base_fee: 1_000,
            data_fee: 0,
            reverts: Vec::new(),
            emits: Vec::new(),
        }
    }

    pub fn hash_of(&self, n: u64) -> [u8; 32] {
        keccak256(format!("block {} {n}", self.chain).as_bytes())
    }

    pub fn time_of(&self, n: u64) -> u64 {
        self.time0 + n * self.block_secs
    }

    pub fn view(&mut self, to: [u8; 20], data: &[u8], from: u64, answer: Vec<u8>) {
        self.code.entry(to).or_insert((0, vec![0x60]));
        self.views.push(View { to, data: Some(data.to_vec()), from, answer: Ok(answer) });
    }

    pub fn refuse(&mut self, to: [u8; 20], data: &[u8], from: u64, error: &str) {
        self.code.entry(to).or_insert((0, vec![0x60]));
        self.views.push(View { to, data: Some(data.to_vec()), from, answer: Err(error.to_string()) });
    }

    pub fn log(&mut self, address: [u8; 20], topics: &[[u8; 32]], data: &[u8], block: u64) -> [u8; 32] {
        self.code.entry(address).or_insert((0, vec![0x60]));
        let tx = keccak256(format!("log {} {block}", self.logs.len()).as_bytes());
        let index = self.logs.iter().filter(|l| l.block == block).count() as u64;
        self.logs.push(FLog { address, topics: topics.to_vec(), data: data.to_vec(), block, tx, index });
        self.txs.insert(tx, FTx { nonce: 0, from: [0xee; 20], to: Some(address), value: 0, input: Vec::new(), block: Some(block), ok: true, max_fee: 0 });
        tx
    }

    pub fn code_at(&self, who: &[u8; 20], block: u64) -> Vec<u8> {
        self.code.get(who).filter(|(from, _)| *from <= block).map(|(_, c)| c.clone()).unwrap_or_default()
    }

    pub fn balance_at(&self, who: &[u8; 20], block: u64) -> u128 {
        self.balances.get(who).map_or(10u128.pow(20), |rows| rows.iter().rev().find(|(b, _)| *b <= block).map_or(0, |(_, n)| *n))
    }

    pub fn call(&self, to: &[u8; 20], data: &[u8], block: u64) -> Result<Vec<u8>, String> {
        if *to == MULTICALL3 && !self.code_at(to, block).is_empty() && data.starts_with(&[0x82, 0xad, 0x56, 0xcb]) {
            return self.gathered(&data[4..], block).ok_or_else(|| REVERTED.to_string());
        }
        if *to == ORACLE && !self.code_at(to, block).is_empty() {
            return Ok([vec![0u8; 16], self.data_fee.to_be_bytes().to_vec()].concat());
        }
        self.views.iter().rev().find(|v| v.to == *to && v.from <= block && v.data.as_ref().is_none_or(|d| d == data)).map_or_else(|| Ok(Vec::new()), |v| v.answer.clone())
    }

    fn gathered(&self, b: &[u8], block: u64) -> Option<Vec<u8>> {
        let n = |at: usize| -> Option<usize> { usize::try_from(u64::from_be_bytes(b.get(at + 24..at + 32)?.try_into().ok()?)).ok() };
        let rows = n(0)?;
        let count = n(rows)?;
        let mut heads = Vec::new();
        let mut tails = Vec::new();
        for i in 0..count {
            let at = rows + 32 + n(rows + 32 + i * 32)?;
            let to: [u8; 20] = b.get(at + 12..at + 32)?.try_into().ok()?;
            let may_fail = n(at + 32)? == 1;
            let d = at + n(at + 64)?;
            let len = n(d)?;
            let (ok, out) = match self.call(&to, b.get(d + 32..d + 32 + len)?, block) {
                Ok(x) => (true, x),
                Err(e) => (false, data_in(&e)),
            };
            if !ok && !may_fail {
                return None;
            }
            heads.extend(word((count * 32 + tails.len()) as u64));
            tails.extend(word(u64::from(ok)));
            tails.extend(word(64));
            tails.extend(word(out.len() as u64));
            tails.extend_from_slice(&out);
            tails.resize(tails.len().next_multiple_of(32), 0);
        }
        Some([word(32), word(count as u64), heads, tails].concat())
    }

    pub fn mined_nonce(&self, who: &[u8; 20], block: u64) -> u64 {
        self.nonces.get(who).copied().unwrap_or(0) + self.txs.values().filter(|t| t.from == *who && t.block.is_some_and(|b| b <= block)).count() as u64
    }

    pub fn mine(&mut self, tx: &[u8; 32]) -> Option<u64> {
        let block = self.top + 1;
        let input = {
            let t = self.txs.get_mut(tx)?;
            if t.block.is_some() {
                return t.block;
            }
            t.block = Some(block);
            t.input.clone()
        };
        let reverts = self.reverts.contains(&input);
        if let Some(t) = self.txs.get_mut(tx) {
            t.ok = !reverts;
        }
        self.top = block;
        if !reverts {
            for (_, l) in self.emits.clone().into_iter().filter(|(i, _)| *i == input) {
                let index = self.logs.iter().filter(|x| x.block == block).count() as u64;
                self.logs.push(FLog { block, tx: *tx, index, ..l });
            }
        }
        Some(block)
    }
}

pub const REVERTED: &str = r#"{"code":3,"message":"execution reverted"}"#;

fn data_in(error: &str) -> Vec<u8> {
    zikaron_anchor::wire::parse(error.as_bytes()).and_then(|w| w.member("data").and_then(|d| d.as_str().and_then(hexfmt::decode))).unwrap_or_default()
}
