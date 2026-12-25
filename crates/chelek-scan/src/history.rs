use chelek_chain::act::Doing;
use chelek_chain::fault::Fault as Unread;
use chelek_chain::logs::{self, Log, Topics};
use chelek_chain::{At, Net};
use chelek_standard::ask::Addr;
use chelek_standard::sol::Ev;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct When {
    pub block: u64,
    pub time: u64,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Span {
    pub from: u64,
    pub to: u64,
    pub gaps: Vec<(u64, u64)>,
    pub why: Option<Unread>,
}

impl Span {
    pub fn whole(&self) -> bool {
        self.gaps.is_empty()
    }
}

pub struct Told {
    pub logs: Vec<Log>,
    pub span: Span,
}

pub struct Asked<'a> {
    pub who: &'a [Addr],
    pub kinds: &'a [Ev],
    pub named: Option<(usize, Vec<[u8; 32]>)>,
    pub from: u64,
}

pub fn read(doing: &Doing, net: &Net, a: &Asked<'_>, at: At) -> Told {
    crate::mark::mark(crate::mark::FEATURE);
    let (from, to) = (a.from, at.block());
    let nothing = |why| Told { logs: Vec::new(), span: Span { from, to, gaps: vec![(from, to)], why: Some(why) } };
    if a.who.is_empty() || from > to {
        return Told { logs: Vec::new(), span: Span { from, to, ..Span::default() } };
    }
    let kinds: Vec<[u8; 32]> = a.kinds.iter().map(Ev::topic0).collect();
    let topics = Topics::of(&kinds).and_then(|t| match &a.named {
        Some((place, any)) => t.at(*place, any),
        None => Ok(t),
    });
    match topics.and_then(|t| logs::of(doing, net, a.who, &t, from, at, &mut |_| true)) {
        Ok(r) => Told { logs: r.logs, span: Span { from, to, gaps: r.gaps, why: None } },
        Err(f) => nothing(f),
    }
}
