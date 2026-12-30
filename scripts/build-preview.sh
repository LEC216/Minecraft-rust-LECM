#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
[[ "$(uname -s)" == Darwin ]] || { echo 'Requires macOS and Xcode with the iOS SDK.' >&2; exit 2; }
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
out="$root/dist"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
app="$work/Payload/LECM.app"
mkdir -p "$out" "$app"
swift_mode=()
engine_menu=0
menu_distribution="${LECM_ENGINE_MENU_DISTRIBUTION:-0}"
if [[ "${LECM_ENGINE_MENU_LINK_CHECK:-0}" == 1 && "$menu_distribution" == 1 ]]; then
    echo 'error: choose link-only or menu package, not both.' >&2
    exit 2
fi
if [[ "${LECM_ENGINE_MENU_LINK_CHECK:-0}" == 1 || "$menu_distribution" == 1 ]]; then
    engine_menu=1
    [[ "${LECM_DEVICE_PREPARE:-0}" == 1 && "${LECM_DEVICE_DISTRIBUTION:-0}" == 0 ]]
    swift_mode=(-D LECM_DEVICE_PREPARE)
elif [[ "${LECM_DEVICE_PREPARE:-0}" == 1 ]]; then
    bash "$root/scripts/check-device-preparer.sh" --build-ios-library "$work"
    archive="$work/liblecm_launcher_prepare.a"
    libs="$(cat "$work/native-static-libs")"
    bridge="$root/iOS/LECM-Bridging.h"
    swift_mode=(-D LECM_DEVICE_PREPARE)
else
    bridge="$root/runtime/include/lecm_runtime.h"
    log="$(SDKROOT="$sdk" IPHONEOS_DEPLOYMENT_TARGET=16.0 cargo rustc \
        --manifest-path "$root/runtime/Cargo.toml" --locked --release --target-dir "$work/target" \
        --target aarch64-apple-ios --lib -- --print native-static-libs 2>&1)" || { printf '%s\n' "$log" >&2; exit 1; }
    libs="$(sed -n 's/^note: native-static-libs: //p' <<<"$log" | tail -n1)"
    [[ -n "$libs" ]] || { printf '%s\n' "$log" >&2; exit 1; }
    archive="$work/target/aarch64-apple-ios/release/liblecm_runtime.a"
fi
if [[ "$engine_menu" == 0 ]]; then
    [[ -s "$archive" && -n "$libs" ]]
    read -r -a flags <<<"$libs"
fi
if [[ "$engine_menu" == 1 ]]; then
    LECM_ENGINE_DIRECT_START=1 bash "$root/scripts/check-engine-ios-startup.sh" --build-ios-combined "$work"
    read -r -a horizon_flags < "$work/horizon-native-static-libs"
    for src in "$root/iOS/LECMBootstrap.c" "$root/engine-probe/LECMColdLaunch.c"; do
        xcrun --sdk iphoneos clang -target arm64-apple-ios16.0 -isysroot "$sdk" \
            -std=c17 -Wall -Wextra -Werror -DLECM_ENGINE_DIRECT_START=1 -c "$src" -o "$work/$(basename "$src" .c).o"
    done
    xcrun --sdk iphoneos swiftc -emit-object -whole-module-optimization -parse-as-library -O \
        -sdk "$sdk" -target arm64-apple-ios16.0 -module-name LECM \
        -import-objc-header "$root/iOS/LECM-EngineBridging.h" "${swift_mode[@]}" -D LECM_ENGINE_COLD_START -D LECM_ENGINE_DIRECT_START \
        "$root"/iOS/*.swift "$root"/Core/Sources/LECMCore/*.swift -o "$work/LECM.o"
    # Renderer initialization overflowed the default ~1 MiB iPhone main-thread
    # stack in the 0.0.9 device test. Request 4 MiB without changing guard pages.
    menu_stack_bytes=0x400000
    echo 'Linking Swift launcher, bootstrap and combined Rust archive for iPhoneOS.'
    xcrun --sdk iphoneos swiftc -sdk "$sdk" -target arm64-apple-ios16.0 -framework Metal \
        -Xlinker -stack_size -Xlinker "$menu_stack_bytes" \
        "$work/LECM.o" "$work/LECMBootstrap.o" "$work/LECMColdLaunch.o" \
        "$work/liblecm_horizon_startup_entry.a" "${horizon_flags[@]}" -o "$app/LECM" ||
        { echo 'error: Swift/Rust iPhoneOS link failed.' >&2; exit 1; }
    echo 'Link succeeded; inspecting the resulting iPhoneOS executable.'
    python3 "$root/scripts/check-ios-main-stack.py" "$app/LECM" "$menu_stack_bytes"
    arch="$(xcrun lipo -archs "$app/LECM")" ||
        { echo 'error: lipo could not inspect the executable.' >&2; exit 1; }
    if [[ ! "$arch" =~ ^[[:space:]]*arm64[[:space:]]*$ ]]; then
        printf 'error: expected only arm64; lipo reported: %s\n' "$arch" >&2
        exit 1
    fi
    build_info="$(xcrun vtool -show-build "$app/LECM")" ||
        { echo 'error: vtool could not read the executable platform.' >&2; exit 1; }
    if ! grep -Eiq '^[[:space:]]*platform[[:space:]]+IOS[[:space:]]*$' <<<"$build_info"; then
        printf 'error: expected iPhoneOS (not Simulator or Catalyst); vtool reported:\n%s\n' "$build_info" >&2
        exit 1
    fi
    # These entry points are called inside this executable. They need to be
    # defined, but do not have to be exported from the final executable.
    xcrun nm -U -j "$app/LECM" > "$work/menu-symbols" ||
        { echo 'error: nm could not list defined executable symbols.' >&2; exit 1; }
    missing=0
    for sym in main lecm_horizon_enter_host_ios lecm_horizon_request_start \
        lecm_swift_mount_launcher lecm_swift_set_launcher_visible lecm_swift_pace_display lecm_swift_display_sample lecm_swift_chat_show lecm_swift_chat_update lecm_swift_chat_hide lecm_horizon_chat_event lecm_prepare_probe_run lecm_wasm_run_i32 lecm_hmod_check lecm_hmod_directory lecm_hmod_discoverable; do
        if ! grep -Fxq "_${sym}" "$work/menu-symbols"; then
            printf 'error: missing defined executable symbol: _%s\n' "$sym" >&2
            missing=1
        fi
    done
    (( missing == 0 )) || exit 1
    if [[ "$menu_distribution" == 0 ]]; then
        echo 'Linked launcher, preparer and Horizon into one iPhoneOS executable. No IPA created; not run on a device.'
        exit 0
    fi
    rebuild="$work/rebuild"
    for artifact in LECM.o LECMBootstrap.o LECMColdLaunch.o horizon-native-static-libs; do
        cp "$work/$artifact" "$rebuild/"
    done
    cp "$root/docs/engine-menu-rebuild.txt" "$rebuild/README.txt"
    cp "$root/scripts/relink-engine-preview.sh" "$root/scripts/check-ios-main-stack.py" "$rebuild/"
    printf '%s\n' "$menu_stack_bytes" > "$rebuild/main-stack-bytes"
    git -C "$root" archive --format=tar.gz --output="$rebuild/LECM-source.tar.gz" HEAD
    printf 'LECM: %s\n' "$(git -C "$root" rev-parse HEAD)" >> "$rebuild/build-inputs.txt"
    mkdir "$app/ThirdParty"
    cp "$rebuild"/LICENSE-*.txt "$rebuild/README.txt" "$app/ThirdParty/"
    cp -R "$rebuild/dependencies" "$app/ThirdParty/Dependencies"
elif [[ "${LECM_DEVICE_DISTRIBUTION:-0}" == 1 ]]; then
    [[ "${LECM_DEVICE_PREPARE:-0}" == 1 && -d "$work/rebuild/nclr" ]]
    xcrun --sdk iphoneos swiftc -emit-object -whole-module-optimization -parse-as-library -O \
        -sdk "$sdk" -target arm64-apple-ios16.0 -module-name LECM \
        -import-objc-header "$bridge" "${swift_mode[@]}" \
        "$root"/iOS/*.swift "$root"/Core/Sources/LECMCore/*.swift -o "$work/rebuild/LECM.o"
    xcrun --sdk iphoneos swiftc -sdk "$sdk" -target arm64-apple-ios16.0 -framework Metal \
        "$work/rebuild/LECM.o" "$archive" "${flags[@]}" -o "$app/LECM"
    mkdir -p "$app/ThirdParty"
    cp "$work"/rebuild/nclr/LICENSE-*.txt "$root/docs/device-rebuild.txt" "$app/ThirdParty/"
    cp -R "$work/rebuild/dependencies" "$app/ThirdParty/Dependencies"
    cp "$root/docs/device-rebuild.txt" "$work/rebuild/README.txt"
    cp "$root/scripts/relink-device-preview.sh" "$work/rebuild/"
    cp "$work/native-static-libs" "$work/rebuild/"
    git -C "$root" archive --format=tar.gz --output="$work/rebuild/LECM-source.tar.gz" HEAD
    {
        printf 'LECM: %s\n' "$(git -C "$root" rev-parse HEAD)"
        printf 'NCLR: 45d94ce96040196702624229170080c51f632e64\n'
        rustc --version
        xcodebuild -version
    } > "$work/rebuild/build-inputs.txt"
else
    xcrun --sdk iphoneos swiftc -parse-as-library -O -sdk "$sdk" \
        -target arm64-apple-ios16.0 -framework Metal -module-name LECM \
        -import-objc-header "$bridge" "${swift_mode[@]}" \
        "$archive" "${flags[@]}" \
        "$root"/iOS/*.swift "$root"/Core/Sources/LECMCore/*.swift -o "$app/LECM"
fi
cp "$root/iOS/Info.plist" "$app/Info.plist"
if [[ "$engine_menu" == 1 && "$menu_distribution" == 1 ]]; then
    bash "$root/scripts/stage-bundled-mods.sh" "$app"
fi
if [[ "$menu_distribution" == 1 ]]; then
    /usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 0.0.23' "$app/Info.plist"
    /usr/libexec/PlistBuddy -c 'Set :CFBundleVersion 23' "$app/Info.plist"
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")" == dev.lecm.launcher ]]
fi
xcrun --sdk iphoneos actool "$root/iOS/Assets.xcassets" \
    --compile "$app" --platform iphoneos --minimum-deployment-target 16.0 \
    --target-device iphone --target-device ipad --app-icon AppIcon \
    --output-partial-info-plist "$work/app-icon.plist"
[[ -s "$app/Assets.car" ]]
/usr/libexec/PlistBuddy -c "Merge $work/app-icon.plist" "$app/Info.plist"
/usr/libexec/PlistBuddy -c 'Print :CFBundleIcons:CFBundlePrimaryIcon' "$app/Info.plist" >/dev/null
plutil -lint "$app/Info.plist"
if [[ "$engine_menu" == 0 ]]; then
    [[ "$(lipo -archs "$app/LECM")" == arm64 ]]
    exe_kind="$(xcrun vtool -show-build "$app/LECM")"
    grep -Eq 'platform[[:space:]]+IOS([[:space:]]|$)' <<<"$exe_kind"
fi
ipa="LECM-preview-unsigned.ipa"
if [[ "$menu_distribution" == 1 ]]; then
    ipa="LECM-0.0.23-menu-unsigned.ipa"
    game_payload="$(find "$work/Payload" "$rebuild" -type f \( -name '*.jar' -o -name 'asset-index.json' \) -print -quit)"
    if [[ -n "$game_payload" ]]; then
        echo 'error: refusing to package game resources.' >&2
        exit 1
    fi
    (cd "$rebuild" && zip -q -y -r "$out/LECM-0.0.23-menu-rebuild.zip" .)
    unzip -tq "$out/LECM-0.0.23-menu-rebuild.zip"
elif [[ "${LECM_DEVICE_DISTRIBUTION:-0}" == 1 ]]; then
    ipa="LECM-0.0.8-device-unsigned.ipa"
    xcrun nm -gU "$app/LECM" | grep ' _lecm_prepare_probe_run$' >/dev/null
    (cd "$work/rebuild" && zip -q -r "$out/LECM-0.0.8-rebuild.zip" .)
    unzip -tq "$out/LECM-0.0.8-rebuild.zip"
fi
(cd "$work" && zip -q -r "$ipa" Payload)
mv "$work/$ipa" "$out/"
unzip -tq "$out/$ipa"
