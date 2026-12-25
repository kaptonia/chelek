#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Role {
    Person,
}

impl Role {
    pub const ALL: [Role; 1] = [Role::Person];

    pub fn as_str(self) -> &'static str {
        chelek_seal::envelope::SEATS[0]
    }
}
