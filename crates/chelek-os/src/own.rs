use std::path::{Path, PathBuf};

pub(crate) fn open_folder(dir: &Path) -> bool {
    let program = if cfg!(target_os = "macos") {
        "open"
    } else if cfg!(windows) {
        "explorer"
    } else {
        "xdg-open"
    };
    let child = crate::spawn(std::process::Command::new(program).arg(dir).stdin(std::process::Stdio::null()).stdout(std::process::Stdio::null()).stderr(std::process::Stdio::null()));
    match child {
        Ok(mut c) => {
            std::thread::spawn(move || {
                let _ = c.wait();
            });
            true
        }
        Err(_) => false,
    }
}

#[cfg(windows)]
pub const INSTALL_RECORD: &str = r"Software\Kaptonia\Chelek";

#[cfg(windows)]
pub const RECORD_VALUE: &str = "InstallDir";

pub fn machine_default(folder: &Path, _named: bool) -> PathBuf {
    folder.join(crate::machine::APP_DIR)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_machine_folder_sits_inside_the_data_folder_whether_or_not_one_is_named() {
        let folder = Path::new("/data/folder");
        for named in [false, true] {
            assert_eq!(machine_default(folder, named), folder.join(".chelek-desk.d"), "victim: a person whose key store is looked for in two places as the data folder is named or not");
        }
    }
}
