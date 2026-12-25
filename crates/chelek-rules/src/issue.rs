use crate::motion::State;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Proposed {
    pub id: u64,
    pub state: State,
    pub is_final: bool,
    pub deadline: u128,
}

impl Proposed {
    pub fn stands(&self, standing: Option<u64>) -> bool {
        self.is_final && standing == Some(self.id)
    }

    fn rank(&self, standing: Option<u64>) -> (u8, u128) {
        match self.state {
            State::Executed => (0, 0),
            _ if self.stands(standing) => (1, 0),
            s if s.failed() => (3, u128::from(u64::MAX - self.id)),
            _ => (2, self.deadline),
        }
    }
}

pub fn farthest(list: &[Proposed], standing: Option<u64>) -> Option<&Proposed> {
    list.iter().min_by_key(|p| (p.rank(standing), p.id))
}
