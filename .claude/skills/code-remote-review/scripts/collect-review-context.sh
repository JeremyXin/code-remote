#!/usr/bin/env bash
# Read-only preflight context collector for /code-remote-review.
# Usage: collect-review-context.sh [--base <ref>] [--scope <path> ...]
# Prints human-readable facts + red flags. Never writes to the repository.
set -euo pipefail

BASE="HEAD"
SCOPES=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --base) BASE="${2:-HEAD}"; shift 2 ;;
    --scope) SCOPES+=("${2:-}"); shift 2 ;;
    -h|--help)
      printf 'Usage: %s [--base <ref>] [--scope <path> ...]\n' "$0"; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "ERROR: not inside a git worktree" >&2; exit 1
fi

SCOPE_ARGS=()
if [[ ${#SCOPES[@]} -gt 0 ]]; then
  SCOPE_ARGS=(-- "${SCOPES[@]}")
fi

echo "== Code Remote review preflight =="
echo "date: $(date '+%Y-%m-%d %H:%M:%S %Z')"
echo "repo: $(pwd)"
echo "branch: $(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo '(detached)')"
echo "base: $BASE"
echo "head: $(git rev-parse --short HEAD 2>/dev/null || echo '(none)')"
echo "range: $BASE .. working tree (including untracked)"
echo

echo "== Commits since base (if base is an ancestor) =="
if git merge-base --is-ancestor "$BASE" HEAD 2>/dev/null; then
  git log --oneline "$BASE"..HEAD 2>/dev/null | head -20 || true
else
  echo "(base is not an ancestor of HEAD or repository has no commits; skipped)"
fi
echo

echo "== git status =="
git status --short --branch
echo

CHANGED_TRACKED="$(git diff --name-only "$BASE" -- "${SCOPES[@]:-}" 2>/dev/null || true)"
CHANGED_ALL="$(git diff --name-only "$BASE" ${SCOPE_ARGS[@]+"${SCOPE_ARGS[@]}"} 2>/dev/null || true)"
CHANGED_STAGED="$(git diff --cached --name-only "$BASE" ${SCOPE_ARGS[@]+"${SCOPE_ARGS[@]}"} 2>/dev/null || true)"
UNTRACKED="$(git ls-files --others --exclude-standard ${SCOPE_ARGS[@]+"${SCOPE_ARGS[@]}"} 2>/dev/null || true)"
DELETED="$(git diff --diff-filter=D --name-only "$BASE" ${SCOPE_ARGS[@]+"${SCOPE_ARGS[@]}"} 2>/dev/null || true)"
ALL_CHANGED="$(printf '%s\n%s\n%s\n' "$CHANGED_ALL" "$CHANGED_STAGED" "$UNTRACKED" | sed '/^$/d' | sort -u)"

echo "== Changed files (tracked vs $BASE + untracked) =="
if [[ -z "$ALL_CHANGED" ]]; then
  echo "(none)"
else
  printf '%s\n' "$ALL_CHANGED" | sed 's/^/  /'
fi
echo

echo "== Diff stat =="
git diff --stat "$BASE" ${SCOPE_ARGS[@]+"${SCOPE_ARGS[@]}"} 2>/dev/null || true
echo

echo "== Untracked files (name + size) =="
if [[ -z "$UNTRACKED" ]]; then
  echo "(none)"
else
  while IFS= read -r f; do
    [[ -z "$f" ]] && continue
    if [[ -f "$f" ]]; then
      sz="$(wc -c < "$f" | tr -d ' ')"
    else
      sz="dir"
    fi
    printf '  %10s  %s\n' "$sz" "$f"
  done <<< "$UNTRACKED"
fi
echo

TMP_FLAGS="$(mktemp)"
trap 'rm -f "$TMP_FLAGS"' EXIT
flag() { printf '  - %s\n' "$1" >> "$TMP_FLAGS"; }

echo "== Red flags / prompts =="

has_file() { printf '%s\n' "$ALL_CHANGED" | grep -qxF "$1"; }
has_pattern() { printf '%s\n' "$ALL_CHANGED" | grep -qE "$1"; }
file_changed() { [[ -n "${ALL_CHANGED:-}" ]] && printf '%s\n' "$ALL_CHANGED" | grep -qE "$1"; }

# 1) Deleted tracked files (especially acceptance screenshots / configs)
if [[ -n "$DELETED" ]]; then
  flag "Deleted tracked files (verify intentional and not stale screenshots/configs):"
  while IFS= read -r f; do [[ -n "$f" ]] && printf '      %s\n' "$f" >> "$TMP_FLAGS"; done <<< "$DELETED"
fi

# 2) Protocol / models sync
if file_changed '^host/src/protocol\.ts$' && ! file_changed '^ios/CodeRemote/Models\.swift$'; then
  flag "host/src/protocol.ts changed without ios/CodeRemote/Models.swift (protocol mirror rule)."
fi
if file_changed '^ios/CodeRemote/Models\.swift$' && ! file_changed '^host/src/protocol\.ts$'; then
  flag "ios/CodeRemote/Models.swift changed without host/src/protocol.ts (confirm old/new compatibility)."
fi

# 3) New Swift files without project file update / xcodegen
NEW_SWIFT="$(git diff --diff-filter=A --name-only "$BASE" ${SCOPE_ARGS[@]+"${SCOPE_ARGS[@]}"} 2>/dev/null | grep -E '\.swift$' || true)"
if [[ -n "$NEW_SWIFT" ]] && ! file_changed '^ios/CodeRemote\.xcodeproj/project\.pbxproj$'; then
  flag "New Swift file(s) added without project.pbxproj change — did you run 'xcodegen generate'?"
fi

# 4) UI / terminal / keyboard changes prompts
if file_changed '(^ios/CodeRemote/.*(View|Sheet|Scanner|Chat)\.swift$|^ios/CodeRemote/web/terminal\.html$|^ios/CodeRemote/Theme\.swift$)'; then
  if ! file_changed '^ios/CodeRemoteUITests/'; then
    flag "iOS UI/terminal files changed without ios/CodeRemoteUITests changes — verify UI test coverage or state why none needed."
  fi
  if file_changed '^ios/CodeRemote/web/terminal\.html$'; then
    flag "terminal.html changed — verify tap/keyboard bridge, swipe/scroll gestures, screenReaderMode and test01/test06 regressions."
  fi
fi

# 5) Host changes without tests
if file_changed '^host/src/' && ! file_changed '^(host/test/|e2e/)'; then
  flag "host/src changed without host/test or e2e changes — confirm existing coverage or add tests."
fi

# 6) Acceptance / review artifacts
TOPIC_DIRS="$(printf '%s\n' "$ALL_CHANGED" | grep -E '^docs/plans/[^/]+/' | cut -d/ -f1-3 | sort -u || true)"
if [[ -n "$TOPIC_DIRS" ]]; then
  while IFS= read -r d; do
    [[ -z "$d" ]] && continue
    printf '  - topic dir: %s\n' "$d" >> "$TMP_FLAGS"
    [[ -f "$d/design.md" || -f "$d/design/r1.md" ]] || flag "  $d has no design.md/design/r1.md (READ error? confirm)." 2>/dev/null || true
  done <<< "$TOPIC_DIRS"
fi
if file_changed '^ios/|^host/'; then
  if ! file_changed '^docs/plans/.*/review/'; then
    flag "Product/test changes without docs/plans/<topic>/review/ report yet — run review and record r*.md/final.md."
  fi
fi

# 7) Acceptance screenshot sanity (if docs/acceptance/screenshots changed)
if file_changed '^docs/acceptance/screenshots/'; then
  n_now="$(find docs/acceptance/screenshots -maxdepth 1 -name '*.png' 2>/dev/null | wc -l | tr -d ' ')"
  flag "docs/acceptance/screenshots changed: currently $n_now PNG files. Confirm full suite was re-run and screenshots are from the same run (partial runs delete 01-17)."
fi

# 8) Large files added/changed
LARGE_FILES="$(git diff --name-only "$BASE" ${SCOPE_ARGS[@]+"${SCOPE_ARGS[@]}"} 2>/dev/null | while IFS= read -r f; do
  [[ -f "$f" ]] || continue
  sz="$(wc -c < "$f" | tr -d ' ')"
  if [[ "$sz" -gt 1048576 ]]; then printf '%s (%s bytes)\n' "$f" "$sz"; fi
done || true)"
if [[ -n "$LARGE_FILES" ]]; then
  flag "Large tracked file changes (>1 MiB) — verify intentional (screenshots/binaries/docs runs):"
  while IFS= read -r f; do [[ -n "$f" ]] && printf '      %s\n' "$f" >> "$TMP_FLAGS"; done <<< "$LARGE_FILES"
fi

# 9) Secret-like additions in diff (do not echo values; only file:line + pattern name)
SECRET_HITS="$(git diff -U0 "$BASE" ${SCOPE_ARGS[@]+"${SCOPE_ARGS[@]}"} -- . ':(exclude)package-lock.json' ':(exclude)docs/acceptance/screenshots/**' 2>/dev/null \
  | awk '
    /^\+\+\+ b\// { file=substr($0,7); next }
    /^\+[^+]/ {
      line=$0
      if (line ~ /sk-ant-[A-Za-z0-9_-]{10,}/ || line ~ /gh[pousr]_[A-Za-z0-9]{20,}/ || line ~ /-----BEGIN [A-Z ]*PRIVATE KEY-----/ || line ~ /NGROK_AUTHTOKEN[[:space:]]*=[[:space:]]*[^[:space:]<"'"'"']/ || line ~ /authtoken:[[:space:]]*[A-Za-z0-9_-]{10,}/ || line ~ /ANTHROPIC_AUTH_TOKEN[[:space:]]*[:=][[:space:]]*[^[:space:]<"'"'"']/) {
        print "      " file " (added line matches secret pattern)"
      }
    }' | sort -u || true)"
if [[ -n "$SECRET_HITS" ]]; then
  flag "Possible secret material in added lines (review manually; never commit):"
  printf '%s\n' "$SECRET_HITS" >> "$TMP_FLAGS"
fi

# 10) Working tree / untracked generated noise
if printf '%s\n' "$UNTRACKED" | grep -qE '(^|/)(DerivedData|node_modules|build|\.DS_Store|.*\.xcresult)(/|$)'; then
  flag "Untracked build/generated artifacts present — do not commit them."
fi

if [[ -s "$TMP_FLAGS" ]]; then
  cat "$TMP_FLAGS"
else
  echo "  (no automated red flags — still verify design/tests/review artifacts manually)"
fi
echo

echo "== Project docs present =="
for f in CLAUDE.md REVIEW.md PROJECT_CHECKLIST.md PROGRESS.md docs/DECISIONS.md docs/testing/ACCEPTANCE.md; do
  if [[ -f "$f" ]]; then echo "  [ok] $f"; else echo "  [missing] $f"; fi
done
echo

echo "== Reminder =="
echo "Dispatch code-remote-reviewer with: scope, mode (standard/deep), topic design path(s), user-confirmed items,"
echo "preflight red flags, and require the complete structured report template as its FINAL message."
