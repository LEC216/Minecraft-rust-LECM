#!/usr/bin/env bash
# Relink the distributed app with a locally rebuilt compatible combined archive.
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
[[ "$#" == 3 && "$3" == *.ipa && ! -e "$3" ]] || {
    echo 'Usage: bash relink-engine-preview.sh ORIGINAL_IPA REPLACEMENT_ARCHIVE NEW_IPA' >&2
    exit 2
}
ipa="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
archive="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
out="$(cd "$(dirname "$3")" && pwd)/$(basename "$3")"
[[ -s "$ipa" && -s "$archive" ]]
for file in LECM.o LECMBootstrap.o LECMColdLaunch.o horizon-native-static-libs main-stack-bytes check-ios-main-stack.py; do
    [[ -s "$root/$file" ]] || { printf 'Missing rebuild input: %s\n' "$file" >&2; exit 2; }
done
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
unzip -q "$ipa" -d "$work"
app="$work/Payload/LECM.app"
[[ -f "$app/LECM" && ! -e "$app/_CodeSignature" && ! -e "$app/embedded.mobileprovision" ]] ||
    { echo 'Use the original unsigned LECM menu IPA.' >&2; exit 2; }
read -r -a flags < "$root/horizon-native-static-libs"
read -r menu_stack_bytes < "$root/main-stack-bytes"
xcrun --sdk iphoneos swiftc -sdk "$sdk" -target arm64-apple-ios16.0 -framework Metal \
    -Xlinker -stack_size -Xlinker "$menu_stack_bytes" \
    "$root/LECM.o" "$root/LECMBootstrap.o" "$root/LECMColdLaunch.o" \
    "$archive" "${flags[@]}" -o "$app/LECM"
python3 "$root/check-ios-main-stack.py" "$app/LECM" "$menu_stack_bytes"
(cd "$work" && zip -q -r new.ipa Payload)
unzip -tq "$work/new.ipa"
# Do not overwrite another result if the destination appeared during relinking.
( set -o noclobber; cat "$work/new.ipa" > "$out" )
