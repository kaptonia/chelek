use crate::roles::Role;
use crate::session::{need_open, Session};
use crate::vfault::R;

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Mine {
    pub id: String,
    pub root: String,
    pub current: String,
    pub former: Vec<String>,
}

impl Mine {
    pub fn keys(&self) -> Vec<String> {
        let mut out = vec![self.current.clone()];
        for k in std::iter::once(&self.root).chain(self.former.iter().rev()) {
            if !out.contains(k) {
                out.push(k.clone());
            }
        }
        out
    }
}

pub fn mine(s: &Session, me: &str) -> R<Mine> {
    need_open(s)?;
    crate::records::bind(s.data())?;
    let (row, seat) = crate::records::seat_of(me)?;
    Ok(of_row(&row, seat))
}

pub fn all(s: &Session) -> R<Vec<Mine>> {
    need_open(s)?;
    crate::records::bind(s.data())?;
    Ok(crate::register::read()?.unwrap_or_default().rows.iter().map(|r| of_row(r, Role::Person)).collect())
}

fn of_row(row: &crate::identity::Row, seat: Role) -> Mine {
    let hex = |a: [u8; 20]| crate::key::Address(a).hex();
    let o = row.office(seat).unwrap_or_else(|| chelek_seal::identities::Office::root(row.keys.addr.0, None));
    Mine { id: row.id.clone(), root: row.keys.addr.hex(), current: hex(o.current), former: o.former.iter().map(|a| hex(*a)).collect() }
}
