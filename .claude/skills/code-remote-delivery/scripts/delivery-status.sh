#!/usr/bin/env bash
# Read-only delivery status helper for /code-remote-delivery SOP.
# Usage: delivery-status.sh [--topic <topic-dir-or-name>] [--base HEAD]
set -euo pipefail

BASE="HEAD"
TOPIC=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --topic) TOPIC="${2:-}"; shift 2 ;;
    --base) BASE="${2:-HEAD}"; shift 2 ;;
    -h|--help) printf 'Usage: %s [--topic <topic-dir-or-name>] [--base <ref>]\n' "$0"; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "ERROR: not inside a git worktree" >&2; exit 1
fi

CHANGED="$( { git diff --name-only "$BASE" 2>/dev/null; git diff --cached --name-only "$BASE" 2>/dev/null; git ls-files --others --exclude-standard 2>/dev/null; } | sed '/^$/d' | sort -u || true)"
has() { printf '%s\n' "$CHANGED" | grep -qE "$1"; }

echo "== Code Remote delivery status =="
echo "branch: $(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo '(detached)')  head: $(git rev-parse --short HEAD 2>/dev/null || echo '(none)')"
CHANGED_COUNT="$(printf '%s\n' "$CHANGED" | grep -c . || true)"
echo "changed files (vs $BASE, incl untracked): $CHANGED_COUNT"
if [[ "$CHANGED_COUNT" -gt 0 ]]; then printf '%s\n' "$CHANGED" | sed 's/^/  /'; fi
echo

# Classify runtime/UI/docs-only
RUNTIME=0; UI=0; DOCS_ONLY=0
if has '^(host/src/|ios/CodeRemote/|e2e/|scripts/)'; then RUNTIME=1; fi
if has '^(ios/CodeRemote/.*(View|Sheet|Scanner|Chat)\.swift$|ios/CodeRemote/Theme\.swift$|ios/CodeRemote/web/terminal\.html$|ios/CodeRemote/SessionListView\.swift$|ios/CodeRemote/ClaudeChatView\.swift$|ios/CodeRemote/TerminalView\.swift$)'; then UI=1; fi
if [[ "$RUNTIME" -eq 0 ]]; then DOCS_ONLY=1; fi

echo "== Change classification =="
if [[ "$RUNTIME" -eq 1 ]]; then echo "  type: runtime (feature/fix)"; echo "  UI-touching: $([[ $UI -eq 1 ]] && echo yes || echo no)"; else echo "  type: docs-harness (no runtime product source changed)"; fi
if [[ "$RUNTIME" -eq 0 && "$DOCS_ONLY" -eq 1 ]]; then
  if has '^(e2e/|\.claude/adapters/|\.claude/test-evidence\.config\.json)'; then
    echo "  note: test harness/adapter changed → run preflight + normalize + validate/smoke"
  fi
fi
echo

# Resolve topic
TOPIC_DIR=""
if [[ -n "$TOPIC" ]]; then
  if [[ -d "$TOPIC" ]]; then TOPIC_DIR="$TOPIC"; elif [[ -d "docs/plans/$TOPIC" ]]; then TOPIC_DIR="docs/plans/$TOPIC"; fi
fi
if [[ -z "$TOPIC_DIR" ]]; then
  TOPIC_DIR="$(printf '%s\n' "$CHANGED" | grep -E '^docs/plans/[^/]+/' | cut -d/ -f1-3 | sort -u | tail -1 || true)"
fi
if [[ -z "$TOPIC_DIR" ]]; then
  TOPIC_DIR="$(find docs/plans -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -1 || true)"
fi

NEXT_STAGE="G5/commit-ready-check"
if [[ -n "$TOPIC_DIR" && -d "$TOPIC_DIR" ]]; then
  echo "== Topic artifacts: $TOPIC_DIR =="
  TD="$TOPIC_DIR/test/acceptance"
  [[ -f "$TOPIC_DIR/README.md" ]] && echo "  [ok] README.md" || { echo "  [missing] README.md"; NEXT_STAGE="G0"; }
  if [[ -f "$TOPIC_DIR/design.md" || -f "$TOPIC_DIR/design/r1.md" ]]; then echo "  [ok] design"; else echo "  [missing] design (UI gate may be pending)"; [[ "$UI" -eq 1 ]] && NEXT_STAGE="G1/design"; fi
  # review files
  REVIEWS="$(find "$TOPIC_DIR/review" -maxdepth 1 -name 'r*.md' -type f 2>/dev/null | sort || true)"
  if [[ -n "$REVIEWS" ]]; then
    echo "  [ok] review reports: $(printf '%s\n' "$REVIEWS" | xargs -n1 basename | tr '\n' ' ')"
  else
    echo "  [missing] review/r*.md"
    [[ "$NEXT_STAGE" != "G0" && "$NEXT_STAGE" != "G1/design" ]] && NEXT_STAGE="G3/review"
  fi
  if [[ -f "$TOPIC_DIR/review/final.md" ]]; then echo "  [ok] review/final.md"; else echo "  [warn] review/final.md missing"; [[ "$NEXT_STAGE" == "G5/commit-ready-check" ]] && NEXT_STAGE="G3/review"; fi
  # review validator on latest report if present
  if [[ -n "$REVIEWS" ]]; then
    latest_rev="$(printf '%s\n' "$REVIEWS" | tail -1)"
    if command -v node >/dev/null 2>&1 && [[ -f ".claude/skills/code-remote-review/scripts/validate-review-report.mjs" ]]; then
      if node .claude/skills/code-remote-review/scripts/validate-review-report.mjs "$latest_rev" >/dev/null 2>&1; then
        echo "  [ok] review validator: $(basename "$latest_rev")"
      else
        echo "  [warn] review validator INVALID for $(basename "$latest_rev") (may be a legacy/partial file; validate latest reviewer output)"
      fi
    fi
  fi

  if [[ -d "$TD" ]]; then
    echo "  test/acceptance present"
    if command -v node >/dev/null 2>&1 && [[ -f ".claude/skills/code-remote-test-evaluation/scripts/validate-test-evaluation.mjs" ]]; then
      if out="$(node .claude/skills/code-remote-test-evaluation/scripts/validate-test-evaluation.mjs "$TD" 2>&1)"; then
        echo "  [ok] test-evaluation validator: $out"
      else
        echo "  [FAIL] test-evaluation validator: $out"
        [[ "$NEXT_STAGE" == "G5/commit-ready-check" ]] && NEXT_STAGE="G4/test-evaluation"
      fi
    fi
  else
    echo "  [missing] test/acceptance/"
    [[ "$NEXT_STAGE" == "G5/commit-ready-check" ]] && NEXT_STAGE="G4/test-evaluation"
  fi
else
  echo "== Topic artifacts: none found under docs/plans/ =="
  [[ "$RUNTIME" -eq 1 ]] && NEXT_STAGE="G0/topic-init"
fi
echo

echo "== Suggested next stage =="
echo "  $NEXT_STAGE"
echo "  SOP: .claude/skills/code-remote-delivery/SKILL.md ; matrix: references/sop-matrix.md"
