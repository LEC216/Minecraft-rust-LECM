#!/usr/bin/env bash
# Invoked by check-device-preparer.sh with its verified, disposable checkout.
set -euo pipefail
mode="$1"
root="$2"
device="$3"
work="$4"
output="${5:-}"
probe="$root/engine-probe"
target_dir="${CARGO_TARGET_DIR:-$work/target}"
mkdir -p "$device/examples"
cp "$probe/device_prepare.rs" "$probe/device_prepare_abi.rs" "$device/examples/"
if [[ "$mode" == --build-ios-library ]]; then
    [[ "$(uname -s)" == Darwin && -d "$output" ]] || {
        echo "Requires macOS/Xcode and an existing output directory." >&2
        exit 2
    }
    # Export the runtime handshake and assembler from one Rust archive, so
    # Swift never links two copies of the Rust runtime into the same app.
    cp "$root/runtime/src/lib.rs" "$device/examples/launcher_runtime.rs"
    printf '\nmod launcher_runtime;\n' >> "$device/examples/device_prepare_abi.rs"
    export CARGO_PROFILE_DEV_OPT_LEVEL=1
fi
cat >> "$device/Cargo.toml" <<'TOML'

[[example]]
name = "lecm_device_abi"
path = "examples/device_prepare_abi.rs"
crate-type = ["staticlib"]
TOML
flags=(--locked --manifest-path "$device/Cargo.toml" --example lecm_device_abi --target-dir "$target_dir")
export CARGO_PROFILE_DEV_DEBUG=0
if [[ "$mode" == --check-ios-abi || "$mode" == --build-ios-library ]]; then
    flags+=(--target aarch64-apple-ios)
    if [[ "$(uname -s)" == Darwin ]]; then
        export SDKROOT="$(xcrun --sdk iphoneos --show-sdk-path)"
    fi
    export IPHONEOS_DEPLOYMENT_TARGET=16.0
    profile="$target_dir/aarch64-apple-ios/debug"
else
    profile="$target_dir/debug"
fi
log="$work/rustc.log"
if ! cargo rustc "${flags[@]}" -- --print native-static-libs >"$log" 2>&1; then
    cat "$log" >&2
    exit 1
fi
libs="$(sed -n 's/^note: native-static-libs: //p' "$log" | tail -1)"
[[ -n "$libs" ]] || { cat "$log" >&2; exit 1; }
read -r -a native <<<"$libs"
archive="$profile/examples/liblecm_device_abi.a"
[[ -s "$archive" ]] || { echo "Rust archive missing: $archive" >&2; exit 1; }
if [[ "$mode" == --build-ios-library ]]; then
    cp "$archive" "$output/liblecm_launcher_prepare.a"
    printf '%s\n' "$libs" > "$output/native-static-libs"
    if [[ "${LECM_DEVICE_DISTRIBUTION:-0}" == 1 ]]; then
        source_dir="$output/rebuild"
        mkdir -p "$source_dir/nclr"
        cp -R "$device/.." "$source_dir/nclr/port"
        cp "$work/LICENSE" "$source_dir/nclr/LICENSE-LGPL-3.0.txt"
        cp "$root/licenses/GPL-3.0.txt" "$source_dir/nclr/LICENSE-GPL-3.0.txt"
        grep -q 'GNU GENERAL PUBLIC LICENSE' "$source_dir/nclr/LICENSE-GPL-3.0.txt"
        cargo metadata --locked --format-version 1 --filter-platform aarch64-apple-ios \
            --manifest-path "$device/Cargo.toml" > "$work/metadata.json"
        python3 "$root/scripts/device-dependency-notices.py" "$work/metadata.json" \
            "$source_dir/dependencies"
    fi
elif [[ "$mode" == --check-ios-abi ]]; then
    if [[ "$(uname -s)" == Darwin ]]; then
        xcrun --sdk iphoneos swiftc -parse-as-library -sdk "$SDKROOT" \
            -target arm64-apple-ios16.0 -import-objc-header "$probe/DevicePrepareProbe.h" \
            "$probe/DevicePrepareProbe.swift" "$archive" "${native[@]}" \
            -o "$work/device-prepare-link-probe"
        [[ "$(xcrun lipo -archs "$work/device-prepare-link-probe")" == arm64 ]]
        echo "ARM64 iPhoneOS Swift link probe passed (not run on device)."
    else
        # GNU ar can read the BSD archive. Check the first object emitted for
        # our crate, rather than merely trusting the directory name.
        member="$(ar t "$archive" | grep -m 1 '^lecm_device_abi.*\.o$')"
        ar p "$archive" "$member" > "$work/bridge.o"
        file "$work/bridge.o" | grep -Eq 'Mach-O 64-bit arm64 object'
        echo "ARM64 iPhoneOS Rust archive verified. Swift linking needs macOS/Xcode."
    fi
else
    "${CC:-cc}" -std=c11 -Wall -Wextra -Werror "$probe/DevicePrepareProbe.c" \
        "$archive" "${native[@]}" -o "$work/device-prepare-link-probe"
    cache="$work/cache"
    destination="$work/new-output"
    mkdir -p "$cache/assets/objects"
    printf 'synthetic invalid jar' > "$cache/client.jar"
    printf '{"objects":{}}' > "$cache/asset-index.json"
    "$work/device-prepare-link-probe" "$cache" "$destination"
    [[ ! -e "$destination" && "$(cat "$cache/client.jar")" == 'synthetic invalid jar' ]]
    echo "Host C link, error buffers and invalid JAR progress passed."
fi
