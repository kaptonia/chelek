use chelek_chain::fault::Fault as Unread;
use chelek_chain::multi::{self, Ask};
use chelek_chain::view::{Revert, Said};
use chelek_chain::{At, Net};
use chelek_literals::gas::{self, View};
use chelek_literals::u256::U256;
use chelek_proposal::{Call, Minted};
use chelek_rules::read::Read;

use crate::abi::{self, Val};
use crate::call;
use crate::fault::{Fault, R};
use crate::sol::Fun;

pub type Addr = [u8; 20];

pub trait Given {
    fn val(self) -> Val;
}

impl Given for Addr {
    fn val(self) -> Val {
        Val::Addr(self)
    }
}

impl Given for [u8; 32] {
    fn val(self) -> Val {
        Val::B32(self)
    }
}

impl Given for U256 {
    fn val(self) -> Val {
        Val::U256(self.to_be())
    }
}

impl Given for u64 {
    fn val(self) -> Val {
        Val::u64(self)
    }
}

impl Given for &[[u8; 32]; 40] {
    fn val(self) -> Val {
        Val::Tuple(self.iter().map(|w| Val::B32(*w)).collect())
    }
}

macro_rules! small {
    ($($t:ty),+) => {$(
        impl Given for $t {
            fn val(self) -> Val {
                Val::u64(u64::from(self))
            }
        }
    )+};
}

small!(u16, u32);

impl Given for String {
    fn val(self) -> Val {
        Val::Str(self)
    }
}

impl Given for Vec<u8> {
    fn val(self) -> Val {
        Val::Bytes(self)
    }
}

impl Given for Call {
    fn val(self) -> Val {
        Val::Tuple(vec![self.to.val(), self.value.val(), Val::Bytes(self.data)])
    }
}

impl Given for Minted {
    fn val(self) -> Val {
        Val::Tuple(vec![self.holder.val(), self.payer.val(), self.seats.val(), self.amount.val()])
    }
}

impl<T: Given> Given for Vec<T> {
    fn val(self) -> Val {
        Val::Arr(self.into_iter().map(Given::val).collect())
    }
}

pub trait Told: Sized {
    fn of(v: &Val) -> R<Self>;
}

impl Told for Addr {
    fn of(v: &Val) -> R<Self> {
        v.addr()
    }
}

impl Told for [u8; 32] {
    fn of(v: &Val) -> R<Self> {
        v.word()
    }
}

impl Told for U256 {
    fn of(v: &Val) -> R<Self> {
        Ok(U256::from_be(&v.word()?))
    }
}

impl Told for bool {
    fn of(v: &Val) -> R<Self> {
        v.boolean()
    }
}

impl Told for String {
    fn of(v: &Val) -> R<Self> {
        match v {
            Val::Str(s) => Ok(s.clone()),
            other => Err(Fault::Abi(format!("not a text: {other:?}"))),
        }
    }
}

macro_rules! narrow {
    ($($t:ty),+) => {$(
        impl Told for $t {
            fn of(v: &Val) -> R<Self> {
                <$t>::try_from(v.small()?).map_err(|_| Fault::Abi("a number wider than its type".into()))
            }
        }
    )+};
}

narrow!(u16, u32, u64);

impl Told for Vec<u8> {
    fn of(v: &Val) -> R<Self> {
        Ok(v.bytes()?.to_vec())
    }
}

impl<T: Told> Told for Vec<T> {
    fn of(v: &Val) -> R<Self> {
        v.items()?.iter().map(T::of).collect()
    }
}

impl Told for [[u8; 32]; 40] {
    fn of(v: &Val) -> R<Self> {
        Vec::<[u8; 32]>::of(v)?.try_into().map_err(|_| Fault::Abi("not forty words".into()))
    }
}

pub(crate) fn cell<T: Told>(v: &[Val], i: usize) -> R<T> {
    T::of(v.get(i).ok_or_else(|| Fault::Abi(format!("no column {i}")))?)
}

impl Told for Call {
    fn of(v: &Val) -> R<Self> {
        let c = v.items()?;
        Ok(Call { to: cell(c, 0)?, value: cell(c, 1)?, data: cell(c, 2)? })
    }
}

impl Told for Minted {
    fn of(v: &Val) -> R<Self> {
        let c = v.items()?;
        Ok(Minted { holder: cell(c, 0)?, payer: cell(c, 1)?, seats: cell(c, 2)?, amount: cell(c, 3)? })
    }
}

pub trait Row: Sized {
    fn row(v: &[Val]) -> R<Self>;
}

impl<T: Told> Row for T {
    fn row(v: &[Val]) -> R<Self> {
        cell(v, 0)
    }
}

macro_rules! rows {
    ($(($($t:ident $i:tt),+))+) => {$(
        impl<$($t: Told),+> Row for ($($t,)+) {
            fn row(v: &[Val]) -> R<Self> {
                Ok(($(cell::<$t>(v, $i)?,)+))
            }
        }
    )+};
}

rows! {
    (A 0, B 1)
    (A 0, B 1, C 2)
    (A 0, B 1, C 2, D 3)
    (A 0, B 1, C 2, D 3, E 4)
    (A 0, B 1, C 2, D 3, E 4, F 5, G 6)
    (A 0, B 1, C 2, D 3, E 4, F 5, G 6, H 7, I 8)
    (A 0, B 1, C 2, D 3, E 4, F 5, G 6, H 7, I 8, J 9, K 10)
}


pub struct Question<T> {
    ask: Ask,
    out: &'static str,
    read: fn(&[Val]) -> R<T>,
}

impl<T: Row> Question<T> {
    pub fn new(to: &Addr, f: Fun, out: &'static str, args: Vec<Val>) -> Question<T> {
        let data = call::with(f, &args).unwrap_or_default();
        Question { ask: Ask { to: *to, data, gas: gas::view(View::Small, 0) }, out, read: T::row }
    }
}

impl<T> Question<T> {
    pub fn weighing(mut self, gas: u64) -> Question<T> {
        self.ask.gas = gas;
        self
    }

    pub fn of(self, view: View, n: u64) -> Question<T> {
        self.weighing(gas::view(view, n))
    }

    pub fn ask(&self) -> Ask {
        self.ask.clone()
    }

    pub fn data(&self) -> &[u8] {
        &self.ask.data
    }

    pub fn to(&self) -> &Addr {
        &self.ask.to
    }

    pub fn answered(&self, bytes: &[u8]) -> R<T> {
        told(self.out, self.read, bytes)
    }
}

fn told<T>(out: &str, read: fn(&[Val]) -> R<T>, bytes: &[u8]) -> R<T> {
    read(&abi::decode(&abi::tuple_types(out)?, bytes)?)
}

pub struct Slot<T> {
    at: usize,
    out: &'static str,
    read: fn(&[Val]) -> R<T>,
}

#[derive(Default)]
pub struct Batch {
    asks: Vec<Ask>,
}

pub struct Answers(Result<Vec<Said<Vec<u8>, Revert>>, Unread>);

impl Batch {
    pub fn put<T>(&mut self, q: Question<T>) -> Slot<T> {
        self.asks.push(q.ask);
        Slot { at: self.asks.len() - 1, out: q.out, read: q.read }
    }

    pub fn is_empty(&self) -> bool {
        self.asks.is_empty()
    }

    pub fn after(self, net: &Net, first: &[Ask], at: At) -> (bool, Answers) {
        crate::mark::mark(crate::mark::FEATURE);
        match multi::read_after(net, first, &self.asks, at) {
            Ok(a) => (a.led, Answers(Ok(a.rows))),
            Err(f) => (false, Answers(Err(f))),
        }
    }

    pub fn bytes<T>(&mut self, q: &Question<T>) -> usize {
        self.asks.push(q.ask.clone());
        self.asks.len() - 1
    }

    pub fn go(self, net: &Net, at: At) -> Answers {
        crate::mark::mark(crate::mark::FEATURE);
        Answers(multi::read(net, &self.asks, at))
    }
}

pub(crate) fn shaped<T>(got: Said<Vec<u8>, Revert>, read: impl Fn(&[u8]) -> R<T>) -> Said<T, Revert> {
    let bad = |f: Fault| Said::Unread(Unread::Endpoint(format!("malformed {}", f.detail())));
    match got {
        Said::Yes(b, two) => read(&b).map_or_else(bad, |v| Said::Yes(v, two)),
        Said::One(b) => read(&b).map_or_else(bad, Said::One),
        Said::No(r, two) => Said::No(r, two),
        Said::Unread(f) => Said::Unread(f),
    }
}

impl Answers {
    pub fn raw(&self, i: usize) -> Said<Vec<u8>, Revert> {
        match &self.0 {
            Ok(rows) => rows.get(i).cloned().unwrap_or_else(|| Said::Unread(Unread::Usage("no such question".into()))),
            Err(f) => Said::Unread(f.clone()),
        }
    }

    pub fn of<T>(&self, s: &Slot<T>) -> Said<T, Revert> {
        shaped(self.raw(s.at), |b| told(s.out, s.read, b))
    }

    pub fn known<T>(&self, s: &Slot<T>) -> Read<T> {
        known(self.of(s))
    }

    pub fn firm<T: Nothing>(&self, s: &Slot<T>) -> Read<T> {
        firm(self.of(s))
    }

    pub fn twice<T>(&self, s: &Slot<T>) -> Read<T> {
        twice(self.of(s))
    }
}

pub trait Nothing {
    fn nothing(&self) -> bool;
}

impl<const N: usize> Nothing for [u8; N] {
    fn nothing(&self) -> bool {
        *self == [0; N]
    }
}

impl Nothing for U256 {
    fn nothing(&self) -> bool {
        self.is_zero()
    }
}

impl Nothing for bool {
    fn nothing(&self) -> bool {
        !*self
    }
}

impl<T> Nothing for Vec<T> {
    fn nothing(&self) -> bool {
        self.is_empty()
    }
}

impl<K, V> Nothing for std::collections::BTreeMap<K, V> {
    fn nothing(&self) -> bool {
        self.is_empty()
    }
}

pub fn known<T, N>(s: Said<T, N>) -> Read<T> {
    match s {
        Said::Yes(v, _) | Said::One(v) => Read::Is(v),
        Said::No(..) | Said::Unread(_) => Read::Unread,
    }
}

pub fn denies<T, N>(s: Said<T, N>, nothing: impl FnOnce(&T) -> bool) -> Read<T> {
    match s {
        Said::One(v) if nothing(&v) => Read::Unread,
        s => known(s),
    }
}

pub fn firm<T: Nothing, N>(s: Said<T, N>) -> Read<T> {
    denies(s, T::nothing)
}

pub fn twice<T, N>(s: Said<T, N>) -> Read<T> {
    denies(s, |_| true)
}

pub fn by_two<T, N>(s: &Said<T, N>) -> bool {
    matches!(s, Said::Yes(..))
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Hears {
    Two,
    Shown,
}

impl Hears {
    pub fn read<T, N>(self, s: Said<T, N>, nothing: impl FnOnce(&T) -> bool) -> Read<T> {
        denies(s, |v| self == Hears::Two || nothing(v))
    }
}

pub fn one<T>(net: &Net, q: Question<T>, at: At) -> Said<T, Revert> {
    let mut b = Batch::default();
    let s = b.put(q);
    b.go(net, at).of(&s)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn one_place_s_nothing_is_no_answer_and_its_something_is() {
        let one = |n: u64| -> Said<U256> { Said::One(U256::from_u64(n)) };
        assert_eq!((firm(one(0)), firm(one(5))), (Read::Unread, Read::Is(U256::from_u64(5))), "victim: one told his company stands on one chain alone, because the one node that answered hid the others");
        assert_eq!((twice(one(5)), known(one(0))), (Read::Unread, Read::Is(U256::ZERO)));
        assert_eq!((firm::<_, ()>(Said::One(false)), firm::<_, ()>(Said::One([0u8; 20])), firm::<Vec<u8>, ()>(Said::One(vec![]))), (Read::Unread, Read::Unread, Read::Unread));
    }

    #[test]
    fn an_answer_too_short_or_too_wide_is_no_answer() {
        let q: Question<(u16, U256)> = Question::new(&[1; 20], crate::sol::company::SEAT_COUNT, "(uint16,uint256)", vec![]);
        assert_eq!(q.answered(&[vec![0; 31], vec![7], vec![0; 31], vec![9]].concat()).expect("reads"), (7, U256::from_u64(9)));
        assert!(q.answered(&[]).is_err(), "victim: one shown a zero where the contract was never there");
        assert!(q.answered(&[1; 64]).is_err(), "a number past its type is not cut short");
    }
}
