#!/usr/bin/env bash
# Builds a community iOS reference as an isolated baseline. This is not the LECM engine.
set -euo pipefail
[[ "$(uname -s)" == Darwin ]] || { echo 'Requires macOS and Xcode with the iOS SDK.' >&2; exit 2; }
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
commit='41bdb7d7c8aa518970ffbe54736bea37b8337c68'
git init -q "$work"
git -C "$work" fetch --depth 1 --no-tags https://github.com/Jotspot/horizon-ios.git "$commit"
git -C "$work" checkout -q --detach FETCH_HEAD
[[ "$(git -C "$work" rev-parse HEAD)" == "$commit" ]]
cd "$work"
rustup target add aarch64-apple-ios
SDKROOT="$sdk" IPHONEOS_DEPLOYMENT_TARGET=16.0 cargo build --locked --release \
    --target aarch64-apple-ios -p horizon-client --bin horizon-client \
    --no-default-features --features audio
client=target/aarch64-apple-ios/release/horizon-client
[[ "$(lipo -archs "$client")" == arm64 ]]
build_info="$(xcrun vtool -show-build "$client")"
grep -Eq 'platform[[:space:]]+IOS([[:space:]]|$)' <<<"$build_info"
printf 'Reference built for iPhoneOS: %s\n' "$commit"
