use crate::envelope::{SETTINGS_DIR, STORE_DIR, WRITER_LOCK};
use crate::writer::MARK_FILE;

pub const SENDS: &str = "sends.json";
pub const FLOOR: &str = "floor.json";
pub const SENDS_TURN: &str = "sends.lock";
pub const SHELF_TURN: &str = "shelf.lock";

pub const MOVING: &str = "settings/.moving";

pub fn store_rel(name: &str) -> String {
    format!("{STORE_DIR}/{name}")
}

pub fn is_plumbing(rel: &str) -> bool {
    if rel == MOVING {
        return true;
    }
    let (dir, name) = rel.rsplit_once('/').unwrap_or(("", rel));
    let here = match dir {
        SETTINGS_DIR => [WRITER_LOCK, MARK_FILE].contains(&name),
        STORE_DIR => [SENDS_TURN, SHELF_TURN].contains(&name),
        _ => false,
    };
    here || chelek_glue::layout::tmp_shaped(name) || crate::envelope::is_staged(name)
}
