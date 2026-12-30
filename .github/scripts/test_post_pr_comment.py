import json
import os
import pathlib
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import post_pr_comment  # noqa: E402


def bot_comment_line(comment_id, head_sha="abc123", first_line=None, second_line="## 🤖 AI Code Review"):
    marker = first_line or post_pr_comment.marker_for(head_sha)
    return f"{comment_id}\t{marker}\t{second_line}\n"


class PostCommentTests(unittest.TestCase):
    def _run(self, fake_run, review_text="#" + " Review: ok\n"):
        old_cwd = os.getcwd()
        calls = []

        def wrapped(cmd, **kwargs):
            calls.append((cmd, kwargs))
            return fake_run(cmd, **kwargs)

        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                if review_text is not None:
                    pathlib.Path("review.md").write_text(review_text, encoding="utf-8")
                with mock.patch.object(
                    post_pr_comment.subprocess, "run", side_effect=wrapped
                ):
                    post_pr_comment.post_comment("owner/repo", "8", "abc123", work_dir=tmp)
                review_post = pathlib.Path("review-post.md").read_text(encoding="utf-8")
                payload_path = pathlib.Path("comment-payload.json")
                payload = (
                    json.loads(payload_path.read_text(encoding="utf-8"))
                    if payload_path.exists()
                    else None
                )
                return calls, review_post, payload
            finally:
                os.chdir(old_cwd)

    def test_updates_existing_bot_comment_in_place(self):
        def fake_run(cmd, **kwargs):
            if cmd[:2] == ["gh", "api"] and "--paginate" in cmd:
                stdout = (
                    bot_comment_line(41)
                    + bot_comment_line(42)
                    + bot_comment_line(99, "oldhead000000", None, "Other commit")
                    + bot_comment_line(98, "oldhead000000", "<!-- pr-review-bot -->")
                )
                return mock.Mock(returncode=0, stdout=stdout, stderr="")
            return mock.Mock(returncode=0, stdout="", stderr="")

        calls, body, payload = self._run(fake_run)
        self.assertIn(post_pr_comment.marker_for("abc123"), body)
        self.assertIn("_Commit: `abc123`_", body)
        self.assertIn("# Review: ok", body)
        self.assertEqual(payload, {"body": body})
        patch = calls[1][0]
        self.assertIn("--method", patch)
        self.assertIn("PATCH", patch)
        self.assertIn("repos/owner/repo/issues/comments/41", patch)
        self.assertIn("--input", patch)
        delete = calls[-1][0]
        self.assertIn("DELETE", delete)
        self.assertIn("repos/owner/repo/issues/comments/42", delete)
        lookup_jq = calls[0][0][calls[0][0].index("--jq") + 1]
        self.assertIn("github-actions[bot]", lookup_jq)
        self.assertIn("split", lookup_jq)

    def test_creates_comment_when_no_bot_comment_exists(self):
        def fake_run(cmd, **kwargs):
            if cmd[:2] == ["gh", "api"] and "--paginate" in cmd:
                return mock.Mock(returncode=0, stdout="", stderr="")
            return mock.Mock(returncode=0, stdout="", stderr="")

        calls, body, payload = self._run(fake_run)
        create = calls[-1][0]
        self.assertEqual(create[:3], ["gh", "pr", "comment"])
        self.assertIn("--body-file", create)
        self.assertIsNone(payload)
        self.assertIn("# Review: ok", body)

    def test_creates_new_comment_for_new_commit(self):
        def fake_run(cmd, **kwargs):
            if cmd[:2] == ["gh", "api"] and "--paginate" in cmd:
                stdout = bot_comment_line(77, "prevcommit000")
                return mock.Mock(returncode=0, stdout=stdout, stderr="")
            return mock.Mock(returncode=0, stdout="", stderr="")

        calls, body, payload = self._run(fake_run)
        create = calls[-1][0]
        self.assertEqual(create[:3], ["gh", "pr", "comment"])
        self.assertIsNone(payload)
        self.assertIn(post_pr_comment.marker_for("abc123"), body)

    def test_lookup_failure_exits_without_creating_duplicate(self):
        def fake_run(cmd, **kwargs):
            return mock.Mock(returncode=1, stdout="", stderr="rate limited")

        with self.assertRaises(SystemExit) as ctx:
            self._run(fake_run)
        self.assertIn("Failed to look up existing PR review comment", str(ctx.exception))

    def test_missing_review_file_posts_empty_diff_note(self):
        calls, body, payload = self._run(
            lambda cmd, **kwargs: (
                mock.Mock(returncode=0, stdout="", stderr="")
                if "--paginate" not in cmd
                else mock.Mock(returncode=0, stdout="", stderr="")
            ),
            review_text=None,
        )
        self.assertIn(post_pr_comment.EMPTY_DIFF_NOTE, body)

    def test_empty_review_file_posts_empty_diff_note(self):
        _, body, _ = self._run(
            lambda cmd, **kwargs: mock.Mock(returncode=0, stdout="", stderr=""),
            review_text="   \n",
        )
        self.assertIn(post_pr_comment.EMPTY_DIFF_NOTE, body)

    def test_diff_failure_posts_diff_note(self):
        _, body, _ = self._run(
            lambda cmd, **kwargs: mock.Mock(returncode=0, stdout="", stderr=""),
            review_text=None,
        )
        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                with mock.patch.object(
                    post_pr_comment.subprocess,
                    "run",
                    return_value=mock.Mock(returncode=0, stdout="", stderr=""),
                ):
                    post_pr_comment.post_comment(
                        "owner/repo", "8", "abc123", review_failed=True, diff_failed=True, work_dir=tmp
                    )
                body = pathlib.Path("review-post.md").read_text(encoding="utf-8")
                self.assertIn(post_pr_comment.DIFF_FAILED_NOTE, body)
                self.assertNotIn(post_pr_comment.REVIEW_FAILED_NOTE, body)
            finally:
                os.chdir(old_cwd)

    def test_diff_skipped_posts_neutral_skip_note(self):
        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                with mock.patch.object(
                    post_pr_comment.subprocess,
                    "run",
                    return_value=mock.Mock(returncode=0, stdout="", stderr=""),
                ):
                    post_pr_comment.post_comment(
                        "owner/repo", "8", "abc123", skipped=True, work_dir=tmp
                    )
                body = pathlib.Path("review-post.md").read_text(encoding="utf-8")
                self.assertIn(post_pr_comment.SKIPPED_NOTE, body)
                self.assertNotIn(post_pr_comment.DIFF_FAILED_NOTE, body)
            finally:
                os.chdir(old_cwd)

    def test_diff_failure_includes_reason_file(self):
        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                pathlib.Path("review-failure.txt").write_text(
                    "Unable to fetch base commit abc", encoding="utf-8"
                )
                with mock.patch.object(
                    post_pr_comment.subprocess,
                    "run",
                    return_value=mock.Mock(returncode=0, stdout="", stderr=""),
                ):
                    post_pr_comment.post_comment(
                        "owner/repo", "8", "abc123", review_failed=True, diff_failed=True, work_dir=tmp
                    )
                body = pathlib.Path("review-post.md").read_text(encoding="utf-8")
                self.assertIn(post_pr_comment.DIFF_FAILED_NOTE, body)
                self.assertIn("Unable to fetch base commit abc", body)
            finally:
                os.chdir(old_cwd)

    def test_failure_reason_is_escaped_and_single_line(self):
        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                pathlib.Path("custom-reason.txt").write_text(
                    "line1\nline2 `<script>` | pipe", encoding="utf-8"
                )
                with mock.patch.object(
                    post_pr_comment.subprocess,
                    "run",
                    return_value=mock.Mock(returncode=0, stdout="", stderr=""),
                ):
                    post_pr_comment.post_comment(
                        "owner/repo",
                        "8",
                        "abc123",
                        diff_failed=True,
                        failure_path="custom-reason.txt",
                        work_dir=tmp,
                    )
                body = pathlib.Path("review-post.md").read_text(encoding="utf-8")
                self.assertIn("line1 line2 '&lt;script&gt;' \\| pipe", body)
                self.assertNotIn("<script>", body)
            finally:
                os.chdir(old_cwd)

    def test_main_skips_posting_when_cancelled(self):
        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                env = {
                    "GITHUB_REPOSITORY": "owner/repo",
                    "PR_NUMBER": "8",
                    "HEAD_SHA": "abc123",
                    "DIFF_OUTCOME": "cancelled",
                }
                with (
                    mock.patch.dict(os.environ, env, clear=False),
                    mock.patch.object(post_pr_comment.subprocess, "run") as run,
                ):
                    post_pr_comment.main()
                run.assert_not_called()
            finally:
                os.chdir(old_cwd)

    def test_validation_failure_still_posts_warning_with_report(self):
        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                pathlib.Path("review.md").write_text("# Review: partial\n", encoding="utf-8")
                with mock.patch.object(
                    post_pr_comment.subprocess,
                    "run",
                    return_value=mock.Mock(returncode=0, stdout="", stderr=""),
                ):
                    post_pr_comment.post_comment(
                        "owner/repo", "8", "abc123", validation_failed=True, work_dir=tmp
                    )
                body = pathlib.Path("review-post.md").read_text(encoding="utf-8")
                self.assertIn(post_pr_comment.VALIDATION_WARNING, body)
                self.assertIn("# Review: partial", body)
            finally:
                os.chdir(old_cwd)

    def test_review_failure_keeps_reason_note(self):
        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                pathlib.Path("review.md").write_text("> **PR review failed:** fetch failed\n", encoding="utf-8")
                with mock.patch.object(
                    post_pr_comment.subprocess,
                    "run",
                    return_value=mock.Mock(returncode=0, stdout="", stderr=""),
                ):
                    post_pr_comment.post_comment(
                        "owner/repo", "8", "abc123", review_failed=True, work_dir=tmp
                    )
                body = pathlib.Path("review-post.md").read_text(encoding="utf-8")
                self.assertIn(post_pr_comment.REVIEW_FAILED_NOTE, body)
                self.assertNotIn("fetch failed", body)
            finally:
                os.chdir(old_cwd)

    def test_main_reads_env_and_posts(self):
        old_cwd = os.getcwd()
        captured = {}

        def fake_run(cmd, **kwargs):
            if cmd[:3] == ["gh", "pr", "comment"]:
                body_file = cmd[cmd.index("--body-file") + 1]
                captured["body"] = pathlib.Path(body_file).read_text(encoding="utf-8")
            return mock.Mock(returncode=0, stdout="", stderr="")

        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                env = {
                    "GITHUB_REPOSITORY": "owner/repo",
                    "PR_NUMBER": "8",
                    "HEAD_SHA": "abc123",
                    "DIFF_OUTCOME": "success",
                    "REVIEW_OUTCOME": "skipped",
                    "VALIDATION_OUTCOME": "skipped",
                    "EMPTY_DIFF": "true",
                }
                with (
                    mock.patch.dict(os.environ, env, clear=False),
                    mock.patch.object(post_pr_comment.subprocess, "run", side_effect=fake_run),
                ):
                    post_pr_comment.main()
                self.assertIn(post_pr_comment.EMPTY_DIFF_NOTE, captured["body"])
            finally:
                os.chdir(old_cwd)

    def test_review_failure_discards_partial_or_stale_report(self):
        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                pathlib.Path("review.md").write_text("# Review: stale report\n", encoding="utf-8")
                with mock.patch.object(
                    post_pr_comment.subprocess,
                    "run",
                    return_value=mock.Mock(returncode=0, stdout="", stderr=""),
                ):
                    post_pr_comment.post_comment(
                        "owner/repo", "8", "abc123", review_failed=True, work_dir=tmp
                    )
                body = pathlib.Path("review-post.md").read_text(encoding="utf-8")
                self.assertIn(post_pr_comment.REVIEW_FAILED_NOTE, body)
                self.assertNotIn("stale report", body)
            finally:
                os.chdir(old_cwd)

    def test_review_failure_posts_failure_note(self):
        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                with mock.patch.object(
                    post_pr_comment.subprocess,
                    "run",
                    return_value=mock.Mock(returncode=0, stdout="", stderr=""),
                ):
                    post_pr_comment.post_comment(
                        "owner/repo", "8", "abc123", review_failed=True, work_dir=tmp
                    )
                body = pathlib.Path("review-post.md").read_text(encoding="utf-8")
                self.assertIn(post_pr_comment.REVIEW_FAILED_NOTE, body)
            finally:
                os.chdir(old_cwd)

    def test_patch_failure_exits_loudly(self):
        def fake_run(cmd, **kwargs):
            if "--paginate" in cmd:
                return mock.Mock(returncode=0, stdout=bot_comment_line(42), stderr="")
            return mock.Mock(returncode=1, stdout="", stderr="forbidden")

        with self.assertRaises(SystemExit) as ctx:
            self._run(fake_run)
        self.assertIn("Failed to update PR review comment 42", str(ctx.exception))


class ResolveFlagsTests(unittest.TestCase):
    def test_review_failure_cancelled_and_diff_failure_matrix(self):
        cases = [
            (("success", "failure", "skipped", False), (False, True, False, False)),
            (("success", "cancelled", "skipped", False), (False, True, False, False)),
            (("failure", "skipped", "skipped", False), (False, True, True, False)),
            (("failure", "failure", "skipped", False), (False, True, True, False)),
            (("cancelled", "skipped", "skipped", False), (False, True, True, False)),
            (("skipped", "skipped", "skipped", False), (False, False, False, True)),
        ]
        for args, expected in cases:
            self.assertEqual(tuple(post_pr_comment.resolve_flags(*args)), expected, args)

    def test_empty_diff_and_validation_failure_matrix(self):
        cases = [
            (("success", "skipped", "skipped", True), (False, False, False, False)),
            (("success", "skipped", "skipped", False), (False, True, False, False)),
            (("success", "success", "failure", False), (True, False, False, False)),
            (("success", "success", "success", False), (False, False, False, False)),
            (("success", "skipped", "failure", False), (True, True, False, False)),
        ]
        for args, expected in cases:
            self.assertEqual(tuple(post_pr_comment.resolve_flags(*args)), expected, args)


if __name__ == "__main__":
    unittest.main()
