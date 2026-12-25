use std::path::PathBuf;
use std::sync::Arc;

pub fn keep_reads_in(machine: Option<PathBuf>) {
    if chelek_chain::act::shell::keeper().is_some() {
        return;
    }
    if let Some(m) = machine {
        chelek_chain::act::shell::keep_in(Arc::new(chelek_send::checked::Logs(chelek_send::checked::Plain(m.clone()))));
        crate::kept::keep_in(Some(Arc::new(chelek_send::checked::Plain(m))));
    }
}

pub fn machine_if_there() -> Option<PathBuf> {
    chelek_os::machine::here().ok().map(|(m, _)| m).filter(|m| m.is_dir())
}
