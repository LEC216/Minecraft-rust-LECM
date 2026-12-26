#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
mkdir "$temp/app"
"${CC:-cc}" -std=c17 -Wall -Wextra -Wpedantic -Werror \
    "$root/engine-probe/LECMColdLaunch.c" "$root/engine-probe/LECMColdLaunchTest.c" -o "$temp/test"
"$temp/test" "$temp/app"
printf '%s\n' 'One-shot engine request: launcher, engine, fallback and invalid marker cases passed.'

"${CC:-cc}" -std=c17 -Wall -Wextra -Wpedantic -Werror \
    "$root/iOS/LECMBootstrap.c" "$root/engine-probe/LECMColdLaunch.c" \
    "$root/engine-probe/LECMBootstrapTest.c" -o "$temp/bootstrap"
mkdir "$temp/bootstrap-app"
export LECM_TEST_LAUNCH_DIR="$temp/bootstrap-app"
unset LECM_TEST_ENGINE_READY
[[ "$("$temp/bootstrap")" == launcher ]]
(umask 077; touch "$LECM_TEST_LAUNCH_DIR/.engine-start-once.v1")
[[ "$("$temp/bootstrap")" == launcher ]]
[[ ! -e "$LECM_TEST_LAUNCH_DIR/.engine-start-once.v1" ]]
(umask 077; touch "$LECM_TEST_LAUNCH_DIR/.engine-start-once.v1")
status=0
output="$(LECM_TEST_ENGINE_READY=1 "$temp/bootstrap")" || status=$?
[[ "$output" == engine && "$status" == 42 ]]
[[ "$(LECM_TEST_ENGINE_READY=1 "$temp/bootstrap")" == launcher ]]
printf '%s\n' 'Launcher bootstrap with stubbed Swift/Horizon callbacks: no request, fallback, one-shot engine and engine status passed.'

# Direct mode does not depend on the cold marker or SwiftUI App.main.
# Deliberately provide no cold-start or launcher callback symbols here.
cat > "$temp/direct-host.c" <<'C'
#include "LECMHorizonEntry.h"
#include <stdio.h>

int lecm_swift_activate_audio_session(void) {
    return 0;
}

int32_t lecm_horizon_enter_host_ios(void) {
    puts("direct-host");
    return 37;
}
C
"${CC:-cc}" -std=c17 -Wall -Wextra -Wpedantic -Werror -DLECM_ENGINE_DIRECT_START=1 \
    -I "$root/engine-probe" "$root/iOS/LECMBootstrap.c" "$temp/direct-host.c" -o "$temp/direct"
(umask 077; touch "$LECM_TEST_LAUNCH_DIR/.engine-start-once.v1")
status=0
output="$("$temp/direct")" || status=$?
[[ "$output" == direct-host && "$status" == 37 ]]
[[ -f "$LECM_TEST_LAUNCH_DIR/.engine-start-once.v1" ]]
printf '%s\n' 'Direct bootstrap uses only the native host and leaves any legacy marker untouched.'
