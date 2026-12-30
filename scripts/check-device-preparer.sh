#!/usr/bin/env bash
# Isolated developer probes. Does not build or package the launcher.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
pin=45d94ce96040196702624229170080c51f632e64
if [[ "${1:-}" == --self-test && "$#" == 1 ]]; then
    command=(test)
elif [[ "${1:-}" == --check-ios && "$#" == 1 ]]; then
    command=(check --target aarch64-apple-ios)
elif [[ "$#" == 1 && ( "$1" == --check-abi || "$1" == --check-ios-abi ) ]]; then
    command=(abi "$1")
elif [[ "$#" == 2 && "$1" == --build-ios-library ]]; then
    command=(abi "$1" "$2")
elif [[ "$#" == 2 ]]; then
    command=(run)
else
    echo "Usage: bash scripts/check-device-preparer.sh --self-test | --check-ios | --check-abi | --check-ios-abi | --build-ios-library OUTPUT_DIR | CACHE_DIR NEW_OUTPUT_DIR" >&2
    exit 2
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
git -C "$work" init -q
git -C "$work" fetch -q --depth=1 --no-tags https://github.com/NativeCraftLauncherRust/NCLR.git "$pin"
[[ "$(git -C "$work" rev-parse FETCH_HEAD)" == "$pin" ]]
git -C "$work" checkout -q FETCH_HEAD -- LICENSE port/hzr-device port/hzr-fetch port/hzr-pack port/hzr-bytecode \
    port/hzr-export ':(glob)port/hzr-export-*/**'
git -C "$work" apply --unidiff-zero --check "$root/engine-probe/NclrSounds.patch"
git -C "$work" apply --unidiff-zero "$root/engine-probe/NclrSounds.patch"
device="$work/port/hzr-device"
mkdir -p "$device/src/bin"
cp "$root/engine-probe/device_prepare.rs" "$device/src/bin/lecm-device-prepare.rs"
flags=(--locked --manifest-path "$device/Cargo.toml" --bin lecm-device-prepare)
if [[ "${command[0]}" == abi ]]; then
    bash "$root/scripts/check-device-preparer-abi.sh" "${command[1]}" "$root" "$device" "$work" "${command[2]:-}"
elif [[ "${command[0]}" == run ]]; then
    cargo "${command[@]}" "${flags[@]}" -- "$@"
else
    cargo "${command[@]}" "${flags[@]}"
fi
