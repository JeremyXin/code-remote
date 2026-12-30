import contextlib
import json
import os
import pathlib
import subprocess
import sys
import tempfile
from typing import NamedTuple

REVIEW_HEADER = "## 🤖 AI Code Review"
EMPTY_DIFF_NOTE = "No code changes to review in this PR (empty diff)."
DIFF_FAILED_NOTE = "**AI review skipped:** the PR diff could not be generated; see the workflow run logs."
SKIPPED_NOTE = "**AI review skipped:** the review steps did not run; see the workflow run logs."
REVIEW_FAILED_NOTE = (
    "**AI review failed:** the DeepSeek request did not complete; see the workflow run logs."
)
VALIDATION_WARNING = (
    "> ⚠️ **AI review validation failed:** the report below did not pass "
    "`validate-review-report.mjs`; treat it as unverified and check the workflow run."
)


def format_reason(reason: str) -> str:
    text = " ".join(reason.split())
    text = text.replace("`", "'").replace("<", "&lt;").replace(">", "&gt;").replace("|", "\\|")
    return text


def marker_for(head_sha: str) -> str:
    return f"<!-- pr-review-bot:deepseek-review:{head_sha[:12]} -->"


def build_comment(review: str, head_sha: str) -> str:
    return f"{marker_for(head_sha)}\n{REVIEW_HEADER}\n\n_Commit: `{head_sha}`_\n\n{review}\n"


def lookup_comment_ids(repo: str, pr_number: str, head_sha: str) -> list[str]:
    jq = (
        '.[] | select(.user.login == "github-actions[bot]") | '
        '"\\(.id)\\t\\(.body | split("\\n")[0])\\t\\(.body | split("\\n")[1])"'
    )
    result = subprocess.run(
        [
            "gh",
            "api",
            f"repos/{repo}/issues/{pr_number}/comments",
            "--paginate",
            "--jq",
            jq,
        ],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        raise SystemExit(
            f"Failed to look up existing PR review comment: {result.stderr.strip()}"
        )
    ids = []
    for line in result.stdout.splitlines():
        parts = line.split("\t")
        if len(parts) != 3:
            continue
        comment_id, first_line, second_line = (p.strip() for p in parts)
        if first_line == marker_for(head_sha) and second_line == REVIEW_HEADER:
            ids.append(comment_id)
    return ids


class ReviewFlags(NamedTuple):
    validation_failed: bool
    review_failed: bool
    diff_failed: bool
    skipped: bool


def resolve_flags(
    diff_outcome: str,
    review_outcome: str,
    validation_outcome: str,
    empty_diff: bool = False,
) -> ReviewFlags:
    diff_failed = diff_outcome in ("failure", "cancelled")
    review_skipped_with_diff = (
        diff_outcome == "success" and review_outcome == "skipped" and not empty_diff
    )
    review_failed = (
        review_outcome in ("failure", "cancelled") or diff_failed or review_skipped_with_diff
    )
    skipped = diff_outcome == "skipped"
    return ReviewFlags(validation_outcome == "failure", review_failed, diff_failed, skipped)


def post_comment(
    repo: str,
    pr_number: str,
    head_sha: str,
    review_path: str = "review.md",
    validation_failed: bool = False,
    review_failed: bool = False,
    diff_failed: bool = False,
    skipped: bool = False,
    failure_path: str = "review-failure.txt",
    work_dir: str | None = None,
) -> None:
    review_file = pathlib.Path(review_path)
    review = review_file.read_text(encoding="utf-8") if review_file.exists() else ""
    reason_file = pathlib.Path(failure_path)
    reason = reason_file.read_text(encoding="utf-8").strip() if reason_file.exists() else ""
    reason_line = f"> {format_reason(reason)}" if reason else ""
    if diff_failed:
        review = DIFF_FAILED_NOTE + (f"\n\n{reason_line}" if reason_line else "")
    elif skipped:
        if not review.strip():
            review = SKIPPED_NOTE
    elif review_failed:
        review = REVIEW_FAILED_NOTE + (f"\n\n{reason_line}" if reason_line else "")
    elif not review.strip():
        review = EMPTY_DIFF_NOTE
    if validation_failed:
        review = f"{VALIDATION_WARNING}\n\n{review}"
    body = build_comment(review, head_sha)
    with contextlib.ExitStack() as stack:
        out_dir = (
            pathlib.Path(work_dir)
            if work_dir
            else pathlib.Path(stack.enter_context(tempfile.TemporaryDirectory()))
        )
        post_path = out_dir / "review-post.md"
        payload_path = out_dir / "comment-payload.json"
        post_path.write_text(body, encoding="utf-8")
        comment_ids = lookup_comment_ids(repo, pr_number, head_sha)
        if comment_ids:
            comment_id = comment_ids[0]
            payload_path.write_text(
                json.dumps({"body": body}, ensure_ascii=False), encoding="utf-8"
            )
            result = subprocess.run(
                [
                    "gh",
                    "api",
                    "--method",
                    "PATCH",
                    f"repos/{repo}/issues/comments/{comment_id}",
                    "--input",
                    str(payload_path),
                ],
                capture_output=True,
                text=True,
            )
            if result.returncode != 0:
                raise SystemExit(
                    f"Failed to update PR review comment {comment_id}: {result.stderr.strip()}"
                )
            for duplicate_id in comment_ids[1:]:
                result = subprocess.run(
                    [
                        "gh",
                        "api",
                        "--method",
                        "DELETE",
                        f"repos/{repo}/issues/comments/{duplicate_id}",
                    ],
                    capture_output=True,
                    text=True,
                )
                if result.returncode != 0:
                    print(
                        f"Warning: failed to delete duplicate PR review comment {duplicate_id}: {result.stderr.strip()}",
                        file=sys.stderr,
                    )
        else:
            result = subprocess.run(
                ["gh", "pr", "comment", str(pr_number), "--body-file", str(post_path)],
                capture_output=True,
                text=True,
            )
            if result.returncode != 0:
                raise SystemExit(
                    f"Failed to create PR review comment: {result.stderr.strip()}"
                )


def main() -> None:
    repo = os.environ.get("GITHUB_REPOSITORY", "")
    pr_number = os.environ.get("PR_NUMBER", "")
    head_sha = os.environ.get("HEAD_SHA", "")
    if not repo or not pr_number:
        raise SystemExit("GITHUB_REPOSITORY and PR_NUMBER are required")
    if os.environ.get("DIFF_OUTCOME") == "cancelled" or os.environ.get("REVIEW_OUTCOME") == "cancelled":
        print("Skipping PR review comment: workflow run was cancelled.")
        return
    flags = resolve_flags(
        os.environ.get("DIFF_OUTCOME", "success"),
        os.environ.get("REVIEW_OUTCOME", "success"),
        os.environ.get("VALIDATION_OUTCOME", "success"),
        os.environ.get("EMPTY_DIFF") == "true",
    )
    validation_failed, review_failed, diff_failed, skipped = flags
    post_comment(
        repo,
        pr_number,
        head_sha,
        validation_failed=validation_failed,
        review_failed=review_failed,
        diff_failed=diff_failed,
        skipped=skipped,
        failure_path=os.environ.get("REVIEW_FAILURE_PATH", "review-failure.txt"),
    )


if __name__ == "__main__":
    main()
