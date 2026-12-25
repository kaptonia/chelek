use std::sync::OnceLock;

include!(concat!(env!("OUT_DIR"), "/contract_events.rs"));

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Event {
    pub contract: &'static str,
    pub name: &'static str,
    pub sig: &'static str,
    pub topic: [u8; 32],
    pub indexed: &'static [bool],
}

pub fn all() -> &'static [Event] {
    static T: OnceLock<Vec<Event>> = OnceLock::new();
    T.get_or_init(|| {
        EVENTS
            .iter()
            .map(|(contract, name, sig, indexed)| Event { contract, name, sig, topic: chelek::cryptox::keccak256(sig.as_bytes()), indexed })
            .collect()
    })
}

pub fn of_topic(topic: &[u8; 32]) -> Option<&'static Event> {
    all().iter().find(|e| &e.topic == topic)
}

pub fn topic_of(contract: &str, name: &str) -> Option<[u8; 32]> {
    all().iter().find(|e| e.contract == contract && e.name == name).map(|e| e.topic)
}
