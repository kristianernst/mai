#!/usr/bin/env bash
set -euo pipefail

SIM_UDID="${1:-D009F5A1-5D9D-4A35-BA67-5C7E4F184768}"
EVIDENCE_DIR="${2:?Usage: run-tests.sh <SIM_UDID> <EVIDENCE_DIR>}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"

mkdir -p "$EVIDENCE_DIR"
EVIDENCE_DIR="$(cd "$EVIDENCE_DIR" && pwd)"
osascript -e 'set volume with output muted' 2>/dev/null || true

echo "=== 1. Generating Xcode project ==="
(cd "$ROOT" && /opt/homebrew/bin/xcodegen generate)

echo "=== 2. Running Swift unit tests (SWIFT_STRICT_CONCURRENCY=complete) ==="
set -o pipefail
(
  cd "$ROOT"
  xcodebuild test -project Mai.xcodeproj -scheme Mai \
    -destination "id=$SIM_UDID" \
    -derivedDataPath build/DerivedData 2>&1 \
    | tee "$EVIDENCE_DIR/xcodebuild-test.log" \
    | grep -E "Test Suite|Executed [0-9]+ tests|error:|Hang Risk|TEST " \
    | tail -n 35
)

echo "=== 3. Running Python bridge pytest suite ==="
(
  cd "$ROOT/bridge"
  .venv/bin/pytest -v test_server.py 2>&1 | tee "$EVIDENCE_DIR/pytest.log"
)

echo "=== 4. Verifying Release & arm64 physical iOS builds ==="
(
  cd "$ROOT"
  xcodebuild build -project Mai.xcodeproj -scheme Mai -configuration Release \
    -destination "id=$SIM_UDID" -derivedDataPath build/DerivedData 2>&1 \
    | tee "$EVIDENCE_DIR/release-build.log" | tail -n 5
  xcodebuild build -project Mai.xcodeproj -scheme Mai -configuration Debug \
    -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO \
    -derivedDataPath build/DerivedDataDevice 2>&1 \
    | tee "$EVIDENCE_DIR/arm64-build.log" | tail -n 5
)

echo "=== ALL AUTOMATED SUITES PASSED (logs in $EVIDENCE_DIR) ==="
