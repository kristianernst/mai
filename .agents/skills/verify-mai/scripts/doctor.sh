#!/usr/bin/env bash
set -euo pipefail

PORT="${1:-18765}"
SIM_UDID="${2:-D009F5A1-5D9D-4A35-BA67-5C7E4F184768}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"

echo "=== Mai Verification Doctor ==="
echo "Repo:       $ROOT"
echo "Git HEAD:   $(git -C "$ROOT" rev-parse --short HEAD) ($(git -C "$ROOT" branch --show-current))"
echo "Mac Muted:  $(osascript -e 'output muted of (get volume settings)' 2>/dev/null || echo unknown)"
echo "xcodegen:   $(command -v xcodegen || echo MISSING)"
echo "xcodebuild: $(command -v xcodebuild || echo MISSING)"
echo "bridge venv: $(test -x "$ROOT/bridge/.venv/bin/pytest" && echo OK || echo MISSING)"

SIM_LINE="$(xcrun simctl list devices booted 2>/dev/null | grep "$SIM_UDID" || true)"
if [[ -n "$SIM_LINE" ]]; then
  echo "Simulator:  BOOTED ($SIM_LINE)"
else
  echo "Simulator:  NOT BOOTED for $SIM_UDID (call device_list / device_open)"
fi

HEALTH="$(curl -sf --max-time 3 "http://127.0.0.1:$PORT/health" 2>/dev/null || true)"
if [[ -n "$HEALTH" ]]; then
  if ! printf '%s' "$HEALTH" | "$ROOT/bridge/.venv/bin/python" -c 'import json,sys; sys.exit(json.load(sys.stdin).get("authenticated") is not False)'; then
    echo "Expected a guest bridge. Refusing to fetch catalog data." >&2
    exit 1
  fi
  echo "Bridge($PORT): HEALTHY $HEALTH"
  NEW_STATUS="$(curl -s --max-time 15 -o /dev/null -w 'HTTP %{http_code} in %{time_total}s (%{size_download}B)' "http://127.0.0.1:$PORT/explore/new?limit=3" 2>/dev/null || echo 'UNREACHABLE')"
  echo "ExploreNew: $NEW_STATUS"
else
  echo "Bridge($PORT): OFFLINE (start with .agents/skills/verify-mai/scripts/start-verify-bridge.sh)"
  exit 1
fi
