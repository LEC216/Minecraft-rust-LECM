// Developer probe; built as a binary in the pinned hzr-device checkout.
use std::{env, fs, path::{Path, PathBuf}, process, time::{SystemTime, UNIX_EPOCH}};

fn regular(path: &Path, directory: bool) -> Result<(), String> {
    let m = fs::symlink_metadata(path).map_err(|e| format!("{}: {e}", path.display()))?;
    if m.file_type().is_symlink() || (if directory { !m.is_dir() } else { !m.is_file() || m.len() == 0 }) {
        return Err(format!("{}: unexpected input type or empty file", path.display()));
    }
    Ok(())
}

struct Stage(PathBuf);
impl Drop for Stage {
    fn drop(&mut self) { let _ = fs::remove_dir_all(&self.0); }
}

pub(crate) fn prepare_reporting(
    cache: &Path,
    destination: &Path,
    progress: impl Fn(u32),
) -> Result<(), String> {
    progress(0);
    regular(cache, true)?;
    let cache = cache.canonicalize().map_err(|e| e.to_string())?;
    let jar = cache.join("client.jar");
    let index = cache.join("asset-index.json");
    let assets = cache.join("assets");
    let objects = assets.join("objects");
    regular(&jar, false)?;
    regular(&index, false)?;
    regular(&assets, true)?;
    regular(&objects, true)?;

    let name = destination.file_name().ok_or("destination must have a directory name")?;
    let supplied_parent = destination.parent().ok_or("destination needs a parent")?;
    let supplied_parent = if supplied_parent.as_os_str().is_empty() { Path::new(".") } else { supplied_parent };
    let parent = supplied_parent.canonicalize().map_err(|e| format!("destination parent: {e}"))?;
    let destination = parent.join(name);
    if parent.starts_with(&cache) {
        return Err("destination may not be in the download cache".into());
    }
    require_new(&destination)?;

    let now = SystemTime::now().duration_since(UNIX_EPOCH).map_err(|e| e.to_string())?;
    let stage = parent.join(format!(".lecm-prepare-{}-{}", process::id(), now.as_nanos()));
    fs::create_dir(&stage).map_err(|e| format!("create stage: {e}"))?;
    let stage = Stage(stage);
    let tree = stage.0.join("tree");
    // The library stages, runs its structural verifier and promotes into tree.
    // A failure never touches the download cache or the requested destination.
    progress(1);
    hzr_device::assemble_from_jar_clean(&jar, &index, &objects, &tree)
        .map_err(|e| format!("Horizon assembly: {e}"))?;
    let missing = hzr_device::missing_from(&tree);
    if !missing.is_empty() {
        return Err(format!("verified tree still lacks: {missing:?}"));
    }
    if !tree.join("assets/minecraft/sounds.json").is_file()
        || !tree.join("assets/minecraft/sounds").is_dir()
    {
        return Err("assembled resources lack sounds (assets/minecraft/sounds.json)".into());
    }
    require_new(&destination)?;
    fs::rename(&tree, &destination).map_err(|e| format!("publish prepared resources: {e}"))?;
    progress(2);
    Ok(())
}

fn prepare(cache: &Path, destination: &Path) -> Result<(), String> {
    prepare_reporting(cache, destination, |_| {})
}

fn require_new(path: &Path) -> Result<(), String> {
    match fs::symlink_metadata(path) {
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
        Err(e) => Err(format!("{}: {e}", path.display())),
        Ok(_) => Err(format!("destination already exists: {}", path.display())),
    }
}

fn main() {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let [cache, destination] = args.as_slice() else {
        eprintln!("usage: check-device-preparer.sh <verified-cache-dir> <new-output-dir>");
        process::exit(2);
    };
    if let Err(e) = prepare(Path::new(cache), Path::new(destination)) {
        eprintln!("{e}");
        process::exit(1);
    }
    println!("Prepared and verified: {}", Path::new(destination).display());
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn invalid_jar_is_rejected_by_real_assembler_without_publishing() {
        let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
        let root = env::temp_dir().join(format!("lecm-prepare-test-{}-{now}", process::id()));
        fs::create_dir(&root).unwrap();
        let root = Stage(root);
        let cache = root.0.join("cache");
        let destination = root.0.join("26.3");
        fs::create_dir_all(cache.join("assets/objects")).unwrap();
        let jar = cache.join("client.jar");
        let index = cache.join("asset-index.json");
        fs::write(&jar, b"not a jar: synthetic test input").unwrap();
        fs::write(&index, br#"{"objects":{}}"#).unwrap();

        // No existing output is removed, even when input is invalid.
        fs::create_dir(&destination).unwrap();
        let marker = destination.join("keep");
        fs::write(&marker, b"old output").unwrap();
        assert!(prepare(&cache, &destination).unwrap_err().contains("destination already exists"));
        assert_eq!(fs::read(&marker).unwrap(), b"old output");
        fs::remove_dir_all(&destination).unwrap();

        assert!(prepare(&cache, &destination).unwrap_err().starts_with("Horizon assembly: "));
        assert!(!destination.exists());
        assert_eq!(fs::read(&jar).unwrap(), b"not a jar: synthetic test input");
        assert_eq!(fs::read(&index).unwrap(), br#"{"objects":{}}"#);
        assert_eq!(fs::read_dir(&root.0).unwrap().count(), 1);
    }
}
