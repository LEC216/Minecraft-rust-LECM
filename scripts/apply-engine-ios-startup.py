"""Apply the LECM startup overlay to an isolated Horizon checkout."""

import shutil
import sys
from pathlib import Path


def replace(path: Path, old: str, new: str) -> None:
    source = path.read_text()
    if source.count(old) != 1:
        raise ValueError(f"startup anchor changed in {path.name}: {old!r}")
    path.write_text(source.replace(old, new, 1))


project, horizon = map(Path, sys.argv[1:])
src = horizon / "crates/horizon-client/src"
module = src / "ios/lecm_paths.rs"
if module.exists():
    raise ValueError("LECM startup overlay already applied")
shutil.copyfile(project / "engine-probe/LECMEnginePaths.rs", module)

# Keep Swift's stable 0.0.8 cache path and the Rust adapter aligned.
swift = (project / "Core/Sources/LECMCore/DevicePreparedResources.swift").read_text()
layout = (project / "Core/Sources/LECMCore/LaunchDirectories.swift").read_text()
assert '["LECM", "Prepared", "nclr-45d94ce9", ResourceProbe.targetVersion]' in swift
assert 'appendingPathComponent("LECM/Game", isDirectory: true)' in layout

paths = src / "ios/paths.rs"
paths.write_text("""//! Resource and storage paths for the LECM standalone iOS startup probe.
use std::path::{Path, PathBuf};

#[path = "lecm_paths.rs"]
mod lecm_paths;
pub use lecm_paths::{app_support, game_dir, mods_dir};

pub fn resources(support: &Path) -> PathBuf {
    lecm_paths::prepared_resources(support, horizon_core::VANILLA_VERSION)
}

pub fn missing_resources_hint(looked_in: &Path) -> String {
    format!("请先在 LECM 的资源页完成手机端资源准备。当前目录：{}", looked_in.display())
}
""")
# Use the app sandbox for game data; never fall back to temporary storage.
start = src / "main.rs"
replace(start, "    ios_start();", '''    if let Err(error) = ios_start() {
        eprintln!("LECM engine startup: {error}");
        std::process::exit(1);
    }''')
a = start.read_text()
first = a.index("/// iOS starts the app")
last = a.index("/// The JVM raises", first)
start.write_text(a[:first] + '''/// Prepare only writable game storage before the engine starts UIKit.
#[cfg(target_os = "ios")]
fn ios_start() -> std::io::Result<()> {
    let support = horizon_client::ios_paths::app_support()?;
    let game = horizon_client::ios_paths::game_dir(&support);
    std::fs::create_dir_all(&game)?;
    std::env::set_current_dir(&game)?;
    logging::set_game_home(game);
    horizon_ios_sys::keyboard::observe();
    horizon_protocol::install_system_srv_lookup(horizon_ios_sys::dns::query_srv);
    Ok(())
}

''' + a[last:])
game = src / "game.rs"
replace(game,
        "let sibling = horizon_client::ios_paths::resources(&horizon_client::ios_paths::documents());",
        "let sibling = horizon_client::ios_paths::resources(&horizon_client::ios_paths::app_support()?);")
# Keep prepared resources untouched: skip the optional touch texture download
# and automatic server-list write in iOS builds.
text = game.read_text()
anchor = "    // iOS: the touch controls' textures"
if text.count(anchor) != 1:
    raise ValueError("upstream iOS touch texture bootstrap changed")
first = text.index(anchor)
last = text.index("    let threads = settings.horizon.worker_threads();", first)
if "android_resources::controls_parallel(vanilla_root)" not in text[first:last]:
    raise ValueError("iOS touch texture install anchor changed")
game.write_text(text[:first] + text[last:])
replace(game, '''    if !options.offscreen && !synchronous_startup(&options) {
        horizon_client::heartbeat::start();''', '''    #[cfg(not(target_os = "ios"))]
    if !options.offscreen && !synchronous_startup(&options) {
        horizon_client::heartbeat::start();''')
sprites = horizon / "crates/horizon-client-render/src/sprites.rs"
replace(sprites, '''            disk: crate::sprite_cache::SpriteCache::open(root),''',
        '''            // The iOS startup probe never writes a sprite cache into prepared resources.
            disk: if cfg!(target_os = "ios") {
                None
            } else {
                crate::sprite_cache::SpriteCache::open(root)
            },''')

# LECM uses its own icon art in the original Horizon iOS touch targets.
touch = horizon / "crates/horizon-client-render/src/touch.rs"
shutil.copyfile(project / "engine-probe/LECMTouchFallback.rs", touch.with_name("lecm_touch_fallback.rs"))
replace(touch, "mod editor;\n", """mod editor;
#[path = "lecm_touch_fallback.rs"]
mod lecm_touch_fallback;
""")
replace(touch, """            if control == Control::Move {
                if self.settings.mode == Mode::Dpad {""", """            if cfg!(target_os = "ios") {
                lecm_touch_fallback::draw(
                    self, b, a, control, [x, y, size, size], &state, held, color,
                );
            } else if control == Control::Move {
                if self.settings.mode == Mode::Dpad {""")

# Offer LECM's own server once, on the actual in-game multiplayer screen.
# Use the upstream NBT prepend operation to preserve all existing fields.
multiplayer = src / "multiplayer.rs"
replace(multiplayer, """    pub fn list(saves: &Path) -> Self {
        let servers = servers::load(&servers_file(saves));""", """    pub fn list(saves: &Path) -> Self {
        #[cfg(target_os = "ios")]
        let _ = Self::offer_lecm_official(saves);
        let servers = servers::load(&servers_file(saves));""")
replace(multiplayer, "    pub fn list(saves: &Path) -> Self {", """    #[cfg(any(target_os = "ios", test))]
    fn offer_lecm_official(saves: &Path) -> std::io::Result<()> {
        const ADDRESS: &str = "play.edgerunners.cn:31576";
        const NAME: &str = "LECM 官方服务器";
        let file = servers_file(saves);
        let marker = file.with_file_name("lecm_official_server.txt");
        let _guard = SAVING.lock();
        if marker.try_exists()? {
            return Ok(());
        }
        let already_present = servers::load(&file)
            .iter()
            .any(|entry| address_key(&entry.ip) == address_key(ADDRESS));
        if !already_present {
            // Fails without replacing a malformed or unreadable servers.dat.
            servers::prepend(&file, &ServerEntry::new(NAME, ADDRESS))?;
        }
        // Write only after success, so removing the default never adds it back.
        std::fs::write(marker, ADDRESS)
    }

    pub fn list(saves: &Path) -> Self {""")
