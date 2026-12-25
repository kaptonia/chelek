use std::sync::{Arc, Mutex};

use chelek_seal::pen::Pen;

pub type Room = dyn chelek_send::checked::Room<Fail = chelek_seal::Trouble>;

static ROOM: Mutex<Option<Arc<dyn Fn() -> Option<Arc<Room>> + Send + Sync>>> = Mutex::new(None);

pub fn keep_in(room: Option<Arc<Room>>) {
    *ROOM.lock().unwrap_or_else(|e| e.into_inner()) = room.map(|r| Arc::new(move || Some(r.clone())) as Arc<dyn Fn() -> Option<Arc<Room>> + Send + Sync>);
}

pub fn keep_by(find: fn() -> Option<Arc<Room>>) {
    *ROOM.lock().unwrap_or_else(|e| e.into_inner()) = Some(Arc::new(find));
}

fn room() -> Option<Arc<Room>> {
    if chelek_chain::recall::current().is_some() {
        return None;
    }
    let find = ROOM.lock().unwrap_or_else(|e| e.into_inner()).clone()?;
    find()
}

pub fn kept(file: &str) -> Option<Vec<u8>> {
    room()?.read(file)
}

pub fn keep(pen: &Pen, file: &str, merge: impl FnOnce(Option<Vec<u8>>) -> Option<Vec<u8>>) {
    if pen.still().is_err() {
        return;
    }
    let Some(r) = room() else { return };
    let _held = r.hold(file);
    if let Some(bytes) = merge(r.read(file)) {
        let _ = r.put(file, &bytes);
    }
}
