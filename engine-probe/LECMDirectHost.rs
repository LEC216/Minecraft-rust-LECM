// Included from Horizon's game module, only in the opt-in iOS host build.
use super::*;
use std::{
    ffi::{CString, c_char, c_void},
    sync::{OnceLock, atomic::{AtomicBool, Ordering as AtomicOrdering}},
};
use winit::{
    event_loop::EventLoopProxy,
    platform::ios::{ValidOrientations, WindowAttributesExtIOS, WindowExtIOS},
    raw_window_handle::{HasWindowHandle, RawWindowHandle},
};

unsafe extern "C" {
    fn lecm_swift_display_sample(target: *mut i32, callbacks: *mut i32);
    fn lecm_swift_pace_display(view: *mut c_void, tick: extern "C" fn()) -> i32;
    fn lecm_swift_mount_launcher(parent: *mut c_void) -> i32;
    fn lecm_swift_set_launcher_visible(visible: i32, error: *const c_char);
}

// A display tick posts at most one event. Do not queue up old frames if
// Metal or the game cannot keep up with the display.
static DISPLAY_PACED: AtomicBool = AtomicBool::new(false);
static DISPLAY_TICK_QUEUED: AtomicBool = AtomicBool::new(false);

extern "C" fn display_tick() {
    if !display_pacing_active() || DISPLAY_TICK_QUEUED.swap(true, AtomicOrdering::AcqRel) {
        return;
    }
    if !USER_EVENTS.get().is_some_and(|proxy| proxy.send_event(HostEvent::DisplayTick).is_ok()) {
        DISPLAY_TICK_QUEUED.store(false, AtomicOrdering::Release);
    }
}

pub(super) fn display_pacing_active() -> bool {
    DISPLAY_PACED.load(AtomicOrdering::Acquire)
}

pub(super) fn display_sample() -> (i32, i32) {
    let (mut target, mut callbacks) = (0, 0);
    if display_pacing_active() {
        // Main-thread HUD draw. Swift writes both outputs synchronously.
        unsafe { lecm_swift_display_sample(&mut target, &mut callbacks) };
    }
    (target, callbacks)
}

fn stop_pacing_display() {
    if DISPLAY_PACED.swap(false, AtomicOrdering::AcqRel) {
        unsafe { lecm_swift_pace_display(std::ptr::null_mut(), display_tick) };
    }
}

pub(super) fn pace_display(window: Option<&Arc<Window>>) -> bool {
    let Some(view) = window.and_then(|w| w.window_handle().ok()).and_then(|handle| match handle.as_raw() {
        RawWindowHandle::UiKit(raw) => Some(raw.ui_view.as_ptr()),
        _ => None,
    }) else {
        stop_pacing_display();
        return false;
    };
    let active = unsafe { lecm_swift_pace_display(view, display_tick) } == 1;
    DISPLAY_PACED.store(active, AtomicOrdering::Release);
    active
}

enum HostEvent {
    Start { profile: Option<String>, server: Option<String> },
    DisplayTick,
}

static USER_EVENTS: OnceLock<EventLoopProxy<HostEvent>> = OnceLock::new();
static RETURN_REQUESTED: AtomicBool = AtomicBool::new(false);
static QUIT_REQUESTED: AtomicBool = AtomicBool::new(false);

pub(super) fn request_return() -> bool {
    if USER_EVENTS.get().is_none() { return false; }
    RETURN_REQUESTED.store(true, AtomicOrdering::Release);
    true
}

// A deliberate game-menu Quit is distinct from a load/runtime failure.
pub(super) fn request_quit() -> bool {
    if USER_EVENTS.get().is_none() { return false; }
    QUIT_REQUESTED.store(true, AtomicOrdering::Release);
    true
}

// Keep both calls on the existing UIKit/winit event loop. The caller keeps
// the supplied buffers readable for the duration of either entry point.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lecm_horizon_request_start(name: *const c_char, len: usize) -> i32 {
    unsafe { post_start(name, len, None) }
}

unsafe fn copy_address(address: *const c_char, len: usize) -> Option<String> {
    if address.is_null() || !(1..=255).contains(&len) {
        return None;
    }
    let bytes = unsafe { std::slice::from_raw_parts(address.cast::<u8>(), len) };
    if !bytes[0].is_ascii_alphanumeric() && bytes[0] != b'[' {
        return None;
    }
    if !bytes.iter().all(|b| b.is_ascii_alphanumeric() || b".-_:[]".contains(b)) {
        return None;
    }
    let address = std::str::from_utf8(bytes).ok()?;
    let (host, port) = horizon_protocol::servers::parse_address(address)?;
    if host.is_empty() || port == 0 { return None; }
    Some(address.to_owned())
}

unsafe fn post_start(name: *const c_char, len: usize, server: Option<String>) -> i32 {
    let Some(proxy) = USER_EVENTS.get() else { return 0; };
    let profile = if name.is_null() && len == 0 {
        None
    } else {
        if name.is_null() || !(3..=16).contains(&len) { return 0; }
        let bytes = unsafe { std::slice::from_raw_parts(name.cast::<u8>(), len) };
        if !bytes.iter().all(|c| c.is_ascii_alphanumeric() || *c == b'_') {
            return 0;
        }
        let Ok(name) = std::str::from_utf8(bytes) else { return 0; };
        Some(name.to_owned())
    };
    i32::from(proxy.send_event(HostEvent::Start { profile, server }).is_ok())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lecm_horizon_request_join(
    name: *const c_char, name_len: usize, address: *const c_char, address_len: usize,
) -> i32 {
    let Some(server) = (unsafe { copy_address(address, address_len) }) else { return 0; };
    unsafe { post_start(name, name_len, Some(server)) }
}

fn status_text(value: &serde_json::Value, out: &mut String, depth: usize) {
    if depth > 8 || out.len() >= 480 { return; }
    if let Some(text) = value.as_str() {
        out.extend(text.chars().filter(|c| !c.is_control()).take(120));
    } else if let Some(list) = value.as_array() {
        for child in list.iter().take(16) { status_text(child, out, depth + 1); }
    } else if let Some(object) = value.as_object() {
        if let Some(text) = object.get("text") { status_text(text, out, depth + 1); }
        if let Some(extra) = object.get("extra") { status_text(extra, out, depth + 1); }
    }
}

// Blocks on a status-only request. Call from a worker, not the UIKit thread.
// Returns the bytes written, without a terminator, or zero on failure.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lecm_horizon_server_status(
    address: *const c_char, len: usize, out: *mut u8, capacity: usize,
) -> usize {
    if out.is_null() { return 0; }
    let Some(server) = (unsafe { copy_address(address, len) }) else { return 0; };
    let Ok((status, latency)) = horizon_client::net::ping(&server, Duration::from_secs(3)) else {
        return 0;
    };
    let mut message = String::new();
    status_text(&status["description"], &mut message, 0);
    let version = status["version"]["name"].as_str().unwrap_or_default()
        .chars().filter(|c| !c.is_control()).take(80).collect::<String>();
    let payload = serde_json::json!({
        "message": message, "version": version,
        "online": status["players"]["online"].as_u64().and_then(|v| u32::try_from(v).ok()),
        "maximum": status["players"]["max"].as_u64().and_then(|v| u32::try_from(v).ok()),
        "latency": latency.min(u128::from(u32::MAX)) as u32,
    }).to_string();
    if payload.len() > capacity { return 0; }
    unsafe { std::ptr::copy_nonoverlapping(payload.as_ptr(), out, payload.len()) };
    payload.len()
}

/// Runs only on the initial main thread; UIKit is owned by this winit loop.
pub(crate) fn run() -> Result<()> {
    let loop_ = EventLoop::<HostEvent>::with_user_event().build()?;
    USER_EVENTS.set(loop_.create_proxy()).map_err(|_| "LECM iOS host already running")?;
    loop_.run_app(&mut Host::default())?;
    Ok(())
}

#[derive(Default)]
struct Host {
    window: Option<Arc<Window>>,
    game: Option<App>,
    active: bool,
    game_visible: bool,
}

fn launcher_visible(show: bool, error: Option<&str>) {
    let message = error.and_then(|m| CString::new(m.replace('\0', " ")).ok());
    // Swift copies the optional message synchronously. All host callbacks run
    // on the same UIKit/winit main thread.
    unsafe {
        lecm_swift_set_launcher_visible(
            i32::from(show),
            message.as_ref().map_or(std::ptr::null(), |m| m.as_ptr()),
        );
    }
}

impl Host {
    fn prepare(
        &self,
        window: Arc<Window>,
        event_loop: &ActiveEventLoop,
        profile: Option<String>,
        server: Option<String>,
    ) -> Result<App> {
        // Do not call game::run(): it would enter a second UIKit loop.
        // The embedded path uses the same host asset loader and Loading/App.
        let mut arguments = profile.map_or_else(Vec::new, |name| vec!["--name".to_owned(), name]);
        if let Some(server) = server { arguments.extend(["--server".to_owned(), server]); }
        let options = Options::read_arguments(arguments)?.ok_or("missing iOS launch options")?;
        let vanilla_root = options.resources.clone();
        if let Some(error) = missing_resources(&vanilla_root) { return Err(error.into()); }
        let _ = horizon_client::health::HURT_SERVER.set(native_hooks::hurt_server);
        let _ = horizon_client::block_contact::HOOK.set(native_hooks::block_contact);
        horizon_threads::put_helpers_behind();
        horizon_threads::favour_current();
        horizon_threads::catch_stop_signals();
        horizon_client::spans::enable(options.spikes.is_some());
        mods::register_components(&vanilla_root)?;
        let home = std::env::current_dir()?;
        let early_settings = Settings::load(&home.join("options.txt"));
        Behaviours::set_cache_dir(home.join(".horizon-cache"));
        let mut game = loading_app(options, early_settings, vanilla_root, None, Instant::now())?;
        if let App::Loading(loading) = &mut game {
            loading.window = Some(window);
            loading.lecm_attach_host_window = true;
            loading.resumed(event_loop);
        }
        Ok(game)
    }

    fn reconcile(&mut self, event_loop: &ActiveEventLoop) {
        let quit = QUIT_REQUESTED.swap(false, AtomicOrdering::AcqRel);
        let returned = RETURN_REQUESTED.swap(false, AtomicOrdering::AcqRel);
        let error = match &self.game {
            Some(App::Loading(loading)) => loading.error.as_ref().map(ToString::to_string),
            Some(App::Ready(ready)) => ready.host.error.as_ref().map(ToString::to_string),
            None => None,
        };
        if error.is_some() || returned || quit {
            stop_pacing_display();
            if let Some(mut game) = self.game.take() { game.exiting(event_loop); }
            narrator::stop();
            horizon_client::discord_presence::stop();
            if quit && error.is_none() {
                // The game has run its shutdown and final save before we exit.
                // iOS winit cannot exit its event loop; the side-loaded app
                // intentionally ends the process only for the title-menu Quit.
                horizon_client::logging::flush();
                std::process::exit(0);
            }
            self.game_visible = false;
            if let Some(window) = &self.window {
                window.set_valid_orientations(ValidOrientations::Portrait);
            }
            launcher_visible(true, error.as_deref());
            event_loop.set_control_flow(ControlFlow::Wait);
            return;
        }
        let first_game_frame = match &self.game {
            Some(App::Loading(loading)) => loading.lecm_frame_presented,
            Some(App::Ready(_)) => true,
            None => false,
        };
        if !self.game_visible && first_game_frame {
            if let Some(window) = &self.window {
                window.set_valid_orientations(ValidOrientations::Landscape);
            }
            launcher_visible(false, None);
            self.game_visible = true;
        }
    }
}

impl ApplicationHandler<HostEvent> for Host {
    fn resumed(&mut self, event_loop: &ActiveEventLoop) {
        self.active = true;
        if let Some(game) = &mut self.game {
            game.resumed(event_loop);
            self.reconcile(event_loop);
            return;
        }
        if self.window.is_none() {
            let attributes = Window::default_attributes()
                .with_title("LECM")
                .with_valid_orientations(ValidOrientations::Portrait);
            let window = match event_loop.create_window(attributes) {
                Ok(w) => w,
                Err(error) => { log::error!("LECM window: {error}"); return; }
            };
            let Ok(raw) = window.window_handle() else { log::error!("LECM: UIKit window unavailable"); return; };
            let RawWindowHandle::UiKit(raw) = raw.as_raw() else { log::error!("LECM: expected UIKit window"); return; };
            let Some(parent) = raw.ui_view_controller else { log::error!("LECM: UIKit controller unavailable"); return; };
            // Swift borrows the controller for this main-thread callback. The
            // owned winit window remains alive for the lifetime of the host.
            if unsafe { lecm_swift_mount_launcher(parent.as_ptr()) } != 1 {
                log::error!("LECM: could not mount the SwiftUI launcher");
                return;
            }
            self.window = Some(Arc::new(window));
        }
        event_loop.set_control_flow(ControlFlow::Wait);
    }

    fn suspended(&mut self, event_loop: &ActiveEventLoop) {
        stop_pacing_display();
        self.active = false;
        if let Some(game) = &mut self.game { game.suspended(event_loop); }
    }

    fn user_event(&mut self, event_loop: &ActiveEventLoop, event: HostEvent) {
        let HostEvent::Start { profile, server } = event else {
            DISPLAY_TICK_QUEUED.store(false, AtomicOrdering::Release);
            if self.active && self.game_visible && display_pacing_active() {
                if let (Some(game), Some(window)) = (&mut self.game, &self.window) {
                    game.window_event(event_loop, window.id(), WindowEvent::RedrawRequested);
                }
                self.reconcile(event_loop);
            }
            return;
        };
        if self.game.is_some() { return; }
        if !self.active {
            launcher_visible(true, Some("LECM is not active"));
            return;
        }
        let Some(window) = self.window.clone() else { return; };
        match self.prepare(window, event_loop, profile, server) {
            Ok(game) => {
                self.game = Some(game);
                self.reconcile(event_loop);
            }
            Err(error) => launcher_visible(true, Some(&error.to_string())),
        }
    }

    fn window_event(&mut self, event_loop: &ActiveEventLoop, id: WindowId, event: WindowEvent) {
        if display_pacing_active() && matches!(&event, WindowEvent::RedrawRequested) {
            // UIKit's own redraw can arrive too. The display tick is the
            // only frame source for this mode.
            return;
        }
        if self.game_visible || !matches!(&event, WindowEvent::Touch(_) | WindowEvent::KeyboardInput { .. }) {
            if let Some(game) = &mut self.game { game.window_event(event_loop, id, event); }
        }
        self.reconcile(event_loop);
    }

    fn device_event(&mut self, event_loop: &ActiveEventLoop, id: DeviceId, event: DeviceEvent) {
        if self.game_visible {
            if let Some(game) = &mut self.game { game.device_event(event_loop, id, event); }
        }
        self.reconcile(event_loop);
    }

    fn about_to_wait(&mut self, event_loop: &ActiveEventLoop) {
        if !self.active && display_pacing_active() {
            stop_pacing_display();
        }
        if let Some(game) = &mut self.game { game.about_to_wait(event_loop); }
        self.reconcile(event_loop);
    }

    fn exiting(&mut self, event_loop: &ActiveEventLoop) {
        stop_pacing_display();
        if let Some(game) = &mut self.game { game.exiting(event_loop); }
    }

    fn memory_warning(&mut self, event_loop: &ActiveEventLoop) {
        if let Some(game) = &mut self.game { game.memory_warning(event_loop); }
    }
}
