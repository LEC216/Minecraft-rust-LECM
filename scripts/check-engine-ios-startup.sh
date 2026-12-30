#!/usr/bin/env bash
# Verify an isolated iOS executable or C-callable archive, never an IPA.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
case "${1:-}" in
    --prepare-only|--prepare-ffi|--prepare-combined|--prepare-combined-rebuild|--check-ios|--check-ios-ffi|--build-ios-ffi|--build-ios-combined) ;;
    *) echo 'Usage: scripts/check-engine-ios-startup.sh --prepare-only|--prepare-ffi|--prepare-combined|--prepare-combined-rebuild OUTPUT_DIR|--check-ios|--check-ios-ffi|--build-ios-ffi OUTPUT_DIR|--build-ios-combined OUTPUT_DIR' >&2; exit 2 ;;
esac
if [[ "$1" == --build-ios-* || "$1" == --prepare-combined-rebuild ]]; then
    [[ $# == 2 && -d "$2" ]]
    destination="$(cd "$2" && pwd)"
else
    [[ $# == 1 ]]
fi
if [[ ( "$1" == --check-ios* || "$1" == --build-ios-* ) && "$(uname -s)" != Darwin ]]; then
    echo 'iPhoneOS link requires macOS and Xcode.' >&2
    exit 2
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
ref=41bdb7d7c8aa518970ffbe54736bea37b8337c68
source="$work/horizon"
git init -q "$source"
git -C "$source" fetch -q --depth 1 --no-tags https://github.com/Jotspot/horizon-ios.git "$ref"
git -C "$source" checkout -q --detach FETCH_HEAD
[[ "$(git -C "$source" rev-parse HEAD)" == "$ref" ]]
python3 "$root/scripts/apply-engine-ios-startup.py" "$root" "$source"
if [[ "$1" == --prepare-ffi || "$1" == --prepare-combined || "$1" == --prepare-combined-rebuild || "$1" == --check-ios-ffi || "$1" == --build-ios-* ]]; then
    python3 "$root/scripts/apply-engine-static-entry.py" "$source"
fi
if [[ "$1" == --prepare-combined || "$1" == --prepare-combined-rebuild || "$1" == --build-ios-combined ]]; then
    nclr="$work/nclr"
    nclr_ref=45d94ce96040196702624229170080c51f632e64
    git init -q "$nclr"
    git -C "$nclr" fetch -q --depth 1 --no-tags https://github.com/NativeCraftLauncherRust/NCLR.git "$nclr_ref"
    [[ "$(git -C "$nclr" rev-parse FETCH_HEAD)" == "$nclr_ref" ]]
    git -C "$nclr" checkout -q FETCH_HEAD -- LICENSE port/hzr-device port/hzr-fetch port/hzr-pack port/hzr-bytecode \
        port/hzr-export ':(glob)port/hzr-export-*/**'
    git -C "$nclr" apply --unidiff-zero --check "$root/engine-probe/NclrSounds.patch"
    git -C "$nclr" apply --unidiff-zero "$root/engine-probe/NclrSounds.patch"
    python3 "$root/scripts/apply-engine-combined-archive.py" "$root" "$source" "$nclr"
    python3 "$root/scripts/apply-engine-pulley.py" "$source"
    git -C "$source" apply --unidiff-zero --check "$root/engine-probe/HorizonCombinedCargoLock.patch"
    git -C "$source" apply --unidiff-zero "$root/engine-probe/HorizonCombinedCargoLock.patch"
fi
if [[ "$1" == --prepare-combined || "$1" == --prepare-combined-rebuild || "$1" == --build-ios-combined ]]; then
    git -C "$source" apply --unidiff-zero --check "$root/engine-probe/LECMAuthClient.patch"
    git -C "$source" apply --unidiff-zero "$root/engine-probe/LECMAuthClient.patch"
fi
if [[ "${LECM_ENGINE_DIRECT_START:-0}" == 1 ]]; then
    [[ "$1" == --prepare-combined || "$1" == --prepare-combined-rebuild || "$1" == --build-ios-combined ]] ||
        { echo 'Direct launcher requires the combined archive.' >&2; exit 2; }
    git -C "$source" apply --unidiff-zero --check "$root/engine-probe/LECMTouchEditorToolbar.patch"
    git -C "$source" apply --unidiff-zero "$root/engine-probe/LECMTouchEditorToolbar.patch"
    git -C "$source" apply --unidiff-zero --check "$root/engine-probe/LECMTouchEditorExit.patch"
    git -C "$source" apply --unidiff-zero "$root/engine-probe/LECMTouchEditorExit.patch"
    git -C "$source" apply --unidiff-zero --check "$root/engine-probe/LECMTouchKeyboardPicker.patch"
    git -C "$source" apply --unidiff-zero "$root/engine-probe/LECMTouchKeyboardPicker.patch"
    git -C "$source" apply --unidiff-zero --check "$root/engine-probe/LECMCustomButtonFrame.patch"
    git -C "$source" apply --unidiff-zero "$root/engine-probe/LECMCustomButtonFrame.patch"
    git -C "$source" apply --unidiff-zero --check "$root/engine-probe/LECMTouchEditorReadability.patch"
    git -C "$source" apply --unidiff-zero "$root/engine-probe/LECMTouchEditorReadability.patch"
    git -C "$source" apply --unidiff-zero --check "$root/engine-probe/LECMTouchEditorContrast.patch"
    git -C "$source" apply --unidiff-zero "$root/engine-probe/LECMTouchEditorContrast.patch"
    git -C "$source" apply --unidiff-zero --check "$root/engine-probe/LECMUnifiedVideo.patch"
    git -C "$source" apply --unidiff-zero "$root/engine-probe/LECMUnifiedVideo.patch"
    python3 "$root/scripts/apply-engine-ios-direct-launch.py" "$root" "$source"
    git -C "$source" apply --unidiff-zero --check "$root/engine-probe/HorizonShaderSky.patch"
    git -C "$source" apply --unidiff-zero "$root/engine-probe/HorizonShaderSky.patch"
    git -C "$source" apply --unidiff-zero --check "$root/engine-probe/HorizonShaderCloudHeight.patch"
    git -C "$source" apply --unidiff-zero "$root/engine-probe/HorizonShaderCloudHeight.patch"
    git -C "$source" apply --unidiff-zero --check "$root/engine-probe/LECMHotbarInset.patch"
    git -C "$source" apply --unidiff-zero "$root/engine-probe/LECMHotbarInset.patch"
fi
git -C "$source" apply --unidiff-zero --check --whitespace=error "$root/engine-probe/LECMFoodOverlay.patch"
git -C "$source" apply --unidiff-zero --whitespace=error "$root/engine-probe/LECMFoodOverlay.patch"
git -C "$source" apply --unidiff-zero --check --whitespace=error "$root/engine-probe/LECTravel-after-AppleSkin.patch"
git -C "$source" apply --unidiff-zero --whitespace=error "$root/engine-probe/LECTravel-after-AppleSkin.patch"
git -C "$source" apply --unidiff-zero --check --whitespace=error "$root/engine-probe/LECAdmin.patch"
git -C "$source" apply --unidiff-zero --whitespace=error "$root/engine-probe/LECAdmin.patch"
git -C "$source" apply --unidiff-zero --check --whitespace=error "$root/engine-probe/GalaxyPhysics.patch"
git -C "$source" apply --unidiff-zero --whitespace=error "$root/engine-probe/GalaxyPhysics.patch"
git -C "$source" apply --unidiff-zero --check --whitespace=error "$root/engine-probe/HorizonStatusDirect.patch"
git -C "$source" apply --unidiff-zero --whitespace=error "$root/engine-probe/HorizonStatusDirect.patch"
git -C "$source" diff --check

if command -v rustc >/dev/null; then
    rustc --edition 2024 --test "$root/engine-probe/LECMEnginePaths.rs" -o "$work/paths"
    "$work/paths"
else
    echo 'Rust path tests skipped: rustc unavailable.' >&2
fi
printf 'Applied iOS startup probe to pinned Horizon %s.\n' "$ref"
stage_combined_rebuild() {
    rebuild="$destination/rebuild"
    mkdir "$rebuild"
    # These are disposable, pinned checkouts, including the applied
    # bridge sources. Keep their sibling layout for the path dependency.
    rm -rf "$source/.git" "$nclr/.git"
    cp -R "$source" "$nclr" "$work/wasm-sandbox" "$rebuild/"
    cp "$source/LICENSE" "$rebuild/LICENSE-Horizon-MIT.txt"
    cp "$nclr/LICENSE" "$rebuild/LICENSE-NCLR-LGPL-3.0.txt"
    cp "$root/licenses/GPL-3.0.txt" "$rebuild/LICENSE-GPL-3.0.txt"
    [[ -s "$rebuild/horizon/Cargo.lock" ]]
    cargo metadata --locked --format-version 1 --filter-platform aarch64-apple-ios \
        --manifest-path "$source/Cargo.toml" --no-default-features --features horizon-client/audio,horizon-client/mods \
        > "$work/combined-metadata.json"
    python3 "$root/scripts/device-dependency-notices.py" "$work/combined-metadata.json" \
        "$rebuild/dependencies"
    printf 'Horizon iOS: %s\nNCLR: %s\n' "$ref" "$nclr_ref" > "$rebuild/build-inputs.txt"
    rustc --version >> "$rebuild/build-inputs.txt"
    if [[ "$1" == --build-ios-combined ]]; then
        xcodebuild -version >> "$rebuild/build-inputs.txt"
    fi
}
if [[ "$1" == --prepare-combined-rebuild ]]; then
    stage_combined_rebuild "$1"
    echo 'Prepared pinned combined sources and notices; not linked or packaged.'
    exit 0
fi
if [[ "$1" == --prepare-combined ]]; then
    cargo metadata --locked --format-version 1 --filter-platform aarch64-apple-ios \
        --manifest-path "$source/Cargo.toml" --no-default-features --features horizon-client/audio,horizon-client/mods > "$work/combined-metadata.json"
    printf '%s\n' 'Resolved one locked Horizon, NCLR and Wasm dependency graph for iPhoneOS; not linked.'
    exit 0
fi
[[ "$1" == --check-ios* || "$1" == --build-ios-* ]] || exit 0
export SDKROOT IPHONEOS_DEPLOYMENT_TARGET=16.0
SDKROOT="$(xcrun --sdk iphoneos --show-sdk-path)"
cd "$source"
if [[ "$1" == --check-ios-ffi || "$1" == --build-ios-* ]]; then
    # Xcode's LLVM may be older than rustc's and cannot enumerate every
    # prebuilt compiler_builtins member. Use llvm-nm from this exact toolchain.
    host="$(rustc -vV | sed -n 's/^host: //p')"
    llvm_nm="$(rustc --print sysroot)/lib/rustlib/$host/bin/llvm-nm"
    if [[ ! -x "$llvm_nm" ]]; then
        echo 'Missing llvm-nm for the active Rust toolchain (rustup component add llvm-tools).' >&2
        exit 2
    fi
    # Emit a native archive for the external Apple linker, not cross-crate LTO.
    # Keep the upstream release profile unchanged for the independent executable.
    archive_features=audio
    if [[ "$1" == --build-ios-combined ]]; then
        archive_features=audio,mods
    fi
    log="$(CARGO_PROFILE_RELEASE_LTO=off cargo rustc --locked --release --target-dir "$work/target" \
        --target aarch64-apple-ios -p horizon-client --example lecm_horizon_startup_entry \
        --no-default-features --features "$archive_features" -- --print native-static-libs 2>&1)" ||
        { printf '%s\n' "$log" >&2; exit 1; }
    libs="$(sed -n 's/^note: native-static-libs: //p' <<<"$log" | tail -n1)"
    [[ -n "$libs" ]] || { printf '%s\n' "$log" >&2; exit 1; }
    archive="$work/target/aarch64-apple-ios/release/examples/liblecm_horizon_startup_entry.a"
    [[ "$(xcrun lipo -archs "$archive")" == arm64 ]]
    "$llvm_nm" --extern-only --defined-only --format=posix "$archive" > "$work/symbols"
    grep -Eq '^_lecm_horizon_enter_ios[[:space:]]+[Tt][[:space:]]' "$work/symbols"
    if grep -Eq '^_main[[:space:]]' "$work/symbols"; then
        echo 'Archive unexpectedly owns the executable entry point.' >&2
        exit 1
    fi
    if [[ "$1" == --build-ios-combined ]]; then
        for name in lecm_prepare_probe_run lecm_runtime_abi_version lecm_runtime_accepts_abi lecm_wasm_run_i32 lecm_hmod_check lecm_hmod_directory lecm_hmod_discoverable; do
            [[ "$(grep -Ec "^_${name}[[:space:]]+[Tt][[:space:]]" "$work/symbols")" == 1 ]]
        done
        [[ "$(grep -Ec '^_lecm_horizon_enter_ios[[:space:]]+[Tt][[:space:]]' "$work/symbols")" == 1 ]]
    fi
    if [[ "${LECM_ENGINE_DIRECT_START:-0}" == 1 ]]; then
        for sym in lecm_horizon_enter_host_ios lecm_horizon_request_start lecm_horizon_request_join lecm_horizon_server_status; do
            [[ "$(grep -Ec "^_${sym}[[:space:]]+[Tt][[:space:]]" "$work/symbols")" == 1 ]]
        done
    fi
    if [[ "$1" == --build-ios-* ]]; then
        cp "$archive" "$destination/liblecm_horizon_startup_entry.a"
        printf '%s\n' "$libs" > "$destination/horizon-native-static-libs"
        if [[ "${LECM_ENGINE_MENU_DISTRIBUTION:-0}" == 1 ]]; then
            [[ "$1" == --build-ios-combined ]]
            stage_combined_rebuild "$1"
        fi
    fi
    printf '%s\n' 'Built the C-callable iPhoneOS engine archive; not linked into the launcher yet.'
    exit 0
fi
cargo build --manifest-path "$source/Cargo.toml" --locked --release --target-dir "$work/target" \
    --target aarch64-apple-ios -p horizon-client --bin horizon-client \
    --no-default-features --features audio
client="$work/target/aarch64-apple-ios/release/horizon-client"
[[ "$(xcrun lipo -archs "$client")" == arm64 ]]
grep -Eq 'platform[[:space:]]+IOS([[:space:]]|$)' <<<"$(xcrun vtool -show-build "$client")"
printf '%s\n' 'Linked native startup for arm64 iPhoneOS. No IPA created; not run on a device.'
