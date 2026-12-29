import json
import os
import pathlib
import urllib.error
import urllib.request


def read_optional(path: str, limit: int = 12000) -> str:
    file_path = pathlib.Path(path)
    if not file_path.exists():
        return ""
    return file_path.read_text(encoding="utf-8", errors="ignore")[:limit]


def main() -> None:
    base = (os.environ.get("DEEPSEEK_BASE_URL") or "https://api.deepseek.com").rstrip("/")
    model = os.environ.get("DEEPSEEK_MODEL") or "deepseek-flash"
    key = os.environ.get("DEEPSEEK_API_KEY", "")
    if not key:
        raise SystemExit("DEEPSEEK_API_KEY secret is not configured")

    diff = pathlib.Path("pr.diff.capped").read_text(encoding="utf-8", errors="ignore")
    stat = pathlib.Path("pr-stat.txt").read_text(encoding="utf-8", errors="ignore")
    files_text = read_optional("pr-files.txt", limit=20000)
    changed_files = [line.strip() for line in files_text.splitlines() if line.strip()]

    docs = []
    doc_paths = [
        "REVIEW.md",
        "PROJECT_CHECKLIST.md",
        ".claude/skills/code-remote-review/references/report-template.md",
    ]
    if any(path.startswith("ios/") for path in changed_files):
        doc_paths.append(".claude/skills/code-remote-review/references/swift.md")
    if any(
        path.startswith(("host/", "e2e/", "scripts/", ".claude/")) for path in changed_files
    ):
        doc_paths.append(".claude/skills/code-remote-review/references/typescript.md")
    for name in doc_paths:
        content = read_optional(name)
        if content:
            docs.append(f"### {name}\n{content}")

    prompt = f"""You are the Code Remote pull request review bot. Review the changes in this pull request.
Follow the repository review contract below and produce the FULL structured review report in English.

Output format requirements (mirror `.claude/skills/code-remote-review/references/report-template.md`, translated to English):
1. First line exactly: `Critical N / Major N / Minor N`
2. Risk level: `Low | Medium | High — one-sentence rationale`
3. Review scope: `base..head (PR diff); mode: standard | deep; topic: <topic if identifiable, else N/A>`
4. Snapshot: changed files / diff stats (state when the diff was truncated)
5. `## Top 10 checklist results` — a Markdown table with 10 rows corresponding to the Top 10 items in REVIEW.md; each row has `# | Item | Verdict (PASS / FAIL / N/A / UNKNOWN) | Evidence (file:line)`.
6. `## Issues` with exactly these subsections (write `None` if empty, never omit):
   - `### Critical`
   - `### Major`
   - `### Minor` (max 5)
   Each finding: `- **C1/M1/m1 — Title**`, `Location: file:line`, `Problem`, `Failure scenario`, `Suggested fix`. Separate findings introduced by this PR from `Pre-existing` ones.
7. `## Design / PROJECT_CHECKLIST alignment` — note deviations from topic design docs if identifiable (otherwise N/A) and checklist checks: state machine cancellation/reset, assertion uniqueness & negative control, fixture/temp cleanup, transient UI/screenshot same-run/coverage claims, other error/resource paths.
8. `## Checked without issues`
9. `## Not executed`

Hard rules:
- Every finding must cite `file:line`, a reproducible failure scenario, and a suggested fix. Mark guesses as `Inferred` and state the gap.
- Merge similar issues into one finding; do not label nitpicks as Critical/Major.
- Only review the provided diff and repository rules; never fabricate code you did not see.
- Do not modify code; this is a review-only report.
- Use a `deep` review mode when the diff touches auth/protocol/PTY/terminal/keyboard/state machines or exceeds 10 files / 500 lines; otherwise `standard`.

=== Repository review rules ===
{chr(10).join(docs)}

=== Changed files ===
{files_text}

=== Diff stats ===
{stat}

=== Diff (may be truncated above the cap) ===
{diff}
"""

    payload = {
        "model": model,
        "messages": [
            {
                "role": "system",
                "content": "You are a strict senior code reviewer. Base your review only on the provided diff and repository review rules, and output the structured English report.",
            },
            {"role": "user", "content": prompt},
        ],
        "temperature": 0.2,
        "max_tokens": 8192,
        "stream": False,
        # deepseek-flash defaults to thinking mode; disable it so the whole token budget
        # goes to the review report instead of reasoning_content (empty content otherwise).
        "thinking": {"type": "disabled"},
    }
    request = urllib.request.Request(
        f"{base}/chat/completions",
        data=json.dumps(payload).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "Authorization": f"Bearer {key}",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=240) as response:
            body = json.load(response)
    except urllib.error.HTTPError as err:
        detail = err.read().decode("utf-8", errors="ignore")[:1000]
        raise SystemExit(f"DeepSeek API failed: HTTP {err.code}: {detail}")
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as err:
        raise SystemExit(f"DeepSeek API request failed: {err}")

    try:
        content = body["choices"][0]["message"]["content"]
    except (KeyError, IndexError, TypeError):
        raise SystemExit(f"Unexpected DeepSeek response body: {json.dumps(body)[:1000]}")
    if not isinstance(content, str) or not content.strip():
        raise SystemExit("DeepSeek returned an empty review")
    pathlib.Path("review.md").write_text(content.strip(), encoding="utf-8")


if __name__ == "__main__":
    main()
