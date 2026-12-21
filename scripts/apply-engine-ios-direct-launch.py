"""Install the direct-launch host in a pinned, already patched iOS static entry."""
import json
import re
import shutil
import sys
from pathlib import Path

from lecm_chat_ime_overlay import apply_chat_ime
from lecm_game_localization import apply_localization

project = Path(sys.argv[1])
src = Path(sys.argv[2]) / "crates/horizon-client/src"


def replace_once(path: Path, old: str, new: str) -> None:
    source = path.read_text()
    if source.count(old) != 1:
        raise ValueError(f"direct-launch anchor changed: {path.name}: {old!r}")
    path.write_text(source.replace(old, new, 1))


game = src / "game.rs"
host = src / "lecm_direct_host.rs"
if host.exists():
    raise ValueError("LECM direct launcher already applied")
shutil.copyfile(project / "engine-probe/LECMDirectHost.rs", host)
with game.open("a") as source:
    source.write("""

// LECM's combined iPhoneOS app owns exactly one UIKit/winit event loop.
#[cfg(target_os = "ios")]
#[allow(unsafe_code)]
#[path = "lecm_direct_host.rs"]
pub(crate) mod lecm_direct_host;
""")

replace_once(game, """    #[cfg(not(target_os = "android"))]
    events.exit();
    #[cfg(target_os = "android")]
    let _ = events;
}""", """    #[cfg(target_os = "ios")]
    if lecm_direct_host::request_return() {
        return;
    }
    #[cfg(not(target_os = "android"))]
    events.exit();
    #[cfg(target_os = "android")]
    let _ = events;
}""")

# An explicit title-screen Quit must close the side-loaded app, but other
# exit_app callers (including initialization errors) still recover the launcher.
replace_once(game, """            Action::Quit => crate::game::exit_app(event_loop),""", """            Action::Quit => {
                #[cfg(target_os = "ios")]
                if lecm_direct_host::request_quit() {
                    return Ok(());
                }
                crate::game::exit_app(event_loop);
            }""")

# An attached window is not equivalent to an initialized renderer: supply
# the existing winit window while still following the normal first-init path.
text = game.read_text()
anchor = text.index("impl Loading {")
a = text.index("    fn resumed(&mut self, event_loop: &ActiveEventLoop) {", anchor)
b = text.index("    fn window_event", a)
block = text[a:b]
if block.count("        if self.window.is_some() {\n            return;\n        }\n") != 1:
    raise ValueError("Loading::resumed existing-window guard changed")
block = block.replace(
    "        if self.window.is_some() {\n            return;\n        }\n",
    """        let attaching_host = std::mem::take(&mut self.lecm_attach_host_window);
        if self.window.is_some() && !attaching_host {
            return;
        }
""",
)
old = "        let window = match event_loop.create_window("
if block.count(old) != 1:
    raise ValueError("Loading::resumed create-window anchor changed")
block = block.replace(old, """        let window = if let Some(window) = self.window.clone() {
            window
        } else { match event_loop.create_window(""")
end = "        };\n        horizon_client::telemetry::note_display(&window);"
if block.count(end) != 1:
    raise ValueError("Loading::resumed create-window end changed")
block = block.replace(end, """        }};
        horizon_client::telemetry::note_display(&window);""")
game.write_text(text[:a] + block + text[b:])

replace_once(game, "    shown: bool,", "    shown: bool,\n    lecm_attach_host_window: bool,\n    lecm_frame_presented: bool,")
replace_once(game, "        shown: false,", "        shown: false,\n        lecm_attach_host_window: false,\n        lecm_frame_presented: false,")
replace_once(game, """                Ok(true) => {
                    self.menu.entry_presented""", """                Ok(true) => {
                    self.lecm_frame_presented = true;
                    self.menu.entry_presented""")

entry = src / "lecm_startup_entry.rs"
with entry.open("a") as source:
    source.write("""

/// Start the single UI event loop; the game is not initialized until a tap.
#[cfg(target_os = "ios")]
#[allow(unsafe_code)]
#[unsafe(no_mangle)]
pub extern "C" fn lecm_horizon_enter_host_ios() -> i32 {
    horizon_threads::configure_allocator();
    std::hint::black_box(&MOD_API_LEVEL);
    horizon_client::telemetry::mark_start();
    if let Err(error) = ios_start() {
        eprintln!("LECM embedded host: {error}");
        return 1;
    }
    let home = logging::game_home();
    logging::init(&home, "Render thread");
    crash::install(home, "client");
    raise_open_file_limit();
    if let Err(error) = game::lecm_direct_host::run() {
        log::error!("LECM embedded host: {error}");
        logging::flush();
        return 1;
    }
    0
}
""")

# Import, content loading, game runtime and both menus use the same absolute
# directory. Keep the existing location so 0.0.13 imports remain installed.
mods = src / "game/mods.rs"
with mods.open("a") as source:
    source.write("""
#[cfg(target_os = "ios")]
pub(super) fn lecm_mod_dir() -> PathBuf {
    horizon_client::ios_paths::app_support()
        .map(|support| horizon_client::ios_paths::mods_dir(&support))
        .unwrap_or_else(|_| Game::options_path().with_file_name(mod_list::DIR))
}

#[cfg(all(target_os = "ios", feature = "mods"))]
pub(super) fn lecm_menu_mods() -> Vec<Installed> {
    // The lightweight title menu is drawn before Game::start_mods.
    // Only read manifests here: never instantiate a guest to list it.
    horizon_mods::find(&lecm_mod_dir()).into_iter().map(|path| {
        match horizon_mods::Package::read(&path) {
            Ok(package) => Installed {
                id: package.manifest.id,
                title: format!("{} {}", package.manifest.name, package.manifest.version),
                description: package.manifest.description,
                problem: None,
                dev: false,
                has_settings: false,
                native: None,
            },
            Err(error) => Installed {
                id: String::new(),
                title: path.file_name().unwrap_or_default().to_string_lossy().into_owned(),
                description: String::new(),
                problem: Some(error),
                dev: false,
                has_settings: false,
                native: None,
            },
        }
    }).collect()
}
""")


def platform_path(path, original, ios, expected=1):
    source = path.read_text()
    if source.count(original) != expected:
        raise ValueError(f"mod directory anchor changed in {path.name}")
    indent = original[:len(original) - len(original.lstrip())]
    path.write_text(source.replace(original, "\n".join([
        indent + '#[cfg(not(target_os = "ios"))]', original,
        indent + '#[cfg(target_os = "ios")]', ios,
    ])))


platform_path(mods,
    "    let mut paths = horizon_mods::find(&here.join(mod_list::DIR));",
    "    let mut paths = horizon_mods::find(&lecm_mod_dir());")
platform_path(mods,
    "        let dir = Self::options_path().with_file_name(mod_list::DIR);",
    "        let dir = lecm_mod_dir();", expected=2)
replace_once(mods, "        let mut paths = horizon_mods::find(&dir);", """        let mut paths = horizon_mods::find(&dir);
        #[cfg(target_os = "ios")]
        log::info!("LECM: Horizon discovered {} installed mod(s)", paths.len());""")
menu = src / "game/startup_menu.rs"
replace_once(menu, "    fn open_menu_options(&mut self, page: Page) {",
    """    fn open_menu_options(&mut self, page: Page) {
        #[cfg(all(target_os = "ios", feature = "mods"))]
        { self.settings.mods.installed = mods::lecm_menu_mods(); }""")
platform_path(menu,
    "                    let dir = Game::options_path().with_file_name(horizon_client::mod_list::DIR);",
    "                    let dir = mods::lecm_mod_dir();")
platform_path(src / "game/options.rs",
    "                    let dir = Self::options_path().with_file_name(horizon_client::mod_list::DIR);",
    "                    let dir = super::mods::lecm_mod_dir();")

# Give the existing touch editor a visible iPhone entry from the pause menu.
# The same rectangle list drives drawing, hit testing and keyboard focus.
screens = src / "game/screens.rs"
replace_once(screens,
    "    let (grid_w, grid_h) = (212.0, 166.0 + if row3 { 24.0 } else { 0.0 });",
    """    let edit_row = if cfg!(target_os = "ios") { 24.0 } else { 0.0 };
    let (grid_w, grid_h) = (212.0, 166.0 + edit_row + if row3 { 24.0 } else { 0.0 });""")
replace_once(screens, """        (
            x0 + 4.0,
            y0 + 146.0 + down,""", """    ]);
    #[cfg(target_os = "ios")]
    v.push((x0 + 4.0, y0 + 146.0 + down, 204.0, "", 16, true));
    let edit_row = if cfg!(target_os = "ios") { 24.0 } else { 0.0 };
    v.push((
            x0 + 4.0,
            y0 + 146.0 + down + edit_row,""")
replace_once(screens, """            2,
            true,
        ),
    ]);
    v""", """            2,
            true,
    ));
    v""")
replace_once(screens, """                (14, Some((label, _))) => label.clone(),
                _ => Text::translate(key, &[]),""", """                (14, Some((label, _))) => label.clone(),
                #[cfg(target_os = "ios")]
                (16, _) => Text::translate("lecm.button.touch_layout", &[]),
                _ => Text::translate(key, &[]),""")
replace_once(screens, """            2 => self.close_world()?,""", """            #[cfg(target_os = "ios")]
            16 => {
                self.open_options_at(false, horizon_client::options_ui::Page::Touch);
                self.handle_option_events(vec![horizon_client::options_ui::Event::TouchControls])?;
            }
            2 => self.close_world()?,""")

# Above 60 Hz the direct host uses the iOS display clock, without another
# render loop. Keep Horizon's existing path for every other frame-rate mode.
replace_once(game, """        if let Some(w) = &self.window {
            if self.options.offscreen {
                // Offscreen frames don't wait""", """        #[cfg(target_os = "ios")]
        {
            let window = self.window.as_ref().filter(|_| {
                self.focused && self.title.is_none() && self.screen == Screen::Playing
                    && !self.options.offscreen && self.options.frames.is_none()
                    && !self.options.paced_by_split && self.framerate_limit() >= 120
            });
            if lecm_direct_host::pace_display(window) {
                event_loop.set_control_flow(ControlFlow::Wait);
                return;
            }
        }
        if let Some(w) = &self.window {
            if self.options.offscreen {
                // Offscreen frames don't wait""")
replace_once(game, """        if self.pending_save.is_some() {
            match self.poll_closing_save()""", """        if self.pending_save.is_some() {
            #[cfg(target_os = "ios")]
            lecm_direct_host::pace_display(None);
            match self.poll_closing_save()""")
replace_once(src / "game/options.rs", """        let limit = self.framerate_limit();
        match self.settings.horizon.pacing {""", """        let limit = self.framerate_limit();
        #[cfg(target_os = "ios")]
        if limit >= 120 && super::lecm_direct_host::display_pacing_active() {
            // CADisplayLink already paces these frames; sleeping here risks
            // missing the next display tick and halving the observed rate.
            return;
        }
        match self.settings.horizon.pacing {""")

# The existing CPU sample excludes surface acquisition. Expose that wait
# separately and compare the actual iOS callbacks with the effective cap.
overlay = src / "perf_overlay.rs"
replace_once(overlay, "pub struct FrameGraph {", """pub struct FrameGraph {
    pub lecm_display: Option<(u32, i32, bool, i32, i32, f32)>,""")
replace_once(overlay, '            format!("cpu {cpu:.1}  gpu {gpu:.1} ms"),\n        ];', '''            format!("cpu {cpu:.1}  gpu {gpu:.1} ms"),
        ];
        let mut lines = Vec::from(lines);
        if let Some((requested, cap, battery, target, callbacks, wait)) = self.lecm_display {
            let power = if battery { " BAT" } else { "" };
            lines.push(format!("set {requested} cap {cap}{power}"));
            lines.push(format!("iOS {target} cb {callbacks}"));
            lines.push(format!("acquire {wait:.1} ms"));
        }''')
replace_once(game, "        self.draw_debug_overlay(b, safe_size);", """        self.draw_debug_overlay(b, safe_size);
            #[cfg(target_os = "ios")]
            if self.settings.horizon.overlay != horizon_client::graphics::Overlay::Off {
                let (target, callbacks) = lecm_direct_host::display_sample();
                let wait = self.renderer.as_ref().map_or(0.0, |r| r.last_wait.as_secs_f32() * 1000.0);
                self.frame_graph.lecm_display = Some((
                    self.settings.max_fps, self.framerate_limit(), self.settings.horizon.battery,
                    target, callbacks, wait,
                ));
            }""")

# Keep the performance overlay out of interactive menus on iPhone.
replace_once(game, """            self.frame_graph
                .draw(self.settings.horizon.overlay, b, &self.gui.atlas);""", """            if !cfg!(target_os = "ios") || self.screen == Screen::Playing {
                self.frame_graph
                    .draw(self.settings.horizon.overlay, b, &self.gui.atlas);
            }""")

# Read the same first-run files that Swift uses before the engine is launched.
# Replace only the missing-file fallback. Saved settings keep their own parser.
store = (project / "Core/Sources/LECMCore/HorizonGraphicsSettings.swift").read_text()
render = src.parent.parent / "horizon-client-render/src"
for name, filename in (("options", "settings.rs"), ("graphics", "graphics.rs")):
    match = re.search(r'case \.' + name + r':\s+return ("(?:[^"\\]|\\.)*")', store)
    if match is None:
        raise ValueError(f"missing first-run settings for {name}")
    config = json.dumps(json.loads(match[1]))
    path = render / filename
    original = path.read_text()
    start = original.index("    fn first_run() -> Self {")
    end = original.index("\n    }", start) + len("\n    }")
    replace_once(path, original[start:end], f"""    fn first_run() -> Self {{
        if cfg!(target_os = "ios") {{
            Self::parse({config})
        }} else {{
            Self::default()
        }}
    }}""")

apply_chat_ime(project, src, replace_once)
apply_localization(src.parent.parent)
