#!/usr/bin/env bash
set -euo pipefail
umask 077

RUN_ID="${1:?Usage: start-verify-bridge.sh <RUN_ID> [PORT]}"
PORT="${2:-18765}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
SCRATCH_DIR="$ROOT/build/verify-scratch/$RUN_ID"
PID_FILE="$SCRATCH_DIR/bridge.pid"
LOG_FILE="$SCRATCH_DIR/bridge.log"

mkdir -p "$SCRATCH_DIR"

if [[ ! -x "$ROOT/bridge/.venv/bin/uvicorn" ]]; then
  echo "ERROR: bridge/.venv/bin/uvicorn not found. Run: cd bridge && python3 -m venv .venv && .venv/bin/pip install -r requirements.txt pytest" >&2
  exit 1
fi

if curl -sf "http://127.0.0.1:$PORT/health" >/dev/null 2>&1; then
  echo "ERROR: Port $PORT already responds to /health. Choose an unused MAI_VERIFY_PORT to preserve isolation." >&2
  exit 1
fi

(
  cd "$ROOT/bridge"
  unset MAI_BRIDGE_TOKEN
  # Never inherit a listener's auth file or fall back to bridge/browser.json.
  export YTM_AUTH_FILE="$SCRATCH_DIR/no-auth.json"
  export XDG_CACHE_HOME="$SCRATCH_DIR/cache"
  [[ ! -e "$YTM_AUTH_FILE" ]] || { echo "Unexpected verification credentials" >&2; exit 1; }
  nohup "$ROOT/bridge/.venv/bin/uvicorn" server:app --host 127.0.0.1 --port "$PORT" > "$LOG_FILE" 2>&1 < /dev/null &
  echo $! > "$PID_FILE"
)

PID="$(cat "$PID_FILE")"
READY=0
for _ in $(seq 1 30); do
  if ! kill -0 "$PID" 2>/dev/null; then
    echo "ERROR: Verification bridge exited early. Log:" >&2
    cat "$LOG_FILE" >&2 || true
    exit 1
  fi
  if curl -sf "http://127.0.0.1:$PORT/health" >/dev/null 2>&1; then
    READY=1
    break
  fi
  sleep 0.3
done

if [[ "$READY" -ne 1 ]]; then
  echo "ERROR: Verification bridge on port $PORT did not become ready in time." >&2
  exit 1
fi

# Give startup lifespan warm-up a moment to cache /explore/new
sleep 2
echo "VERIFY_BRIDGE_READY pid=$PID port=$PORT url=http://127.0.0.1:$PORT log=$LOG_FILE"
