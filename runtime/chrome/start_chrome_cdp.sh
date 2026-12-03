#!/usr/bin/env bash
set -euo pipefail

PORT="${1:-9222}"
PROFILE_DIR="${2:-/tmp/chrome-cdp}"

CHROME_BIN=""
for candidate in google-chrome google-chrome-stable chromium chromium-browser; do
    if command -v "$candidate" >/dev/null 2>&1; then
        CHROME_BIN="$(command -v "$candidate")"
        break
    fi
done

if [ -z "$CHROME_BIN" ]; then
    echo "[ERRO] Google Chrome ou Chromium nao encontrado no PATH." >&2
    exit 1
fi

mkdir -p "$PROFILE_DIR"

echo "Iniciando $CHROME_BIN com CDP na porta $PORT..."
echo "Perfil: $PROFILE_DIR"
echo "Endpoint JSON: http://127.0.0.1:${PORT}/json"

"$CHROME_BIN" --remote-debugging-port="$PORT" --user-data-dir="$PROFILE_DIR" >/dev/null 2>&1 &
echo "PID: $!"
