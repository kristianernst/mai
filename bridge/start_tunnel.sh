#!/usr/bin/env bash
set -euo pipefail
umask 077

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$DIR/.env"
BRIDGE_LOG="$DIR/.bridge.log"
TUNNEL_LOG="$DIR/.tunnel.log"
PID_FILE="$DIR/.tunnel.pids"

# Reuse existing token or generate a strong random token
if [[ -f "$ENV_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$ENV_FILE"
fi
if [[ -z "${MAI_BRIDGE_TOKEN:-}" ]]; then
  MAI_BRIDGE_TOKEN="$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')"
  printf 'MAI_BRIDGE_TOKEN=%q\n' "$MAI_BRIDGE_TOKEN" > "$ENV_FILE"
  chmod 600 "$ENV_FILE"
fi

# Stop any prior bridge/tunnel started by this script
if [[ -f "$PID_FILE" ]]; then
  while read -r pid; do
    [[ -n "$pid" ]] && kill "$pid" 2>/dev/null || true
  done < "$PID_FILE"
  rm -f "$PID_FILE"
fi
pkill -f "uvicorn server:app.*8765" 2>/dev/null || true
pkill -f "cloudflared tunnel --url http://127.0.0.1:8765" 2>/dev/null || true
sleep 0.5

# Start persistent uvicorn bridge (survives shell/session exit)
(
  cd "$DIR"
  export MAI_BRIDGE_TOKEN
  nohup "$DIR/.venv/bin/uvicorn" server:app --host 127.0.0.1 --port 8765 > "$BRIDGE_LOG" 2>&1 < /dev/null &
  echo $! >> "$PID_FILE"
)

# Wait for local health
for _ in $(seq 1 30); do
  if curl -sf http://127.0.0.1:8765/health >/dev/null 2>&1; then
    break
  fi
  sleep 0.3
done

# Start persistent Cloudflare Quick Tunnel (HTTPS -> 127.0.0.1:8765)
rm -f "$TUNNEL_LOG"
nohup /opt/homebrew/bin/cloudflared tunnel --no-autoupdate --url http://127.0.0.1:8765 > "$TUNNEL_LOG" 2>&1 < /dev/null &
echo $! >> "$PID_FILE"

TUNNEL_URL=""
for _ in $(seq 1 40); do
  TUNNEL_URL="$(grep -Eo 'https://[a-zA-Z0-9-]+\.trycloudflare\.com' "$TUNNEL_LOG" 2>/dev/null | head -n 1 || true)"
  if [[ -n "$TUNNEL_URL" ]]; then
    break
  fi
  sleep 0.5
done

if [[ -z "$TUNNEL_URL" ]]; then
  echo "ERROR: Could not obtain trycloudflare.com URL. Check $TUNNEL_LOG" >&2
  cat "$TUNNEL_LOG" >&2 || true
  exit 1
fi

printf 'MAI_BRIDGE_TOKEN=%q\nMAI_BRIDGE_URL=%q\n' "$MAI_BRIDGE_TOKEN" "$TUNNEL_URL" > "$ENV_FILE"
chmod 600 "$ENV_FILE"

echo "TUNNEL_URL=$TUNNEL_URL"
echo "TOKEN_SAVED_IN=$ENV_FILE"
