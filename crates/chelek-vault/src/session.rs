use crate::vault::{self, Vault};
use crate::vfault::{Fault, R};

pub struct Session {
    data: String,
    open: bool,
    owner: bool,
    keep: Option<Keep>,
}

static HOLDERS: std::sync::Mutex<usize> = std::sync::Mutex::new(0);

pub struct Keep(());

impl Keep {
    pub fn new() -> Keep {
        *HOLDERS.lock().unwrap_or_else(|e| e.into_inner()) += 1;
        Keep(())
    }
}

impl Default for Keep {
    fn default() -> Keep {
        Keep::new()
    }
}

impl Drop for Keep {
    fn drop(&mut self) {
        let mut n = HOLDERS.lock().unwrap_or_else(|e| e.into_inner());
        *n = n.saturating_sub(1);
        if *n == 0 {
            vault::lock_now();
        }
    }
}

impl Session {
    pub fn locked(data: &str) -> Session {
        Session { data: data.to_string(), open: false, owner: true, keep: None }
    }

    pub fn unlock(&mut self, passcode: &str) -> R<()> {
        self.took(vault::unlock(&self.data.clone(), passcode))
    }

    pub fn opened(&mut self) -> R<()> {
        self.took(Ok(()))
    }

    fn took(&mut self, first: R<()>) -> R<()> {
        let keep = Keep::new();
        self.release();
        first?;
        vault::read(&self.data)?;
        self.open = true;
        self.owner = true;
        self.keep = Some(keep);
        crate::tokens::adopt(&self.data);
        Ok(())
    }

    pub fn borrowed(data: &str) -> R<Session> {
        crate::keybox::local_key().map_err(Fault::from)?;
        Ok(Session { data: data.to_string(), open: true, owner: false, keep: None })
    }

    pub fn lock(&mut self) {
        if self.open && self.owner {
            vault::lock_now();
        }
        self.release();
    }

    fn release(&mut self) {
        self.open = false;
        self.keep = None;
    }

    pub fn fork(&self) -> R<Session> {
        need_open(self)?;
        Ok(Session { data: self.data.clone(), open: true, owner: false, keep: None })
    }

    pub fn is_open(&self) -> bool {
        self.open
    }

    pub fn data(&self) -> &str {
        &self.data
    }

    pub fn vault(&self) -> R<Vault> {
        need_open(self)?;
        vault::read(&self.data)
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        self.release();
    }
}

pub fn need_open(s: &Session) -> R<()> {
    if s.is_open() { Ok(()) } else { Err(Fault::Locked) }
}

pub fn take_turn() {
    crate::glue::take_turn();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_session_starts_locked_and_refuses_by_name() {
        let s = Session::locked("/nowhere");
        assert!(!s.is_open());
        assert_eq!(need_open(&s).unwrap_err().name(), "E_VAULT_LOCKED");
        assert_eq!(need_open(&s).unwrap_err().detail(), "已锁定");
        assert_eq!(crate::sign::Hand::of(&s, "0x00").map(|_| ()).unwrap_err().name(), "E_VAULT_LOCKED");
    }

    #[test]
    fn the_last_holder_going_out_of_scope_wipes_the_master_key() {
        let data = crate::testing::fresh();
        crate::testing::one(&data);
        let mut s = Session::locked(&data);
        s.unlock(crate::testing::PIN).expect("opens");
        let f = s.fork().expect("a secondary session");
        drop(f);
        assert!(crate::keybox::local_key().is_ok(), "a secondary session let go leaves the vault open");
        drop(s);
        assert!(crate::keybox::local_key().is_err(), "the last holder let go wipes it");
    }
}
