use std::path::{Path, PathBuf};

fn sources(dir: &Path, out: &mut Vec<PathBuf>) {
    for e in std::fs::read_dir(dir).expect("a source folder").flatten() {
        let p = e.path();
        if p.is_dir() {
            if p.file_name().is_some_and(|n| n != "bin") {
                sources(&p, out);
            }
        } else if p.extension().is_some_and(|x| x == "rs") {
            out.push(p);
        }
    }
}

#[test]
fn the_judgements_open_nothing_and_read_no_clock() {
    let crates = Path::new(env!("CARGO_MANIFEST_DIR")).parent().expect("crates/");
    let mut files = Vec::new();
    for k in ["chelek-rules", "chelek-proposal", "chelek-charter"] {
        sources(&crates.join(k).join("src"), &mut files);
    }
    assert!(files.len() > 20, "{} files", files.len());
    for f in files {
        let text = std::fs::read_to_string(&f).expect("a source file");
        for word in ["std::fs", "std::net", "std::process", "std::env", "std::io", "std::time", "std::thread", "SystemTime", "Instant", "when::", "trace::"] {
            assert!(!text.contains(word), "victim: two holders whose pages judge one proposal differently because the judgement looked for itself: {} says {word}", f.display());
        }
    }
}
