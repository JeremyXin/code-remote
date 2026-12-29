import json
import os
import pathlib
import subprocess

MARKER = "<!-- pr-review-bot -->"
EMPTY_DIFF_NOTE = "No code changes to review in this PR (empty diff)."
REVIEW_FAILED_NOTE = (
    "**AI review failed:** the DeepSeek request did not complete; see the workflow run logs."
)
VALIDATION_WARNING = (
    "> ⚠️ **AI review validation failed:** the report below did not pass "
    "`validate-review-report.mjs`; treat it as unverified and check the workflow run."
)


def build_comment(review: str, head_sha: str) -> str:
    return f"{MARKER}\n## 🤖 AI Code Review\n\n_Commit: `{head_sha}`_\n\n{review}\n"


def lookup_comment_id(repo: str, pr_number: str) -> str:
    jq = (
        '.[] | select(.user.login == "github-actions[bot]" '
        'and (.body | startswith("<!-- pr-review-bot -->"))) | .id'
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
    ids = [line.strip() for line in result.stdout.splitlines() if line.strip()]
    return ids[-1] if ids else ""


def post_comment(
    repo: str,
    pr_number: str,
    head_sha: str,
    review_path: str = "review.md",
    validation_failed: bool = False,
    review_failed: bool = False,
) -> None:
    review_file = pathlib.Path(review_path)
    review = review_file.read_text(encoding="utf-8") if review_file.exists() else ""
    if not review.strip():
        review = REVIEW_FAILED_NOTE if review_failed else EMPTY_DIFF_NOTE
    if validation_failed:
        review = f"{VALIDATION_WARNING}\n\n{review}"
    body = build_comment(review, head_sha)
    pathlib.Path("review-post.md").write_text(body, encoding="utf-8")
    comment_id = lookup_comment_id(repo, pr_number)
    if comment_id:
        pathlib.Path("comment-payload.json").write_text(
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
                "comment-payload.json",
            ],
            capture_output=True,
            text=True,
        )
        if result.returncode != 0:
            raise SystemExit(
                f"Failed to update PR review comment {comment_id}: {result.stderr.strip()}"
            )
    else:
        result = subprocess.run(
            ["gh", "pr", "comment", str(pr_number), "--body-file", "review-post.md"],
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
    post_comment(
        repo,
        pr_number,
        head_sha,
        validation_failed=os.environ.get("VALIDATION_OUTCOME") == "failure",
        review_failed=os.environ.get("REVIEW_OUTCOME") == "failure",
    )


if __name__ == "__main__":
    main()
