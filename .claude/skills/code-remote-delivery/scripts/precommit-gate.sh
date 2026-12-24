#!/usr/bin/env bash
# Delivery gate for pre-commit: runtime changes need completed review + current test-evaluation evidence.
# Bypass only for emergencies with: git commit --no-verify (record why in PROGRESS/PR).
set -euo pipefail

if [[ "${CR_SKIP_DELIVERY_GATE:-}" == "1" ]]; then
  echo "WARN: delivery gate skipped via CR_SKIP_DELIVERY_GATE=1 (record why in PR/PROGRESS)" >&2
  exit 0
fi

root="$(git rev-parse --show-toplevel)"
cd "$root"

staged="$(git diff --cached --name-only --diff-filter=ACMR)"
[[ -z "$staged" ]] && exit 0

runtime="$(printf '%s\n' "$staged" | grep -E '^(host/src/|ios/CodeRemote/|e2e/)' || true)"
if [[ -z "$runtime" ]]; then
  exit 0
fi

topics=()
while IFS= read -r line; do [[ -n "$line" ]] && topics+=("$line"); done < <(git status --porcelain docs/plans | awk '{print $NF}' | grep -E '^docs/plans/[^/]+/' | cut -d/ -f1-3 | sort -u || true)
if [[ ${#topics[@]} -eq 0 ]]; then
  while IFS= read -r line; do [[ -n "$line" ]] && topics+=("$line"); done < <(find docs/plans -mindepth 1 -maxdepth 1 -type d | sort | tail -1)
fi

failed=0
for topic in "${topics[@]}"; do
  [[ -z "$topic" || ! -d "$topic" ]] && continue
  echo "== delivery gate: $topic"
  if [[ ! -f "$topic/review/final.md" ]]; then
    echo "  [FAIL] missing review/final.md (run /code-remote-review first)" >&2
    failed=1
  else
    echo "  [ok] review/final.md"
  fi
  td="$topic/test/acceptance"
  if [[ -d "$td" ]]; then
    if ! node .claude/skills/code-remote-test-evaluation/scripts/validate-test-evaluation.mjs "$td"; then
      echo "  [FAIL] test-evaluation artifacts invalid or stale (run /code-remote-test-evaluation)" >&2
      failed=1
    fi
  else
    echo "  [FAIL] runtime change requires test/acceptance evidence under $td (run /code-remote-test-evaluation; emergency bypass: git commit --no-verify)" >&2
    failed=1
  fi
done

if [[ "$failed" -ne 0 ]]; then
  echo "Delivery gate blocked commit. Fix gates, or use --no-verify for an explicit emergency." >&2
  exit 1
fi
echo "Delivery gate OK"
