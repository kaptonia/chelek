use chelek_literals::u256::U256;

pub type At = [u8; 20];

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Place {
    pub chain: u64,
    pub at: At,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Read<T> {
    #[default]
    Unread,
    Moot,
    Is(T),
}

impl<T> Read<T> {
    pub fn known(&self) -> Option<&T> {
        match self {
            Read::Is(v) => Some(v),
            _ => None,
        }
    }

    pub fn is(&self, want: &T) -> bool
    where
        T: PartialEq,
    {
        self.known() == Some(want)
    }
}

impl<T> From<Option<T>> for Read<T> {
    fn from(v: Option<T>) -> Read<T> {
        v.map_or(Read::Unread, Read::Is)
    }
}

pub(crate) trait Told {
    fn told(&self) -> bool {
        true
    }
}

impl<T: Told> Told for Option<T> {
    fn told(&self) -> bool {
        self.as_ref().is_none_or(Told::told)
    }
}

impl<T> Told for Vec<T> {}
impl<A, B> Told for (A, B) {}
impl Told for At {}
impl Told for U256 {}
impl Told for u128 {}
impl Told for u32 {}
impl Told for bool {}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Colour {
    Green,
    Yellow,
    Red,
    Blue,
    Grey,
}

impl Colour {
    pub const fn word(self) -> &'static str {
        match self {
            Colour::Green => "green",
            Colour::Yellow => "yellow",
            Colour::Red => "red",
            Colour::Blue => "blue",
            Colour::Grey => "grey",
        }
    }
}

pub const SEATS_MAX: u64 = u64::MAX;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Word(pub U256);

impl Word {
    pub fn count(self) -> u128 {
        let [a, b, c, d] = self.0.0;
        if c != 0 || d != 0 { u128::MAX } else { u128::from(b) << 64 | u128::from(a) }
    }
}

pub(crate) fn more(a: &U256, b: &U256) -> bool {
    a.cmp_u(b).is_gt()
}

pub(crate) fn sum<'a>(list: impl IntoIterator<Item = &'a U256>) -> Option<U256> {
    list.into_iter().try_fold(U256::ZERO, |a, b| {
        let (s, over) = a.overflowing_add(b);
        (!over).then_some(s)
    })
}

pub(crate) fn times(a: &U256, b: &U256) -> Option<U256> {
    a.mul_wide(b).narrow()
}

pub(crate) fn less(a: &U256, b: &U256) -> U256 {
    let (d, under) = a.overflowing_sub(b);
    if under { U256::ZERO } else { d }
}
