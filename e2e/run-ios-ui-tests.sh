#!/bin/zsh
# Runs the iOS Simulator UI E2E tests against a real local Code Remote host.
# Usage: ./e2e/run-ios-ui-tests.sh [workspace-dir]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORKSPACE="${1:-$ROOT}"
if [[ -z "${SIM_UDID:-}" ]]; then
  SIM_UDID="$(xcrun simctl list devices available | grep -E "iPhone 17 \(" | head -1 | grep -oE "[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}")"
fi
if [[ -z "${SIM_UDID:-}" ]]; then
  SIM_UDID="$(xcrun simctl list devices available | grep -E "iPhone" | head -1 | grep -oE "[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}")"
fi
if [[ -z "${SIM_UDID:-}" ]]; then echo "No simulator found"; exit 1; fi

HOST_LOG="$(mktemp -t coderemote-host)"
HOST_HOME="$(mktemp -d -t coderemote-home)"
HOST_BIN="$(mktemp -d -t coderemote-bin)"
AGENTS_STATE="$(mktemp -t coderemote-agents-state)"
: > "$AGENTS_STATE"
REAL_CLAUDE="$(command -v claude || true)"
# Deterministic external Claude session for UI tests: only `claude agents --json` is stubbed,
# every other invocation is forwarded to the real CLI. The SDK uses its own bundled executable.
# Tests can drive the external session status by writing working|waiting|idle to $CR_UI_FAKE_AGENTS_STATE
# (defaults to idle when the state file is empty).
python3 - "$HOST_BIN/claude" "$REAL_CLAUDE" <<'PY'
import sys, shlex
target, real = sys.argv[1], sys.argv[2]
forward = f'exec {shlex.quote(real)} "$@"' if real else 'exit 1'
script = f"""#!/bin/sh
if [ "${{1:-}}" = "agents" ] && [ "${{2:-}}" = "--json" ]; then
  NOW_MS="$(( $(date +%s) * 1000 ))"
  STATUS="idle"
  STATE_FILE="${{CR_UI_FAKE_AGENTS_STATE:-}}"
  if [ -n "$STATE_FILE" ] && [ -f "$STATE_FILE" ]; then
    RAW="$(tr -d '[:space:]' < "$STATE_FILE" 2>/dev/null || true)"
    case "$RAW" in
      working|running) STATUS="running" ;;
      waiting) STATUS="waiting" ;;
      idle) STATUS="idle" ;;
    esac
  fi
  printf '[{{"pid":99999,"cwd":"%s","kind":"interactive","startedAt":%s,"sessionId":"11111111-2222-4333-8444-555555555555","name":"UI 外部会话","status":"%s"}}]' "$CR_UI_FAKE_AGENTS_CWD" "$NOW_MS" "$STATUS"
  exit 0
fi
{forward}
"""
open(target, "w").write(script)
PY
chmod +x "$HOST_BIN/claude"
echo "Starting host for workspace: $WORKSPACE"
# Drop CLAUDE_CODE_EXECPATH (set inside Claude Code shells) so `claude agents --json` resolves to the fixture stub.
env -u CLAUDE_CODE_EXECPATH PATH="$HOST_BIN:$PATH" CR_UI_FAKE_AGENTS_CWD="$WORKSPACE" CR_UI_FAKE_AGENTS_STATE="$AGENTS_STATE" CODE_REMOTE_HOME="$HOST_HOME" CODE_REMOTE_NO_QR=1 node "$ROOT/host/src/index.ts" start --tunnel none --port 0 "$WORKSPACE" > "$HOST_LOG" 2>&1 &
HOST_PID=$!
cleanup() {
  kill "$HOST_PID" 2>/dev/null || true
  rm -rf "$HOST_BIN"
  rm -f "$AGENTS_STATE"
  rm -f /tmp/coderemote-e2e-pairing.txt
  rm -f /tmp/coderemote-e2e-agents-state.txt
}
trap cleanup EXIT

for i in {1..40}; do
  if grep -q '^PAIRING: ' "$HOST_LOG"; then break; fi
  sleep 0.25
done
PAIRING="$(grep '^PAIRING: ' "$HOST_LOG" | head -1 | sed 's/^PAIRING: //')"
if [[ -z "$PAIRING" ]]; then
  echo "Host failed to print PAIRING line:"; cat "$HOST_LOG"; exit 1
fi
echo "$PAIRING" > /tmp/coderemote-e2e-pairing.txt
echo "$AGENTS_STATE" > /tmp/coderemote-e2e-agents-state.txt
echo "Pairing string saved."

xcrun simctl boot "$SIM_UDID" 2>/dev/null || true
xcrun simctl bootstatus "$SIM_UDID" -b >/dev/null 2>&1 || true

# Make the Simulator show the real software keyboard (hardware keyboard simulation hides it).
SOFT_KB_BIN="$ROOT/scripts/.build/sim-software-keyboard"
if [[ ! -x "$SOFT_KB_BIN" || "$ROOT/scripts/sim-software-keyboard.m" -nt "$SOFT_KB_BIN" ]]; then
  mkdir -p "$(dirname "$SOFT_KB_BIN")"
  clang -fobjc-arc -framework Foundation "$ROOT/scripts/sim-software-keyboard.m" -o "$SOFT_KB_BIN" 2>/dev/null || true
fi
if [[ -x "$SOFT_KB_BIN" ]]; then
  "$SOFT_KB_BIN" "$SIM_UDID" off >/dev/null 2>&1 || true
fi

xcrun simctl uninstall "$SIM_UDID" dev.coderemote.app 2>/dev/null || true

RESULT_BUNDLE="$ROOT/docs/acceptance/ios-ui-$(date +%Y%m%d-%H%M%S).xcresult"
mkdir -p "$ROOT/docs/acceptance"
cd "$ROOT/ios"
ONLY_TARGET="${ONLY_TESTING:-CodeRemoteUITests}"
set +e
xcodebuild test \
  -project CodeRemote.xcodeproj \
  -scheme CodeRemote \
  -destination "platform=iOS Simulator,id=$SIM_UDID" \
  -derivedDataPath DerivedData \
  -only-testing:"$ONLY_TARGET" \
  -resultBundlePath "$RESULT_BUNDLE" \
  -parallel-testing-enabled NO \
  TEST_RUNNER_CR_PAIRING_STRING="$PAIRING" \
  CR_PAIRING_STRING="$PAIRING" \
  TEST_RUNNER_CR_UI_FAKE_AGENTS_STATE="$AGENTS_STATE" \
  CR_UI_FAKE_AGENTS_STATE="$AGENTS_STATE" 2>&1 | tee "$ROOT/docs/acceptance/ios-ui-test.log" | grep -E "Test Case|Test Suite|TEST (SUCCEEDED|FAILED)|error:|failed|passed" | tail -60
TEST_STATUS=${pipestatus[1]}
set -e
cp "$HOST_LOG" "$ROOT/docs/acceptance/ios-host.log" 2>/dev/null || true
echo "TEST_STATUS=$TEST_STATUS"
if [[ ! -d "$RESULT_BUNDLE" ]]; then echo "no result bundle"; fi
echo "Result bundle: $RESULT_BUNDLE"

EXPORT_TMP="$(mktemp -d -t coderemote-att)"
xcrun xcresulttool export attachments --path "$RESULT_BUNDLE" --output-path "$EXPORT_TMP" >/dev/null 2>&1 || true
SCREENSHOT_DIR="$ROOT/docs/acceptance/screenshots"
mkdir -p "$SCREENSHOT_DIR"
find "$SCREENSHOT_DIR" -maxdepth 1 -name '*.png' -delete 2>/dev/null || true
python3 - "$EXPORT_TMP" "$SCREENSHOT_DIR" <<'PY'
import json, os, shutil, sys
src, dst = sys.argv[1], sys.argv[2]
manifest = os.path.join(src, "manifest.json")
if os.path.exists(manifest):
    for test in json.load(open(manifest)):
        for att in test.get("attachments", []):
            name = att.get("suggestedHumanReadableName", "")
            if name.endswith(".png"):
                clean = name.split("_")[0] + ".png"
                shutil.copyfile(os.path.join(src, att["exportedFileName"]), os.path.join(dst, clean))
                print("screenshot:", clean)
PY
