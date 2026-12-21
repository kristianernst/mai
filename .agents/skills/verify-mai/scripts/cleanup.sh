#!/usr/bin/env bash
set -euo pipefail

RUN_ID="${1:?Usage: cleanup.sh <RUN_ID>}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
SCRATCH_DIR="$ROOT/build/verify-scratch/$RUN_ID"
EVIDENCE_DIR="$ROOT/build/verify-artifacts/$RUN_ID"
PID_FILE="$SCRATCH_DIR/bridge.pid"

# Copy bridge log into durable evidence before removing scratch state
if [[ -f "$SCRATCH_DIR/bridge.log" && -d "$EVIDENCE_DIR" ]]; then
  cp "$SCRATCH_DIR/bridge.log" "$EVIDENCE_DIR/bridge.log"
fi

# Kill ONLY the verification bridge PID started by this run (never pkill by process name!)
if [[ -f "$PID_FILE" ]]; then
  PID="$(cat "$PID_FILE")"
  if [[ -n "$PID" ]] && kill -0 "$PID" 2>/dev/null; then
    kill "$PID" 2>/dev/null || true
    for _ in $(seq 1 15); do
      kill -0 "$PID" 2>/dev/null || break
      sleep 0.2
    done
    kill -9 "$PID" 2>/dev/null || true
  fi
fi

rm -rf "$SCRATCH_DIR"
echo "CLEANUP_OK scratch_removed=$SCRATCH_DIR evidence_preserved=$EVIDENCE_DIR"
