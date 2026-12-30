import pathlib
import re
import subprocess
import sys

MARKER_RE = re.compile(r"<!--\s*pr-review-bot:deepseek-review:([0-9a-f]{7,40})\s*-->")


def latest_reviewed_sha(markers_text: str) -> str | None:
    best_key = (-1, -1)
    sha = None
    for index, line in enumerate(markers_text.splitlines()):
        parts = line.split("\t")
        if len(parts) >= 3 and parts[0].strip().isdigit():
            comment_id, content = int(parts[0].strip()), parts[1]
            if parts[2].strip().lower() == "true":
                continue
        elif len(parts) >= 2 and parts[0].strip().isdigit():
            comment_id, content = int(parts[0].strip()), parts[1]
        else:
            comment_id, content = -1, line
        match = MARKER_RE.search(content.strip())
        key = (comment_id, index)
        if match and key > best_key:
            best_key = key
            sha = match.group(1)
    return sha


def resolve_commit(sha: str) -> str | None:
    result = subprocess.run(
        ["git", "rev-parse", "--verify", f"{sha}^{{commit}}"],
        capture_output=True,
        text=True,
    )
    return result.stdout.strip() if result.returncode == 0 else None


def is_ancestor(ancestor: str, descendant: str) -> bool:
    result = subprocess.run(
        ["git", "merge-base", "--is-ancestor", ancestor, descendant],
        capture_output=True,
        text=True,
    )
    return result.returncode == 0


def choose_diff_base(
    base_sha: str,
    head_sha: str,
    previous_sha: str | None,
    resolve=resolve_commit,
    ancestor=is_ancestor,
) -> tuple[str, str]:
    if not previous_sha or previous_sha == head_sha:
        return base_sha, "full"
    full = resolve(previous_sha)
    if not full or full == head_sha or not ancestor(full, head_sha):
        return base_sha, "full"
    return full, "incremental"


def main() -> None:
    if len(sys.argv) < 4:
        raise SystemExit("Usage: resolve_review_base.py <base_sha> <head_sha> <markers_file>")
    base_sha, head_sha, markers_path = sys.argv[1:4]
    path = pathlib.Path(markers_path)
    markers_text = path.read_text(encoding="utf-8", errors="ignore") if path.exists() else ""
    previous_sha = latest_reviewed_sha(markers_text)
    diff_base, mode = choose_diff_base(base_sha, head_sha, previous_sha)
    print(f"base_sha={diff_base}")
    print(f"mode={mode}")
    print(f"previous_sha={previous_sha or ''}")


if __name__ == "__main__":
    main()
