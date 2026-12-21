//! iOS path adapter for the standalone Horizon startup probe.
//! This does not define an app delegate or create another UIKit event loop.

use std::path::{Path, PathBuf};

pub fn app_support() -> std::io::Result<PathBuf> {
    std::env::var_os("HOME")
        .map(PathBuf::from)
        .filter(|home| home.is_absolute())
        .map(|home| home.join("Library/Application Support"))
        .ok_or_else(|| std::io::Error::other("missing absolute iOS sandbox HOME"))
}

pub fn prepared_resources(support: &Path, version: &str) -> PathBuf {
    support.join("LECM/Prepared/nclr-45d94ce9").join(version)
}

pub fn game_dir(support: &Path) -> PathBuf {
    support.join("LECM/Game")
}

pub fn mods_dir(support: &Path) -> PathBuf {
    game_dir(support).join("horizon-mods")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn uses_prepared_output_and_separate_game_data() {
        let support = Path::new("/test/app/Library/Application Support");
        let resources = prepared_resources(support, "26.3");
        let game = game_dir(support);
        assert_eq!(resources, support.join("LECM/Prepared/nclr-45d94ce9/26.3"));
        assert_eq!(game, support.join("LECM/Game"));
        assert_eq!(mods_dir(support), game.join("horizon-mods"));
        assert!(!game.starts_with(&resources) && !resources.starts_with(&game));
    }
}
