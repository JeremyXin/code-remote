import json
import os
import pathlib
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import post_pr_comment  # noqa: E402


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
                return mock.Mock(returncode=0, stdout="41\n42\n", stderr="")
            return mock.Mock(returncode=0, stdout="", stderr="")

        calls, body, payload = self._run(fake_run)
        self.assertIn("<!-- pr-review-bot -->", body)
        self.assertIn("_Commit: `abc123`_", body)
        self.assertIn("# Review: ok", body)
        self.assertEqual(payload, {"body": body})
        patch = calls[-1][0]
        self.assertIn("--method", patch)
        self.assertIn("PATCH", patch)
        self.assertIn("repos/owner/repo/issues/comments/42", patch)
        self.assertIn("--input", patch)
        lookup_jq = calls[0][0][calls[0][0].index("--jq") + 1]
        self.assertIn("github-actions[bot]", lookup_jq)
        self.assertIn("startswith", lookup_jq)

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
                return mock.Mock(returncode=0, stdout="42\n", stderr="")
            return mock.Mock(returncode=1, stdout="", stderr="forbidden")

        with self.assertRaises(SystemExit) as ctx:
            self._run(fake_run)
        self.assertIn("Failed to update PR review comment 42", str(ctx.exception))


class ResolveFlagsTests(unittest.TestCase):
    def test_review_failure_and_cancelled_and_diff_failure(self):
        self.assertEqual(
            post_pr_comment.resolve_flags("success", "failure", "skipped", False),
            (False, True),
        )
        self.assertEqual(
            post_pr_comment.resolve_flags("success", "cancelled", "skipped", False),
            (False, True),
        )
        self.assertEqual(
            post_pr_comment.resolve_flags("failure", "skipped", "skipped", False),
            (False, True),
        )

    def test_empty_diff_and_normal_validation_failure(self):
        self.assertEqual(
            post_pr_comment.resolve_flags("success", "skipped", "skipped", True),
            (False, False),
        )
        self.assertEqual(
            post_pr_comment.resolve_flags("success", "success", "failure", False),
            (True, False),
        )


if __name__ == "__main__":
    unittest.main()
