#!/bin/sh
set -eu
cd "$(dirname "$0")"
port=${SERVER_PORT:-${PORT:-25565}}
case "$port" in ''|*[!0-9]*) echo '无效的服务器端口' >&2; exit 1;; esac
test "$port" -ge 1 && test "$port" -le 65535 || exit 1
resources=${HORIZON_RESOURCES:-"$PWD/resources"}
chmod u+x bin/horizon-client bin/horizon-prepare
if [ ! -s "$resources/horizon-resources.json" ]; then
    python3 prepare.py "$resources"
fi
if [ "${1:-}" = --prepare-only ]; then
    exit 0
fi
export HORIZON_NO_AUDIO=1
exec ./bin/horizon-client --resources "$resources" --dedicated --nogui --port "$port"
