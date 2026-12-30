#!/bin/sh
set -eu
cd "$(dirname "$0")"
port=${SERVER_PORT:-${PORT:-25565}}
case "$port" in ''|*[!0-9]*) echo '无效的服务器端口' >&2; exit 1;; esac
test "$port" -ge 1 && test "$port" -le 65535 || exit 1
resources=${HORIZON_RESOURCES:-"$PWD/resources"}
exec python3 run-server.py "$resources" "$port" "${1:-}"
