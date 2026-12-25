use std::path::{Path, PathBuf};

use chelek_literals::constants::{FILE_MAX, FOLDER_BYTES_MAX, FOLDER_FILES_MAX, SIDE_FILES};
use chelek_seal::keybox::LocalKey;

use crate::exports::{self, What};
use crate::fault::{classify, Fault, R};
use crate::atomic;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Passed {
    Link,
    Folder,
    NotAFile,
    TooLarge { bytes: u64, ends: Vec<u8> },
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Read {
    pub files: Vec<(String, Vec<u8>)>,
    pub passed: Vec<(String, Passed)>,
}

pub fn read(dir: &Path) -> R<Read> {
    let at = |p: &Path| p.display().to_string();
    let top = std::fs::metadata(dir).map_err(|e| classify(&e, &at(dir)))?;
    if !top.is_dir() {
        return Err(Fault::Root(format!("{} 不是一个夹", at(dir))));
    }
    let mut paths: Vec<PathBuf> = std::fs::read_dir(dir).map_err(|e| classify(&e, &at(dir)))?.map(|e| e.map(|e| e.path())).collect::<Result<_, _>>().map_err(|e| classify(&e, &at(dir)))?;
    paths.sort();
    gathered(&paths)
}

pub fn gathered(paths: &[PathBuf]) -> R<Read> {
    let mut out = Read::default();
    let mut total = 0u64;
    for p in paths {
        let name = p.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
        if SIDE_FILES.contains(&name.as_str()) {
            continue;
        }
        let m = std::fs::symlink_metadata(p).map_err(|e| classify(&e, &p.display().to_string()))?;
        let odd = if m.file_type().is_symlink() {
            Some(Passed::Link)
        } else if m.is_dir() {
            Some(Passed::Folder)
        } else if !m.is_file() && !m.file_type().is_symlink() {
            Some(Passed::NotAFile)
        } else if m.len() > FILE_MAX {
            Some(Passed::TooLarge { bytes: m.len(), ends: ends_of(p)? })
        } else {
            None
        };
        if let Some(why) = odd {
            out.passed.push((name, why));
            continue;
        }
        total += m.len();
        fits(out.files.len() + 1, total)?;
        let f = std::fs::File::open(p).map_err(|e| classify(&e, &p.display().to_string()))?;
        let mut bytes = Vec::with_capacity(usize::try_from(m.len()).unwrap_or(0));
        std::io::Read::read_to_end(&mut std::io::Read::take(f, FILE_MAX + 1), &mut bytes).map_err(|e| classify(&e, &p.display().to_string()))?;
        if bytes.len() as u64 > FILE_MAX {
            out.passed.push((name, Passed::TooLarge { bytes: bytes.len() as u64, ends: ends_of(p)? }));
            continue;
        }
        out.files.push((name, bytes));
    }
    Ok(out)
}

const END: u64 = 4_096;

fn ends_of(p: &Path) -> R<Vec<u8>> {
    use std::io::{Read as _, Seek, SeekFrom};
    let said = |e: std::io::Error| classify(&e, &p.display().to_string());
    let mut f = std::fs::File::open(p).map_err(said)?;
    let mut out = Vec::new();
    (&mut f).take(END).read_to_end(&mut out).map_err(said)?;
    f.seek(SeekFrom::End(-(END as i64))).map_err(said)?;
    f.take(END).read_to_end(&mut out).map_err(said)?;
    Ok(out)
}

pub fn fits(files: usize, bytes: u64) -> R<()> {
    if files > FOLDER_FILES_MAX {
        return Err(Fault::Archive(format!("一夹至多 {FOLDER_FILES_MAX} 份文件")));
    }
    if bytes > FOLDER_BYTES_MAX {
        return Err(Fault::Archive(format!("一夹合起来至多 {FOLDER_BYTES_MAX} 字节")));
    }
    Ok(())
}

fn plain(name: &str) -> R<()> {
    let odd = name.is_empty() || name == "." || name == ".." || name.len() > 255 || name.chars().any(|c| matches!(c, '/' | '\\' | '\0'));
    if odd { Err(Fault::Name(format!("文件名写得出夹外或写不成:{name:?}"))) } else { Ok(()) }
}

pub struct Listed<'a> {
    pub machine: &'a Path,
    pub key: &'a LocalKey,
    pub now: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Written {
    pub at: PathBuf,
    pub names: Vec<String>,
}

fn numbered(name: &str, n: u32) -> String {
    match name.rfind('.').filter(|i| *i > 0) {
        _ if n == 1 => name.to_string(),
        Some(i) => format!("{}-{n}{}", &name[..i], &name[i..]),
        None => format!("{name}-{n}"),
    }
}

pub fn write(parent: &Path, name: &str, files: &[(String, Vec<u8>, What)], listed: &Listed<'_>) -> R<Written> {
    plain(name)?;
    for (n, _, _) in files {
        plain(n)?;
    }
    fits(files.len(), files.iter().map(|(_, b, _)| b.len() as u64).sum())?;
    let mut n = 0u32;
    let to = loop {
        n += 1;
        let to = parent.join(if n == 1 { name.to_string() } else { format!("{name}-{n}") });
        if std::fs::symlink_metadata(&to).is_err() {
            break to;
        }
    };
    let mut tries = vec![1u32; files.len()];
    loop {
        let names: Vec<String> = files.iter().zip(&tries).map(|((n, _, _), t)| numbered(n, *t)).collect();
        let rows: Vec<(String, What, String)> = files.iter().zip(&names).map(|((_, b, w), n)| (to.join(n).display().to_string(), *w, chelek::hexfmt::encode(&chelek::cryptox::sha256(b)))).collect();
        exports::note_all(listed.machine, listed.key, &rows, listed.now)?;
        let got = laid(parent, name, files, &names, &to);
        if !matches!(got, Ok(None)) {
            let _ = exports::forget(listed.machine, listed.key, &rows);
        }
        match got? {
            None => return Ok(Written { at: to, names }),
            Some(taken) => tries[taken] += 1,
        }
    }
}

fn laid(parent: &Path, name: &str, files: &[(String, Vec<u8>, What)], names: &[String], to: &Path) -> R<Option<usize>> {
    atomic::mkdirs(&parent.to_string_lossy())?;
    let half = chelek_literals::durable::temp_beside(&parent.join(name), name).map_err(|e| Fault::Io(e.to_string()))?;
    let done = (|| -> R<Option<usize>> {
        atomic::mkdirs(&half.to_string_lossy())?;
        for (i, ((_, bytes, _), n)) in files.iter().zip(names).enumerate() {
            let at = half.join(n);
            if std::fs::symlink_metadata(&at).is_ok() {
                return Ok(Some(i));
            }
            chelek_glue::landing::land_bytes(&at, bytes).map_err(|t| Fault::Io(format!("{t:?}")))?;
        }
        std::fs::rename(&half, to).map(|()| None).map_err(|e| classify(&e, &to.display().to_string()))
    })();
    if !matches!(done, Ok(None)) {
        let _ = std::fs::remove_dir_all(&half);
    }
    done
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dir(tag: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("chelek-store-folder-{tag}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).expect("scratch");
        d
    }

    #[test]
    fn only_the_plain_files_right_in_the_folder_are_read_and_the_rest_are_named() {
        let d = dir("read");
        std::fs::write(d.join("proposal.json"), b"{}").expect("laid");
        std::fs::write(d.join("采购合同.pdf"), b"pdf").expect("laid");
        std::fs::write(d.join(".DS_Store"), b"x").expect("laid");
        std::fs::create_dir(d.join("inner")).expect("laid");
        std::fs::write(d.join("inner/secret"), b"s").expect("laid");
        #[cfg(unix)]
        std::os::unix::fs::symlink(d.join("inner/secret"), d.join("link")).expect("laid");
        let big = vec![b' '; usize::try_from(FILE_MAX).expect("a size") + 1];
        std::fs::write(d.join("big.bin"), [b"{", &big[..], b"\"v\":\"chelek.proposal/1\"}"].concat()).expect("laid");
        let mut got = read(&d).expect("read");
        let Passed::TooLarge { bytes, ends } = got.passed.remove(0).1 else { panic!("the large one is named first") };
        assert!(bytes > FILE_MAX && ends.starts_with(b"{") && ends.ends_with(b"\"v\":\"chelek.proposal/1\"}"), "victim: one whose oversized proposal is called an unknown file");
        assert_eq!(got.files, [("proposal.json".to_string(), b"{}".to_vec()), ("采购合同.pdf".to_string(), b"pdf".to_vec())]);
        let mut want = vec![("inner".to_string(), Passed::Folder)];
        if cfg!(unix) {
            want.push(("link".to_string(), Passed::Link));
        }
        assert_eq!(got.passed, want, "victim: one whose folder holds a link out of it, its target read in and posted as an attachment");
        assert_eq!(read(&d.join("proposal.json")).unwrap_err().name(), "E_STORE_ROOT");
        assert_eq!(read(&d.join("gone")).unwrap_err().name(), "E_STORE_MISSING");
        assert_eq!(fits(FOLDER_FILES_MAX + 1, 0).unwrap_err().name(), "E_STORE_ARCHIVE");
        assert_eq!(fits(1, FOLDER_BYTES_MAX + 1).unwrap_err().name(), "E_STORE_ARCHIVE");
        fits(FOLDER_FILES_MAX, FOLDER_BYTES_MAX).expect("at the bounds");
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn a_folder_is_written_whole_or_not_at_all_and_one_there_is_kept() {
        chelek_seal::keybox::hold_master(&[9; 32]);
        let d = dir("write");
        let key = chelek_seal::keybox::local_key().expect("held");
        let machine = d.join("machine");
        let out = d.join("out");
        let l = Listed { machine: &machine, key: &key, now: 77 };
        let files = vec![("proposal.json".to_string(), b"{}".to_vec(), What::Proposal), ("合同.pdf".to_string(), b"pdf".to_vec(), What::Original)];
        let first = write(&out, "提案-采购-0a1b2c3d", &files, &l).expect("written").at;
        let second = write(&out, "提案-采购-0a1b2c3d", &files, &l).expect("written beside").at;
        assert_eq!((first.file_name(), second.file_name()), (Some("提案-采购-0a1b2c3d".as_ref()), Some("提案-采购-0a1b2c3d-2".as_ref())));
        assert_eq!(read(&first).expect("read").files.len(), 2);
        for bad in ["../x", "a/b", "..", "", "a\\b"] {
            assert_eq!(write(&out, "half", &[(bad.to_string(), Vec::new(), What::Original)], &l).unwrap_err().name(), "E_STORE_NAME", "{bad:?}");
        }
        let blocked = d.join("blocked");
        std::fs::write(&blocked, b"a file").expect("laid");
        let no_list = Listed { machine: &blocked, key: &key, now: 77 };
        let never = d.join("never");
        assert!(write(&never, "提案", &files, &no_list).is_err() && !never.exists(), "victim: one whose plain files lie on the disk and are in no list to clear");
        let left: Vec<String> = std::fs::read_dir(&out).expect("listed").map(|e| e.expect("an entry").file_name().to_string_lossy().to_string()).collect();
        assert_eq!(left.len(), 2, "victim: one who finds half a proposal and posts it: {left:?}");
        let listed = exports::list(&machine, &key).expect("listed");
        assert_eq!(listed.iter().map(|e| (e.what, e.at)).collect::<Vec<_>>(), vec![(What::Proposal, 77), (What::Original, 77), (What::Proposal, 77), (What::Original, 77)]);
        assert!(listed[1].path.ends_with("合同.pdf") && listed[1].sha256.len() == 66);
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn two_names_the_disk_holds_for_one_are_both_written() {
        chelek_seal::keybox::hold_master(&[9; 32]);
        let d = dir("one-name");
        let key = chelek_seal::keybox::local_key().expect("held");
        let machine = d.join("machine");
        let l = Listed { machine: &machine, key: &key, now: 77 };
        for (i, pair) in [["ΑΣ", "ασ"], ["ΟΔΟΣ.pdf", "οδοσ.pdf"], ["É", "é"], ["a.txt", "a.txt"]].into_iter().enumerate() {
            let files: Vec<(String, Vec<u8>, What)> = pair.iter().enumerate().map(|(n, name)| (name.to_string(), vec![n as u8], What::Original)).collect();
            let got = write(&d.join("out"), &format!("f{i}"), &files, &l).unwrap_or_else(|e| panic!("victim: one whose whole proposal cannot be written out for two attachments the disk takes for one: {pair:?} {e:?}"));
            assert_eq!(got.names[0], pair[0]);
            for (n, name) in got.names.iter().enumerate() {
                assert_eq!(std::fs::read(got.at.join(name)).expect("there"), [n as u8], "{pair:?} {:?}", got.names);
            }
            assert_eq!(std::fs::read_dir(&got.at).expect("listed").count(), 2);
            let listed: Vec<String> = exports::list(&machine, &key).expect("listed").into_iter().map(|e| e.path).filter(|p| p.starts_with(&got.at.display().to_string())).collect();
            assert_eq!(listed, got.names.iter().map(|n| got.at.join(n).display().to_string()).collect::<Vec<_>>(), "victim: one whose plain file is in the list under a name it does not have");
        }
        assert_eq!([numbered("a.tar.gz", 2), numbered(".x", 3), numbered("ασ", 2)], ["a.tar-2.gz", ".x-3", "ασ-2"]);
        let _ = std::fs::remove_dir_all(&d);
    }
}
