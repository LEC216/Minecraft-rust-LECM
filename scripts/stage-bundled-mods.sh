#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
[[ $# == 1 && -d "$1" ]]
app="$(cd "$1" && pwd)"
src="$root/iOS/BundledMods"
target="$app/BundledMods"
names=(AppleSkin-LECM-0.2.1.hmod lecteleport.hmod lecteleport_server.hmod lecadmin.hmod lecadmin_server.hmod galaxy_physics.hmod galaxy_physics_server.hmod)
shopt -s nullglob
actual=("$src"/*.hmod)
[[ "${#actual[@]}" == "${#names[@]}" ]]
(cd "$src" && shasum -a 256 -c SHA256SUMS)
# Manifest must contain exactly the expected packages, not extra content.
[[ "$(wc -l < "$src/SHA256SUMS" | tr -d ' ')" == "${#names[@]}" ]]
mkdir "$target"
for name in "${names[@]}"; do
    [[ -f "$src/$name" && ! -L "$src/$name" ]]
    grep -Eq "^[0-9a-f]{64}  ${name//./\\.}$" "$src/SHA256SUMS"
    unzip -tq "$src/$name"
    cp "$src/$name" "$target/$name"
done
cp "$src/SHA256SUMS" "$src/README.md" "$src/LICENSE-Galaxy-Physics.txt" "$target/"
(cd "$target" && shasum -a 256 -c SHA256SUMS)
