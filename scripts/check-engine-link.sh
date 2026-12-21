#!/usr/bin/env bash
# Builds and links a throwaway iPhoneOS probe, not an app or an IPA.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
mode="${1:-}"
case "$mode" in
    --prepare-only|"") ;;
    *) echo 'Usage: scripts/check-engine-link.sh [--prepare-only]' >&2; exit 2 ;;
esac
if [[ "$mode" != --prepare-only && "$(uname -s)" != Darwin ]]; then
    echo 'Link verification requires macOS and Xcode with the iPhoneOS SDK.' >&2
    exit 2
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
source="$work/horizon"
commit='41bdb7d7c8aa518970ffbe54736bea37b8337c68'
git init -q "$source"
git -C "$source" fetch -q --depth 1 --no-tags https://github.com/Jotspot/horizon-ios.git "$commit"
git -C "$source" checkout -q --detach FETCH_HEAD
[[ "$(git -C "$source" rev-parse HEAD)" == "$commit" ]]

client="$source/crates/horizon-client"
example=lecm_horizon_link_probe
example_path="$client/examples/$example.rs"
[[ -f "$source/Cargo.lock" && -f "$client/Cargo.toml" && ! -e "$example_path" ]]
grep -Fq 'pub mod clock;' "$client/src/lib.rs"
grep -Fq 'pub fn advance_real_time(' "$client/src/clock.rs"
cp "$root/engine-probe/lib.rs" "$example_path"
cat >> "$client/Cargo.toml" <<'TOML'

[[example]]
name = "lecm_horizon_link_probe"
path = "examples/lecm_horizon_link_probe.rs"
crate-type = ["staticlib"]
TOML
git -C "$source" diff --check
printf 'Applied standalone link-probe overlay to Horizon iOS reference %s\n' "$commit"
[[ "$mode" != --prepare-only ]] || exit 0

cd "$source"
export HORIZON_TELEMETRY_URL=off IPHONEOS_DEPLOYMENT_TARGET=16.0
export SDKROOT
SDKROOT="$(xcrun --sdk iphoneos --show-sdk-path)"
rustup target add aarch64-apple-ios
log="$work/cargo.log"
if ! CARGO_TERM_COLOR=never cargo rustc --locked --release --target-dir "$work/target" \
    --target aarch64-apple-ios -p horizon-client --example "$example" \
    --no-default-features --features audio -- --print native-static-libs 2>&1 | tee "$log"; then
    exit 1
fi
libs="$(sed -n 's/^note: native-static-libs: //p' "$log" | tail -n 1)"
[[ -n "$libs" ]]
read -r -a flags <<<"$libs"
archive="$work/target/aarch64-apple-ios/release/examples/lib${example}.a"
[[ -f "$archive" ]]
xcrun --sdk iphoneos swiftc -parse-as-library -target arm64-apple-ios16.0 \
    -sdk "$SDKROOT" -import-objc-header "$root/engine-probe/LinkProbe.h" \
    "$root/engine-probe/LinkProbe.swift" "$archive" "${flags[@]}" -o "$work/LECMLinkProbe"
[[ "$(xcrun lipo -archs "$work/LECMLinkProbe")" == arm64 ]]
build_info="$(xcrun vtool -show-build "$work/LECMLinkProbe")"
grep -Eq 'platform[[:space:]]+IOS([[:space:]]|$)' <<<"$build_info"
xcrun nm -gU "$work/LECMLinkProbe" > "$work/symbols"
grep -q ' _lecm_horizon_reference_is_26_3$' "$work/symbols"
grep -q ' _lecm_horizon_reference_elapsed_ticks$' "$work/symbols"
printf 'Swift host linked two Horizon reference symbols for iPhoneOS arm64. Not run on device.\n'
