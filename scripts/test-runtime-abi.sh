#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
log="$(cargo rustc --manifest-path "$root/runtime/Cargo.toml" --locked --release \
    --target-dir "$work" --lib -- --print native-static-libs 2>&1)" || { printf '%s\n' "$log" >&2; exit 1; }
libs="$(sed -n 's/^note: native-static-libs: //p' <<<"$log" | tail -n1)"
[[ -n "$libs" ]] || { printf '%s\n' "$log" >&2; exit 1; }
read -r -a flags <<<"$libs"
"${CC:-cc}" -std=c11 -Wall -Wextra -Werror -I "$root/runtime/include" \
    "$root/runtime/tests/smoke.c" "$work/release/liblecm_runtime.a" "${flags[@]}" -o "$work/abi"
"$work/abi"
echo 'C/Rust ABI smoke test passed'
