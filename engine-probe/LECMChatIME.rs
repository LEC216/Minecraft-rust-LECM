//! Chat-only bridge to UIKit's real UITextInput responder. All calls are on
//! the event-loop main thread; UIKit uses a queue rather than reentering Game.
use super::{Game, Screen};
use horizon_client::{preedit, screen_draw::Measure};
use std::{cell::RefCell, ffi::c_void};
use winit::{
    keyboard::KeyCode,
    raw_window_handle::{HasWindowHandle, RawWindowHandle},
};

unsafe extern "C" {
    fn lecm_swift_chat_show(
        view: *mut c_void, session: u64, text: *const u8, length: usize,
        cursor: usize, anchor: usize,
    ) -> i32;
    fn lecm_swift_chat_update(
        session: u64, text: *const u8, length: usize, cursor: usize, anchor: usize,
    ) -> i32;
    fn lecm_swift_chat_hide(session: u64);
}

const MAX_BUFFER: usize = 4096;

#[derive(Clone, PartialEq, Eq)]
struct Snapshot {
    text: String,
    cursor: usize,
    anchor: usize,
}

#[derive(Default)]
struct Pending {
    edit: Option<Snapshot>,
    submissions: Vec<Snapshot>,
    ended: bool,
}

#[derive(Default)]
struct State {
    generation: u64,
    active: Option<u64>,
    fallback: bool,
    mirrored: Option<Snapshot>,
    pending: Pending,
}

thread_local! {
    static STATE: RefCell<State> = RefCell::new(State::default());
}

pub(super) fn active() -> bool {
    STATE.with(|state| state.borrow().active.is_some())
}

pub(super) fn deactivate() -> bool {
    let old = STATE.with(|state| {
        let mut state = state.borrow_mut();
        state.pending = Pending::default();
        state.fallback = false;
        state.mirrored = None;
        state.active.take()
    });
    if let Some(session) = old {
        // Never hold the state borrow while UIKit might invoke its delegate.
        unsafe { lecm_swift_chat_hide(session) };
        preedit::set_preedit(None);
        true
    } else {
        false
    }
}

/// # Safety
/// The Swift caller guarantees the nonempty text buffer is readable for the
/// duration of this synchronous call. No pointer is retained.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lecm_horizon_chat_event(
    session: u64, kind: u32, text: *const u8, length: usize, cursor: usize, anchor: usize,
) {
    STATE.with(|state| {
        let mut state = state.borrow_mut();
        if state.active != Some(session) {
            return;
        }
        match kind {
            0 if length <= MAX_BUFFER && (length == 0 || !text.is_null()) => {
                let bytes = if length == 0 { &[] } else {
                    unsafe { std::slice::from_raw_parts(text, length) }
                };
                if let Ok(text) = std::str::from_utf8(bytes) {
                    state.pending.edit = Some(Snapshot { text: text.to_owned(), cursor, anchor });
                }
            }
            1 => {
                if let Some(message) = state.pending.edit.take() {
                    state.pending.submissions.push(message);
                }
            }
            2 => state.pending.ended = true,
            _ => {}
        }
    });
}

fn byte_at(text: &str, chars: usize) -> usize {
    text.char_indices().nth(chars).map_or(text.len(), |(index, _)| index)
}

/// One Unicode-scalar replace operation after trimming the common prefix and
/// suffix. Backspace, candidate commits, paste and edit-in-place all use it.
fn edit<'a>(before: &str, after: &'a str) -> (usize, usize, &'a str) {
    let prefix = before.chars().zip(after.chars()).take_while(|(a, b)| a == b).count();
    let before_len = before.chars().count();
    let after_len = after.chars().count();
    let suffix = before.chars().rev().zip(after.chars().rev())
        .take(before_len.min(after_len) - prefix)
        .take_while(|(a, b)| a == b).count();
    let from = byte_at(after, prefix);
    let to = byte_at(after, after_len - suffix);
    (prefix, before_len - suffix, &after[from..to])
}

impl Game<'_> {
    pub(super) fn lecm_stop_ios_chat(&mut self) {
        deactivate();
        crate::platform::hide();
        if self.ime_allowed {
            if let Some(window) = &self.window {
                window.set_ime_allowed(false);
            }
        }
        self.ime_allowed = false;
        self.ime_area = None;
        preedit::set_preedit(None);
    }

    fn lecm_chat_snapshot(&self) -> Option<Snapshot> {
        let input = &self.ui.chat_screen.as_ref()?.input;
        Some(Snapshot {
            text: input.value.clone(),
            cursor: input.cursor,
            anchor: input.highlight,
        })
    }

    fn lecm_chat_select(&mut self, cursor: usize, anchor: usize) {
        if let Some(chat) = self.ui.chat_screen.as_mut() {
            let m = Measure(&self.gui.atlas.font);
            chat.input.move_cursor_to(&m, anchor, false);
            chat.input.move_cursor_to(&m, cursor, true);
        }
    }

    fn lecm_apply_chat_snapshot(&mut self, proposed: &Snapshot) {
        let Some(before) = self.lecm_chat_snapshot() else { return; };
        if before.text != proposed.text {
            let (start, end, replacement) = edit(&before.text, &proposed.text);
            self.lecm_chat_select(end, start);
            if replacement.is_empty() {
                self.chat_key_code(KeyCode::Backspace, None);
            } else {
                // Keep native WIT listeners, filtering, length limits and
                // completion refresh on Horizon's established commit path.
                self.ime_commit(replacement);
            }
            if self.ui.chat_screen.as_ref().is_some_and(|s| s.value() == before.text.as_str()) {
                self.lecm_chat_select(before.cursor, before.anchor);
            }
        }
        if self.ui.chat_screen.as_ref().is_some_and(|s| s.value() == proposed.text.as_str()) {
            self.lecm_chat_select(proposed.cursor, proposed.anchor);
        }
    }

    /// Returns true when the native field processed chat for this frame.
    /// All other screens keep their original winit keyboard and IME path.
    pub(super) fn lecm_sync_ios_chat(&mut self) -> bool {
        if self.screen != Screen::Chat || self.title.is_some() || self.dialog_open()
            || !crate::platform::active() || self.ui.chat_screen.is_none()
        {
            if deactivate() {
                self.ime_allowed = false;
            }
            return false;
        }

        if STATE.with(|state| state.borrow().fallback) {
            return false;
        }
        if !active() {
            let Some(window) = self.window.as_ref() else { return false; };
            let Ok(handle) = window.window_handle() else { return false; };
            let RawWindowHandle::UiKit(view) = handle.as_raw() else { return false; };
            let Some(snapshot) = self.lecm_chat_snapshot() else { return false; };
            // Relinquish winit's UIKeyInput even if our cached flag and UIKit
            // focus got out of step. Only the UITextField should own chat IME.
            window.set_ime_allowed(false);
            self.ime_allowed = false;
            let session = STATE.with(|state| {
                let mut state = state.borrow_mut();
                state.generation = state.generation.wrapping_add(1).max(1);
                let session = state.generation;
                state.active = Some(session);
                state.mirrored = Some(snapshot.clone());
                state.pending = Pending::default();
                session
            });
            // The game retains this window and the string lives through the call.
            let shown = unsafe {
                lecm_swift_chat_show(
                    view.ui_view.as_ptr(), session, snapshot.text.as_ptr(), snapshot.text.len(),
                    snapshot.cursor, snapshot.anchor,
                )
            };
            if shown != 1 {
                deactivate();
                // Do not tear down the winit fallback again on every frame.
                STATE.with(|state| state.borrow_mut().fallback = true);
                return false;
            }
            preedit::set_preedit(None);
            self.ime_area = None;
        }

        // UIKit owns composition while the native chat field is active.
        let pending = STATE.with(|state| std::mem::take(&mut state.borrow_mut().pending));
        // UIKit clears immediately. Preserve each Return even when another
        // message or the next draft arrives before the game polls again.
        for message in pending.submissions {
            self.lecm_apply_chat_snapshot(&message);
            if self.screen != Screen::Chat || !active() { return true; }
            self.chat_key_code(KeyCode::Enter, None);
            if self.screen != Screen::Chat || !active() { return true; }
            STATE.with(|state| state.borrow_mut().mirrored = Some(Snapshot {
                text: String::new(), cursor: 0, anchor: 0,
            }));
        }
        if let Some(snapshot) = pending.edit {
            self.lecm_apply_chat_snapshot(&snapshot);
            STATE.with(|state| state.borrow_mut().mirrored = Some(snapshot));
        }
        if self.screen != Screen::Chat {
            self.lecm_stop_ios_chat();
            return true;
        }
        if pending.ended {
            self.close_chat(super::chat::ChatExit::Intentional);
            return true;
        }

        // Game-side click, history/completion, trimming, or a mod may have
        // edited the field. Reflect the accepted result back without echo.
        if let Some(snapshot) = self.lecm_chat_snapshot() {
            let target = STATE.with(|state| {
                let state = state.borrow();
                (state.mirrored.as_ref() != Some(&snapshot)).then_some(state.active).flatten()
            });
            if let Some(session) = target {
                // UIKit can defer this while a candidate is still marked.
                let applied = unsafe {
                    lecm_swift_chat_update(
                        session, snapshot.text.as_ptr(), snapshot.text.len(),
                        snapshot.cursor, snapshot.anchor,
                    )
                };
                if applied == 1 {
                    STATE.with(|state| state.borrow_mut().mirrored = Some(snapshot));
                }
            }
        }
        true
    }
}

#[cfg(test)]
mod tests {
    use super::{edit, lecm_horizon_chat_event, STATE};

    #[test]
    fn submit_separates_messages_before_the_next_frame() {
        STATE.with(|state| state.borrow_mut().active = Some(7));
        let event = |session, kind, text: &str| unsafe {
            let end = text.chars().count();
            lecm_horizon_chat_event(session, kind, text.as_ptr(), text.len(), end, end);
        };
        for text in ["你好", "第二条🙂"] {
            event(7, 0, text);
            event(7, 1, "");
            STATE.with(|state| assert!(state.borrow().pending.edit.is_none()));
        }
        event(7, 0, "草稿");
        event(6, 2, "");
        STATE.with(|state| assert!(!state.borrow().pending.ended));
        event(7, 2, "");
        STATE.with(|state| {
            let pending = std::mem::take(&mut state.borrow_mut().pending);
            assert!(pending.ended);
            let sent: Vec<_> = pending.submissions.iter().map(|s| s.text.as_str()).collect();
            assert_eq!(sent, ["你好", "第二条🙂"]);
            assert_eq!(pending.edit.unwrap().text, "草稿");
        });
    }

    #[test]
    fn edit_uses_unicode_scalar_offsets_and_never_splits_utf8() {
        assert_eq!(edit("a🙂c", "a你好c"), (1, 2, "你好"));
        assert_eq!(edit("你好🙂", "你🙂"), (1, 2, ""));
        assert_eq!(edit("命令", "/命令"), (0, 0, "/"));
        assert_eq!(edit("", "汉字"), (0, 0, "汉字"));
        assert_eq!(edit("中", "中"), (1, 1, ""));
    }
}
