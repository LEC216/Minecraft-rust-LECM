#!/usr/bin/env bash
# Run from the extracted rebuild folder with a compatible iPhoneOS static archive.
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
[[ "$#" == 3 && "$3" == *.ipa && ! -e "$3" ]] || {
    echo 'Usage: bash relink-device-preview.sh ORIGINAL_IPA REPLACEMENT_ARCHIVE NEW_IPA' >&2
    exit 2
}
ipa="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
archive="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
out="$(cd "$(dirname "$3")" && pwd)/$(basename "$3")"
[[ -f "$ipa" && -f "$archive" ]]
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
unzip -q "$ipa" -d "$work"
read -r -a flags < "$root/native-static-libs"
xcrun --sdk iphoneos swiftc -sdk "$sdk" -target arm64-apple-ios16.0 -framework Metal \
    "$root/LECM.o" "$archive" "${flags[@]}" -o "$work/Payload/LECM.app/LECM"
(cd "$work" && zip -q -r "$out" Payload)
unzip -tq "$out"
