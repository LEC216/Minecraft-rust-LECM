"""Apply LECM's in-game language keys to the pinned Horizon iOS source."""
import json
import re


PRINTF_SLOTS = re.compile(r"%(?:[1-9][0-9]*\$)?s")


def apply_localization(crates):
    render = crates / "horizon-client-render/src"
    client = crates / "horizon-client/src"
    locales = crates / "horizon-client/assets/horizon/lang"
    entries = {"lecm.button.touch_layout": ("Customize touch controls", "自定义按键布局")}

    def key(name, english, chinese):
        ident = f"lecm.{name}"
        if ident in entries and entries[ident] != (english, chinese):
            raise ValueError(f"conflicting translations: {ident}")
        if PRINTF_SLOTS.findall(english) != PRINTF_SLOTS.findall(chinese):
            raise ValueError(f"mismatched format slots: {ident}")
        entries[ident] = (english, chinese)
        return ident

    def replace(source, old, new, *, count=1):
        found = source.count(old)
        if found != count:
            raise ValueError(f"localization anchor expected {count}, found {found}: {old!r}")
        return source.replace(old, new)

    p = render / "options_ui.rs"
    src = p.read_text(encoding="utf-8")
    captions = [
        ("TouchMode", "Control scheme", "操作方案"),
        ("TouchCrosshairGestures", "Touch gestures", "触控手势"),
        ("TouchMouseSensitivity", "Virtual mouse sensitivity", "虚拟鼠标灵敏度"),
        ("TouchAnalog", "360-degree movement", "全方向移动"),
        ("TouchCircleSize", "Touch circle size", "触控圆圈大小"),
        ("TouchAttackSide", "Attack indicator side", "攻击指示器位置"),
        ("TouchHorizontalMargin", "HUD margins: left / right", "HUD 左右边距"),
        ("TouchVerticalMargin", "HUD margins: top / bottom", "HUD 上下边距"),
        ("TouchSensitivity", "Touch sensitivity", "触控灵敏度"),
        ("TouchSensitivityHorizontal", "Horizontal sensitivity", "水平灵敏度"),
        ("TouchSensitivityVertical", "Vertical sensitivity", "垂直灵敏度"),
        ("TouchOffhand", "Swap hands button", "交换双手物品键"),
        ("TouchShield", "Raise shield with", "举盾方式"),
        ("TouchButtonScale", "Control button size", "按键大小"),
        ("TouchInteract", "Interact button", "交互键"),
        ("TouchLeftHand", "Left handed", "左手模式"),
        ("TouchSprintButton", "Sprint button", "疾跑键"),
        ("TouchSprintToggle", "Toggle sprint button", "切换疾跑键"),
        ("TouchInventoryControls", "Controls in inventory", "物品栏内的触控按键"),
        ("TouchSwapJumpSneak", "Swap jump / sneak", "互换跳跃与潜行键"),
        ("TouchAutoSprint", "Auto Sprint", "自动疾跑"),
        ("DebugGuiScale", "F3 text scale", "F3 文字大小"),
        ("AndroidGyroscope", "Gyroscope aiming", "陀螺仪瞄准"),
        ("AndroidGyroSensitivity", "Gyroscope sensitivity", "陀螺仪灵敏度"),
        ("AndroidInputMode", "Input device", "输入设备"),
    ]
    for variant, en, zh in captions:
        k = key(f"option.{variant.lower()}", en, zh)
        src = replace(src, f'Opt::{variant} => "{en}",', f'Opt::{variant} => "{k}",')

    for variant, en, zh in [
        ("Touch", "Touch Controls", "触控设置"),
        ("NativeMod(_)", "Mod Settings", "模组设置"),
    ]:
        k = key(f"page.{variant.split('(')[0].lower()}", en, zh)
        src = replace(src, f'Page::{variant} => "{en}",', f'Page::{variant} => "{k}",')

    for en, zh, ident in [
        ("Touch Controls...", "触控设置…", "touch_open"),
        ("Customize layout...", "自定义按键布局…", "touch_customize"),
    ]:
        k = key(f"button.{ident}", en, zh)
        src = replace(src, f'Text::literal("{en}")', f'tr("{k}")')
    src = replace(src, 'Text::literal("Controller Settings...")',
                  'tr("horizon.pages.open.controller")')
    k1 = key("input.keypad", "Input profile: D-pad / keypad", "输入方案：方向键／小键盘")
    k2 = key("input.keyboard", "Input profile: Keyboard", "输入方案：键盘")
    src = replace(src, '''Text::literal(if keypad {
                            "Input profile: D-pad / keypad"
                        } else {
                            "Input profile: Keyboard"
                        })''', f'''tr(if keypad {{
                            "{k1}"
                        }} else {{
                            "{k2}"
                        }})''')

    # Match only these display-value strings; never translate persisted enum values or IDs.
    values = [
        ("left", "Left", "左侧"), ("right", "Right", "右侧"),
        ("button", "Button", "按键"), ("sneak", "Sneak", "潜行"),
        ("on", "On", "开"), ("off", "Off", "关"),
        ("on_upper", "ON", "开"), ("off_upper", "OFF", "关"),
        ("auto", "Auto", "自动"),
        ("stick_crosshair", "Joystick & aim crosshair", "摇杆＋准星"),
        ("stick_tap", "Joystick & tap to interact", "摇杆＋点按交互"),
        ("dpad_tap", "D-Pad & tap to interact", "方向键＋点按交互"),
        ("dpad_crosshair", "D-Pad & aim crosshair", "方向键＋准星"),
    ]
    arms = [f'                "{en}" => tr("{key(f"value.{ident}", en, zh)}"),'
            for ident, en, zh in values]
    label_format = key("option.format", "%s: %s", "%s：%s")
    pixels = key("value.pixels", "%s px", "%s 像素")
    src = replace(src, 'return Text::literal(format!("{c}: {value}"));', '''let label = match value.as_str() {
''' + "\n".join(arms) + f'''
                _ => match value.strip_suffix(" px") {{
                    Some(pixels) => Text::translate("{pixels}", &[Text::literal(pixels)]),
                    None => Text::literal(value.as_str()),
                }},
            }};
            return Text::translate("{label_format}", &[tr(c), label]);''')
    p.write_text(src, encoding="utf-8")

    # Translate at draw time, leaving control bindings and hit regions alone.
    def localize_display(path, mapping, old, new):
        src = path.read_text(encoding="utf-8")
        arms = []
        for name, en, zh in mapping:
            k = key(name, en, zh)
            arms.append(f'        "{en}" => crate::lang::get_or("{k}", label),')
        binding = '    let label = match label {\n' + "\n".join(arms) + '\n        _ => label.to_owned(),\n    };\n'
        src = replace(src, old, binding + new)
        path.write_text(src, encoding="utf-8")

    localize_display(client / "touch_ui.rs", [
        ("hud.chat", "Chat", "聊天"), ("hud.keys", "Keys", "按键"),
        ("hud.mouse", "Mouse", "鼠标"), ("hud.mouse_on", "Mouse ON", "鼠标：开"),
        ("hud.back", "Back", "返回"), ("hud.account", "Account", "账号"),
        ("hud.hide_keyboard", "Hide keyboard", "隐藏键盘"),
        ("hud.mouse_right", "RMB", "右键"), ("hud.mouse_left", "LMB", "左键"),
        ("hud.debug_hold", "HoldF3", "长按 F3"), ("hud.debug_on", "F3 ON", "F3：开"),
    ], '    b.text(a, label, x + 4.0, y + 6.0, rgba(245, 245, 245, 255), true);',
       '    b.text(a, &label, x + 4.0, y + 6.0, rgba(245, 245, 245, 255), true);')

    editor = render / "touch/editor.rs"
    src = editor.read_text(encoding="utf-8")
    anchor = '    if let Some((first, second)) = label.split_once(" & ") {'
    editor_labels = [
        ("save", "Done", "保存"), ("cancel", "Cancel", "取消"), ("reset", "Reset", "重置"),
        ("add", "Add buttons...", "显示或隐藏按键"), ("remove", "Remove button", "隐藏按键"),
        ("opacity", "Opacity", "透明度"), ("size", "Size", "大小"),
        ("apply_on", "Apply to all: On", "应用到全部：开"),
        ("apply_off", "Apply to all: Off", "应用到全部：关"),
        ("create", "Create button...", "创建按键…"), ("game_action", "Game action", "游戏操作"),
        ("keyboard_key", "Keyboard key", "键盘按键"), ("previous", "Previous", "上一页"),
        ("back", "Back", "返回"), ("next", "Next", "下一页"),
    ]
    for ident, en, zh in editor_labels:
        key(f"editor.{ident}", en, zh)
    controls = [
        ("move", "Movement", "移动"), ("sprint", "Sprint", "疾跑"),
        ("jump", "Jump / fly up", "跳跃／上升"), ("sneak", "Sneak / fly down", "潜行／下降"),
        ("attack", "Attack / mine", "攻击／挖掘"), ("use", "Use / place", "使用／放置"),
        ("chat", "Chat", "聊天"), ("pause", "Pause", "暂停"),
        ("settings", "Touch settings", "触控设置"), ("inventory", "Inventory", "物品栏"),
        ("debug", "Debug overlay (F3)", "调试信息（F3）"),
        ("perspective", "Camera perspective (F5)", "切换视角（F5）"),
        ("offhand", "Swap hands", "交换双手物品"), ("shield", "Raise shield", "举盾"),
    ]
    for ident, en, zh in controls:
        key(f"control.{ident}", en, zh)
    arms = [
        f'        "{en}" => crate::lang::get_or("lecm.{group}.{ident}", label),'
        for group, labels in (("editor", editor_labels), ("control", controls))
        for ident, en, _ in labels
    ]
    src = replace(src, anchor, '''    let localized = editor_label(label);
    let label = localized.as_str();
''' + anchor)
    src = replace(src, 'fn plate(', '''fn editor_label(label: &str) -> String {
    match label {
''' + "\n".join(arms) + '''
        _ => label.to_owned(),
    }
}

fn plate(''')
    src = replace(src, 'control.name()', 'editor_label(control.name())', count=1)
    src = replace(src, 'if option == 0 { "Size" } else { "Opacity" }',
                  'editor_label(if option == 0 { "Size" } else { "Opacity" })')
    action = key("editor.action", "Action: %s", "操作：%s")
    src = replace(src, '&format!("Action: {}", self.settings.custom_buttons[i].label())',
                  f'&crate::lang::tr("{action}", &[&self.settings.custom_buttons[i].label()])')
    editor.write_text(src, encoding="utf-8")

    p = client / "ios/account_panel.rs"
    src = p.read_text(encoding="utf-8")
    for en, zh, ident in [
        ("Sign in", "登录", "sign_in"), ("Open link", "打开链接", "open"),
        ("Copy code", "复制验证码", "copy"), ("Sign out", "退出登录", "sign_out"),
        ("Close", "关闭", "close"),
    ]:
        src = replace(src, f'=> "{en}",', f'=> "{key(f"account.{ident}", en, zh)}",')
    src = replace(src, 'let label = button.label();', 'let label = crate::lang::get(button.label());')
    src = replace(src, 'HudBatch::text_width(a, label)', 'HudBatch::text_width(a, &label)')
    src = replace(src, '                label,\n', '                &label,\n')
    # Let Chinese wrap while keeping URLs and codes together.
    src = replace(src, "    for word in text.split(' ') {", """    let mut tokens = Vec::new();
    let mut start = 0;
    for (i, ch) in text.char_indices() {
        if matches!(ch, '\\u{2e80}'..='\\u{9fff}' | '\\u{ff00}'..='\\u{ffef}') {
            if i > start {
                tokens.push(&text[start..i]);
            }
            let end = i + ch.len_utf8();
            tokens.push(&text[i..end]);
            start = end;
        } else if ch == ' ' {
            tokens.push(&text[start..i + 1]);
            start = i + 1;
        }
    }
    if start < text.len() {
        tokens.push(&text[start..]);
    }
    for word in tokens {""")
    src = replace(src, 'format!("{line} {word}")', 'format!("{line}{word}")')
    src = replace(src, 'std::mem::replace(&mut line, word.to_owned())',
                  'std::mem::replace(&mut line, word.to_owned()).trim_end().to_owned()')
    p.write_text(src, encoding="utf-8")

    p = client / "game/ios_account.rs"
    src = p.read_text(encoding="utf-8")
    k = key("account.title", "Microsoft account", "Microsoft 账号")
    src = replace(src, '"Microsoft account".to_owned()', f'horizon_client::lang::get("{k}")')
    for ident, en, zh in [
        ("authorize", "3. Sign in and allow access, then come back here.", "3. 登录并授权，然后返回游戏。"),
        ("connecting", "Signing in...", "正在登录…"),
        ("online", "Online-mode servers will accept you.", "现在可以加入开启正版验证的服务器。"),
        ("restoring", "Restoring your Microsoft session...", "正在恢复 Microsoft 登录状态…"),
    ]:
        k = key("account." + ident, en, zh)
        src = replace(src, f'"{en}".into()', f'horizon_client::lang::get("{k}")')
    for ident, en, zh, expr, arg in [
        ("verification_url", "1. Open %s", "1. 打开 %s", 'format!("1. Open {uri}")', "uri"),
        ("verification_code", "2. Enter the code %s (it is copied).", "2. 输入验证码 %s（已复制）。",
         'format!("2. Enter the code {code} (it is copied).")', "code"),
        ("signed_in", "Signed in as %s.", "已登录：%s。",
         'format!("Signed in as {}.", session.name)', "&session.name"),
    ]:
        k = key("account." + ident, en, zh)
        src = replace(src, expr, f'horizon_client::lang::tr("{k}", &[{arg}])')
    k = key("account.why_sign_in",
            "Sign in with the Microsoft account that owns Minecraft: Java Edition to play on online-mode servers. Single player and LAN work without it.",
            "要加入开启正版验证的服务器，请登录拥有《我的世界：Java 版》的 Microsoft 账号。单人游戏和局域网联机无需登录。")
    src, count = re.subn(r'"Sign in with the Microsoft account that owns Minecraft: Java Edition to[^"]+?"\s*\.into\(\)', f'horizon_client::lang::get("{k}")', src)
    if count != 1:
        raise ValueError("account sign-in explanation changed")
    signed_in = "lecm.account.signed_in"
    src = replace(src, 'format!("Signed in as {}.", account.name)',
                  f'horizon_client::lang::tr("{signed_in}", &[&account.name])')
    k = key("account.signed_out", "Signed out. Single player and LAN still work.",
            "已退出登录，仍可进行单人游戏或局域网联机。")
    src = replace(src, '"Signed out. Single player and LAN still work.".into()', f'horizon_client::lang::get("{k}")')
    p.write_text(src, encoding="utf-8")

    p = client / "game/mods.rs"
    src = p.read_text(encoding="utf-8")
    k = key("mods.reloaded", "Mods reloaded", "模组已重新加载")
    src = replace(src, 'Text::literal("Mods reloaded")', f'Text::translate("{k}", &[])')
    src = replace(src, 'Text::literal("Done")', 'Text::translate("gui.done", &[])')
    p.write_text(src, encoding="utf-8")

    p = render / "pack_screen.rs"
    src = p.read_text(encoding="utf-8")
    k = key("pack.use", "Use this pack?", "要使用这个资源包吗？")
    src = replace(src, 'Text::literal("Use this pack?")', f'tr("{k}")')
    k = key("pack.confirm", "Confirm", "确认")
    src = replace(src, 'Text::literal("Confirm")', f'tr("{k}")')
    p.write_text(src, encoding="utf-8")

    p = render / "graphics_ui.rs"
    src = p.read_text(encoding="utf-8")
    k = key("graphics.shortcut", "Shortcut: ", "快捷键：")
    src = replace(src, 'Text::literal("Shortcut: ")', f'Text::literal(lang::get("{k}"))')
    src = replace(src, 'Text::literal("Shortcut: > ")',
                  f'Text::literal(lang::get("{k}")).append(Text::literal("> "))')
    p.write_text(src, encoding="utf-8")

    p = render / "split_profiles.rs"
    src = p.read_text(encoding="utf-8")
    for ident, en, zh in [
        ("forget", "Forget", "移除档案"), ("create", "Create", "创建"),
        ("previous", "Previous", "上一页"), ("next", "Next", "下一页"),
        ("new_open", "New Profile...", "新建档案…"), ("you", " - you", "（你）"),
        ("forget_question", "Forget profile?", "要移除这个档案吗？"),
        ("forget_only", "It leaves this instance's list.", "仅从当前游戏的列表中移除。"),
        ("keep_data", "World progress and settings are kept.", "世界进度和设置仍会保留。"),
        ("new", "New Profile", "新建档案"),
        ("name", "Name (3 to 16 letters, digits, _)", "名称（3–16 个英文字母、数字或下划线）"),
        ("switch", "Switch profile", "切换档案"),
        ("offline", "Offline profiles belong to this instance", "离线档案仅在当前游戏中使用"),
    ]:
        k = key("profiles." + ident, en, zh)
        if ident in ("forget", "create", "previous", "next", "new_open"):
            src = replace(src, f'"{en}".into()', f'lang::get("{k}")')
        elif ident in ("forget_question", "new"):
            src = replace(src, f'Text::literal("{en}")', f'Text::translate("{k}", &[])')
        elif ident == "switch":
            src = replace(src, f'Some(_) => "{en}",', f'Some(_) => "{k}",')
        elif ident == "name":
            src = replace(src, f'let label = "{en}";', f'let label = lang::get("{k}");')
            src = replace(src, 'batch.text(atlas, label, x, top - 14.0', 'batch.text(atlas, &label, x, top - 14.0')
        else:
            src = replace(src, f'"{en}"', f'&lang::get("{k}")')
    src = replace(src, """None => "Who's playing?",""", 'None => "horizon.pages.split_profiles",')
    src = replace(src, '&Text::literal(title)', '&Text::translate(title, &[])')
    k = key("profiles.forget_named", "Forget %s", "移除 %s 的档案")
    src = replace(src, 'format!("Forget {name}")', f'lang::tr("{k}", &[name])')
    p.write_text(src, encoding="utf-8")

    zh_patch = {
        "horizon.pages.shader_options": "着色器设置",
        "horizon.pages.split_profiles": "选择玩家档案",
        "horizon.pages.split_profiles.tooltip": "选择保存在当前游戏目录中的玩家档案。",
        "horizon.shader_options.open": "着色器设置…",
        "horizon.shader_options.profile": "预设",
        "horizon.shader_options.loading": "正在读取着色器包选项…",
    }
    for index, locale in enumerate(("en_us", "zh_cn")):
        path = locales / f"{locale}.json"
        data = json.loads(path.read_text(encoding="utf-8"))
        if data.keys() & entries.keys():
            raise ValueError(f"LECM language keys already exist: {locale}")
        data.update({k: pair[index] for k, pair in entries.items()})
        if locale == "zh_cn":
            data["Battery Mode"] = "Horizon 游戏省电模式"
            for k, v in zh_patch.items():
                data.setdefault(k, v)
        path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
