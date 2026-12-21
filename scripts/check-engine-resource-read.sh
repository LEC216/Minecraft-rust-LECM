#!/usr/bin/env bash
# Linux/macOS: the pinned Horizon engine reads the prepared registry and block tags.
# Never writes to resource input, starts a renderer, or fetches game files.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
[[ $# == 1 ]] || {
    echo 'Usage: scripts/check-engine-resource-read.sh --self-test|<prepared 26.3 directory>' >&2
    exit 2
}
if [[ "$1" == '--self-test' ]]; then
    mode=selftest
else
    mode=verify
    resources="$(cd "$1" && pwd -P)"
    for file in horizon-resources.json facts.json block-tags.json; do
        [[ -f "$resources/$file" ]] || { echo "Missing: $file" >&2; exit 2; }
    done
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
source="$work/horizon"
commit='41bdb7d7c8aa518970ffbe54736bea37b8337c68'
git init -q "$source"
git -C "$source" fetch -q --depth 1 --no-tags https://github.com/Jotspot/horizon-ios.git "$commit"
git -C "$source" checkout -q --detach FETCH_HEAD
[[ "$(git -C "$source" rev-parse HEAD)" == "$commit" ]]

package="$source/crates/horizon-client-render"
example=lecm_read_prepared_resources
mkdir -p "$package/examples"
[[ ! -e "$package/examples/$example.rs" ]]
cp "$root/engine-probe/ReadPreparedResources.rs" "$package/examples/$example.rs"
cat >> "$package/Cargo.toml" <<'TOML'

[[example]]
name = "lecm_read_prepared_resources"
path = "examples/lecm_read_prepared_resources.rs"
TOML
git -C "$source" diff --check

cd "$source"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$work/target}"
cargo build --locked -p horizon-client-render --example "$example"
probe="$CARGO_TARGET_DIR/debug/examples/$example"
if [[ "$mode" == verify ]]; then
    "$probe" "$resources"
    exit
fi

fixture="$work/fixture"
mkdir "$fixture"
python3 - "$fixture" <<'PY'
import json
from pathlib import Path
import sys

root = Path(sys.argv[1])
names = ["air", "bedrock", "dirt", "stone", "sand", "oak_planks", "bricks"]
names = [f"minecraft:{name}" for name in names]
(root / "horizon-resources.json").write_text(json.dumps({"data_version": 5023}))
(root / "facts.json").write_text(json.dumps({
    "states": [[name, i == 0, False, "", name] for i, name in enumerate(names)],
    "defaults": {name: i for i, name in enumerate(names)},
}))
(root / "block-tags.json").write_text(json.dumps({
    "minecraft:" + tag: json.dumps({"values": ["minecraft:stone"]})
    for tag in (
        "blocks_motion_in_heightmap", "blocks_motion_in_heightmap_no_leaves",
        "blocks_fluid_flow",
    )
}))
PY
chmod a-w "$fixture" "$fixture"/*.json
"$probe" "$fixture" | grep -Fx 'Horizon loaded 7 block states.'
chmod u+w "$fixture" "$fixture"/*.json

reject() {
    local expected="$1"
    if "$probe" "$fixture" > "$work/stdout" 2> "$work/stderr"; then
        echo "Unexpectedly accepted: $expected" >&2
        exit 1
    fi
    grep -F "$expected" "$work/stderr"
}
cp "$fixture/block-tags.json" "$work/block-tags.json"
printf '{}\n' > "$fixture/block-tags.json"
reject 'missing motion tag'
cp "$work/block-tags.json" "$fixture/block-tags.json"

cp "$fixture/facts.json" "$work/facts.json"
printf '{"states": [], "defaults": {}}\n' > "$fixture/facts.json"
reject 'invalid registry size'
cp "$work/facts.json" "$fixture/facts.json"

printf '{"data_version": 0}\n' > "$fixture/horizon-resources.json"
reject "resources do not match Horizon's pinned data version"
printf 'Verified acceptance and rejection using Horizon %s.\n' "$commit"
