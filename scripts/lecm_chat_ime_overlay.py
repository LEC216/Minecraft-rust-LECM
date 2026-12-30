"""Use a native UITextField for committed text in iPhone Horizon chat only."""
from pathlib import Path
import shutil


def apply_chat_ime(project: Path, src: Path, replace_once) -> None:
    shutil.copyfile(project / "engine-probe/LECMChatIME.rs", src / "lecm_chat_ime.rs")
    game = src / "game.rs"
    replace_once(game, "mod ime;", """mod ime;
#[cfg(target_os = "ios")]
#[allow(unsafe_code)]
#[path = "lecm_chat_ime.rs"]
mod lecm_chat_ime;""")
    ime = src / "game/ime.rs"
    replace_once(ime, "    pub(super) fn sync_ime(&mut self) {", """    pub(super) fn sync_ime(&mut self) {
        #[cfg(target_os = "ios")]
        if self.lecm_sync_ios_chat() {
            return;
        }""")
    replace_once(ime, "        preedit::draw_overlay(hud, &self.gui.atlas);", """        #[cfg(target_os = "ios")]
        if super::lecm_chat_ime::active() {
            let _ = preedit::take_text_input_area();
            return;
        }
        preedit::draw_overlay(hud, &self.gui.atlas);""")

    chat = src / "game/chat.rs"
    # Reuse Horizon's keep-open submit path only for the native iOS field.
    replace_once(chat, """                if self.ui.in_bed_chat && self.sleeping.is_some() {
                    screen.suggest_command(&m, &c, "");""", """                #[cfg(target_os = "ios")]
                let continuous = super::lecm_chat_ime::active();
                #[cfg(not(target_os = "ios"))]
                let continuous = false;
                if continuous || (self.ui.in_bed_chat && self.sleeping.is_some()) {
                    if continuous {
                        self.ui.chat_draft = None;
                        self.ui.chat_draft_shown = false;
                    }
                    screen.suggest_command(&m, &c, "");""")
    replace_once(chat, "    pub(super) fn close_chat(&mut self, reason: ChatExit) {", """    pub(super) fn close_chat(&mut self, reason: ChatExit) {
        // Also covers Escape and any send through the platform fallback.
        #[cfg(target_os = "ios")]
        self.lecm_stop_ios_chat();""")

    host = src / "lecm_direct_host.rs"
    replace_once(host,
        "fn launcher_visible(show: bool, error: Option<&str>) {",
        """fn launcher_visible(show: bool, error: Option<&str>) {
    if show {
        super::lecm_chat_ime::deactivate();
        crate::platform::hide();
    }""")
    replace_once(host,
        "    fn suspended(&mut self, event_loop: &ActiveEventLoop) {",
        """    fn suspended(&mut self, event_loop: &ActiveEventLoop) {
        super::lecm_chat_ime::deactivate();
        crate::platform::hide();""")
