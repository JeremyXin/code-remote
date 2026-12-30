import os
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import resolve_review_base  # noqa: E402


class ResolveReviewBaseTests(unittest.TestCase):
    def test_latest_marker_sha_ignores_legacy_marker(self):
        text = (
            "10\t<!-- pr-review-bot:deepseek-review -->\n"
            "11\t<!-- pr-review-bot:deepseek-review:27c2b36de4af -->\n"
            "other line\n"
            "12\t<!-- pr-review-bot:deepseek-review:151057730eb4 -->\n"
        )
        self.assertEqual(resolve_review_base.latest_reviewed_sha(text), "151057730eb4")
        self.assertIsNone(resolve_review_base.latest_reviewed_sha("<!-- pr-review-bot -->\n"))

    def test_latest_marker_sha_skips_invalid_validation_comments(self):
        text = (
            "300\t<!-- pr-review-bot:deepseek-review:cccccccccccc -->\ttrue\n"
            "200\t<!-- pr-review-bot:deepseek-review:aaaaaaaaaaaa -->\tfalse\n"
        )
        self.assertEqual(resolve_review_base.latest_reviewed_sha(text), "aaaaaaaaaaaa")

    def test_latest_marker_sha_uses_highest_comment_id_not_api_order(self):
        text = (
            "200\t<!-- pr-review-bot:deepseek-review:aaaaaaaaaaaa -->\n"
            "100\t<!-- pr-review-bot:deepseek-review:bbbbbbbbbbbb -->\n"
        )
        self.assertEqual(resolve_review_base.latest_reviewed_sha(text), "aaaaaaaaaaaa")

    def test_choose_diff_base_incremental_when_previous_is_ancestor(self):
        base, mode = resolve_review_base.choose_diff_base(
            "base111",
            "head222",
            "prev333",
            resolve=lambda sha: "prev333full",
            ancestor=lambda a, b: True,
        )
        self.assertEqual((base, mode), ("prev333full", "incremental"))

    def test_choose_diff_base_falls_back_to_full_for_same_missing_or_non_ancestor(self):
        cases = [
            ("base111", "head222", None),
            ("base111", "head222", "head222"),
            ("base111", "head222", "missing"),
            ("base111", "head222", "prev333"),
        ]
        for idx, args in enumerate(cases):
            if idx == 2:
                resolve = lambda sha: None
                ancestor = lambda a, b: True
            elif idx == 3:
                resolve = lambda sha: "prev333full"
                ancestor = lambda a, b: False
            else:
                resolve = lambda sha: "prev333full"
                ancestor = lambda a, b: True
            self.assertEqual(
                resolve_review_base.choose_diff_base(*args, resolve=resolve, ancestor=ancestor),
                ("base111", "full"),
                args,
            )

    def test_main_writes_outputs(self):
        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                pathlib.Path("markers.txt").write_text(
                    "1\t<!-- pr-review-bot:deepseek-review:prev12345678 -->\n", encoding="utf-8"
                )
                import contextlib
                import io
                from unittest import mock

                buf = io.StringIO()
                with (
                    mock.patch.object(
                        resolve_review_base,
                        "choose_diff_base",
                        return_value=("resolvedbase", "incremental"),
                    ),
                    mock.patch.object(
                        sys,
                        "argv",
                        ["resolve_review_base.py", "base111", "head222", "markers.txt"],
                    ),
                    contextlib.redirect_stdout(buf),
                ):
                    resolve_review_base.main()
                self.assertIn("base_sha=resolvedbase", buf.getvalue())
                self.assertIn("mode=incremental", buf.getvalue())
            finally:
                os.chdir(old_cwd)


if __name__ == "__main__":
    unittest.main()
