#!/usr/bin/env bash
# Read-only preflight for /code-remote-test-evaluation.
# Usage: collect-evaluation-context.sh [--topic <topic-dir-or-name>] [--base HEAD]
set -euo pipefail

BASE="HEAD"
TOPIC=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --topic) TOPIC="${2:-}"; shift 2 ;;
    --base) BASE="${2:-HEAD}"; shift 2 ;;
    -h|--help)
      printf 'Usage: %s [--topic <topic-dir-or-name>] [--base <ref>]\n' "$0"; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "ERROR: not inside a git worktree" >&2; exit 1
fi

echo "== Code Remote test evaluation preflight =="
echo "date: $(date '+%Y-%m-%d %H:%M:%S %Z')"
echo "repo: $(pwd)"
echo "branch: $(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo '(detached)')"
echo "base: $BASE  head: $(git rev-parse --short HEAD 2>/dev/null || echo '(none)')"
echo

CHANGED="$( { git diff --name-only "$BASE" 2>/dev/null; git diff --cached --name-only "$BASE" 2>/dev/null; git ls-files --others --exclude-standard 2>/dev/null; } | sed '/^$/d' | sort -u || true)"

echo "== Changed files (tracked vs $BASE + untracked) =="
if [[ -z "$CHANGED" ]]; then echo "(none)"; else printf '%s\n' "$CHANGED" | sed 's/^/  /'; fi
echo

echo "== Required test layers (by change surface, per docs/testing/ACCEPTANCE.md §2) =="
add_layer() { printf '  - %s\n' "$1"; }
LAYERS="$(mktemp)"
has() { printf '%s\n' "$CHANGED" | grep -qE "$1"; }
if has '^host/src/(protocol\.ts|server\.ts|claude-manager\.ts)$'; then
  add_layer "Host core/protocol changed → L1 (npm run typecheck + node-test host/test) + L2 (e2e/acceptance.test.ts related/full) + L3 (CodeRemoteTests) + related L4" >> "$LAYERS"
fi
if has '^host/src/terminal-manager\.ts$'; then
  add_layer "terminal-manager changed → L1 terminal.test.ts + L2 terminal session + L3 TerminalHistory*/terminal tests + L4 test04" >> "$LAYERS"
fi
if has '^host/src/tunnels/'; then
  add_layer "tunnels changed → L1 tunnels.test.ts + L2 ngrok/lan/cloudflare patterns (or notCovered if env missing)" >> "$LAYERS"
fi
if has '^ios/CodeRemote/(TerminalView\.swift|web/terminal\.html)$'; then
  add_layer "Terminal UI/keyboard/gesture changed → L3 CodeRemoteTests + L4 related/full UI (test01 keyboard + affected test06 etc, screenshots)" >> "$LAYERS"
fi
if has '^ios/CodeRemote/.*\.swift$' && ! has '^ios/CodeRemote/(TerminalView\.swift|web/terminal\.html)$'; then
  add_layer "iOS UI/model/network changed → L3 CodeRemoteTests + L4 related UI/all flows + screenshots" >> "$LAYERS"
fi
if has '^(ios/CodeRemote/(Models|HostClient|AppModel)\.swift|host/src/protocol\.ts)$'; then
  add_layer "Model/protocol/connection changed → L1/L2 protocol checks + L3 + L4 full flow" >> "$LAYERS"
fi
if has '^e2e/|^\.claude/adapters/|^\.claude/test-evidence\.config\.json|^\.claude/scripts/'; then
  add_layer "Test harness/adapter/config changed → preflight + normalize + validate/smoke + 相关层重跑" >> "$LAYERS"
fi
if has '^docs/|^PROGRESS\.md$|^README'; then
  add_layer "Docs-only changes present → 如无产品/测试源码变化，可不跑运行时层，但需在回复/记录中说明「仅文档改动」" >> "$LAYERS"
fi
if ! has '^(host/src/|ios/|e2e/|scripts/)'; then
  add_layer "No runtime source changes detected → 仅文档/配置；若不需运行时评测请明确说明（不能伪造 PASS）" >> "$LAYERS"
fi
cat "$LAYERS"; rm -f "$LAYERS"
echo

echo "== Deep semantic audit mode hint =="
if has '^(host/src/(auth|server|protocol|claude-manager|terminal-manager)\.ts|host/src/tunnels/|ios/CodeRemote/(TerminalView|Models|HostClient|ClaudeChatView|SessionListView|BackgroundConvertSheet)\.swift|ios/CodeRemote/web/terminal\.html$)'; then
  echo "  suggested mode: deep (dispatch code-remote-evidence-auditor after mechanical PASS; validate with --require-semantic)"
elif has '^(ios/CodeRemote/|host/src/)'; then
  echo "  suggested mode: deep-or-standard (behavior change; deep recommended)"
else
  echo "  suggested mode: standard (or docs-only)"
fi
echo

echo "== Topic & test artifacts =="
TOPIC_DIR=""
if [[ -n "$TOPIC" ]]; then
  if [[ -d "$TOPIC" ]]; then TOPIC_DIR="$TOPIC"
  elif [[ -d "docs/plans/$TOPIC" ]]; then TOPIC_DIR="docs/plans/$TOPIC"
  fi
fi
if [[ -z "$TOPIC_DIR" ]]; then
  # Prefer topic dirs touched by the diff, else newest topic dir.
  TOPIC_DIR="$(printf '%s\n' "$CHANGED" | grep -E '^docs/plans/[^/]+/' | cut -d/ -f1-3 | sort -u | tail -1 || true)"
fi
if [[ -z "$TOPIC_DIR" ]]; then
  TOPIC_DIR="$(find docs/plans -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -1 || true)"
fi
if [[ -z "$TOPIC_DIR" || ! -d "$TOPIC_DIR" ]]; then
  echo "  (no topic directory found under docs/plans/)"
else
  echo "  topic: $TOPIC_DIR"
  TD="$TOPIC_DIR/test/acceptance"
  echo "  testDir: $TD"
  [[ -f "$TOPIC_DIR/README.md" ]] && echo "  [ok] README.md" || echo "  [missing] README.md"
  [[ -f "$TOPIC_DIR/design.md" || -f "$TOPIC_DIR/design/r1.md" ]] && echo "  [ok] design" || echo "  [missing] design.md / design/r1.md"
  [[ -f "$TOPIC_DIR/review/final.md" ]] && echo "  [ok] review/final.md" || echo "  [warn] review/final.md missing (review may be incomplete)"
  if [[ -d "$TD" ]]; then
    for f in "$TD"/*-test-blueprint.md "$TD"/testcases.yaml "$TD"/testcases.normalized.json "$TD"/validation.json "$TD"/coverage-check.json "$TD"/assertion-strength.json "$TD"/*-test-report.json "$TD"/*-test-report.html "$TD"/audit-record.json "$TD"/audit-mechanical.json "$TD"/audit.md; do
      if [[ -f "$f" ]]; then printf '  [ok] %s\n' "${f#$TD/}"; else printf '  [missing] %s\n' "${f#$TD/}"; fi
    done
    [[ -d "$TD/runs" ]] && echo "  [ok] runs/ ($(find "$TD/runs" -type f | wc -l | tr -d ' ') files)" || echo "  [missing] runs/"
    if [[ -d "$TD/runs/screenshots" ]]; then
      echo "  screenshots in runs: $(find "$TD/runs/screenshots" -maxdepth 1 -name '*.png' | wc -l | tr -d ' ')"
    fi
    report_mtime=""
    for r in "$TD"/*-test-report.json; do [[ -f "$r" ]] && report_mtime="$(stat -f %m "$r" 2>/dev/null || echo '')"; done
    if [[ -n "$report_mtime" ]]; then
      newer="$(find host/src ios/CodeRemote ios/CodeRemoteTests ios/CodeRemoteUITests e2e -type f \( -name '*.ts' -o -name '*.swift' -o -name '*.html' \) -newermt "@$((report_mtime))" 2>/dev/null | head -20 || true)"
      if [[ -n "$newer" ]]; then
        echo "  [FRESHNESS] source files newer than last report (evaluation is stale; rerun):"
        printf '%s\n' "$newer" | sed 's/^/      /'
      else
        echo "  [freshness] no product/test source newer than last report (still rerun after changes)"
      fi
    fi
  else
    echo "  [missing] test/acceptance directory — tester should create blueprint + testcases.yaml first"
  fi
fi
echo

echo "== Docs present =="
for f in docs/testing/ACCEPTANCE.md CLAUDE.md PROJECT_CHECKLIST.md REVIEW.md; do
  [[ -f "$f" ]] && echo "  [ok] $f" || echo "  [missing] $f"
done
echo

echo "== Reminder =="
echo "Freeze product/tests → dispatch code-remote-acceptance-tester → validate-test-evaluation.mjs → audit --check-fresh → (deep) code-remote-evidence-auditor → only commit when publishable=true."
