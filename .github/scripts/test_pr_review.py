import io
import json
import os
import pathlib
import sys
import tempfile
import unittest
import urllib.error
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import pr_review  # noqa: E402


class ParseReviewResponseTests(unittest.TestCase):
    def test_returns_trimmed_content(self):
        body = {"choices": [{"message": {"content": "  # Review: ok \n", "reasoning_content": "x"}}]}
        self.assertEqual(pr_review.parse_review_response(body), "# Review: ok")

    def test_rejects_empty_content(self):
        with self.assertRaises(SystemExit) as ctx:
            pr_review.parse_review_response({"choices": [{"message": {"content": "   "}}]})
        self.assertIn("empty review", str(ctx.exception))

    def test_rejects_reasoning_only_response(self):
        with self.assertRaises(SystemExit):
            pr_review.parse_review_response({"choices": [{"message": {"reasoning_content": "thinking"}}]})

    def test_rejects_missing_choices(self):
        with self.assertRaises(SystemExit) as ctx:
            pr_review.parse_review_response({"error": {"message": "bad model"}})
        self.assertIn("Unexpected DeepSeek response body", str(ctx.exception))

    def test_rejects_length_truncated_response(self):
        body = {
            "choices": [
                {"finish_reason": "length", "message": {"content": "# Review: partial"}}
            ]
        }
        with self.assertRaises(SystemExit) as ctx:
            pr_review.parse_review_response(body)
        self.assertIn("truncated", str(ctx.exception))


class PromptTests(unittest.TestCase):
    def test_doc_paths_include_language_references_by_surface(self):
        ios = pr_review.doc_paths_for(["ios/CodeRemote/AppModel.swift"])
        self.assertIn(".claude/skills/code-remote-review/references/swift.md", ios)
        host = pr_review.doc_paths_for(["host/src/server.ts"])
        self.assertIn(".claude/skills/code-remote-review/references/typescript.md", host)
        docs = pr_review.doc_paths_for(["docs/README.md"])
        self.assertNotIn(".claude/skills/code-remote-review/references/swift.md", docs)
        self.assertNotIn(".claude/skills/code-remote-review/references/typescript.md", docs)
        markdown = pr_review.doc_paths_for([".claude/skills/code-remote-review/SKILL.md"])
        self.assertNotIn(".claude/skills/code-remote-review/references/typescript.md", markdown)
        script = pr_review.doc_paths_for([".claude/skills/code-remote-review/scripts/foo.mjs"])
        self.assertIn(".claude/skills/code-remote-review/references/typescript.md", script)
        python = pr_review.doc_paths_for([".github/scripts/pr_review.py"])
        self.assertIn(".claude/skills/code-remote-review/references/python.md", python)
        self.assertNotIn(".claude/skills/code-remote-review/references/typescript.md", python)

    def test_build_prompt_embeds_metadata_template_rules_and_diff(self):
        meta = {"title": "feat: test", "head_sha": "abc123", "base_sha": "def456"}
        prompt = pr_review.build_prompt(
            meta=meta,
            template="# Review: <template-marker>",
            docs=["### REVIEW.md\nrule-marker"],
            files_text=".github/workflows/pr-review.yml\n",
            stat="1 file changed, 1 insertion(+)",
            diff="diff --git a/x b/x\n+added-line\n",
            unreviewed="big-file.ts",
            excluded="3 non-reviewable artifact files",
        )
        self.assertIn('"title": "feat: test"', prompt)
        self.assertIn("# Review: <template-marker>", prompt)
        self.assertIn("rule-marker", prompt)
        self.assertIn(".github/workflows/pr-review.yml", prompt)
        self.assertIn("+added-line", prompt)
        self.assertIn("Follow the repository review rules", prompt)
        self.assertIn("big-file.ts", prompt)
        self.assertIn("NOT included in the diff", prompt)
        self.assertIn("3 non-reviewable artifact files", prompt)
        self.assertIn("do not claim they were reviewed", prompt)
        self.assertIn("UNTRUSTED DATA", prompt)
        self.assertIn("<untrusted_pr_metadata>", prompt)
        self.assertIn("<untrusted_diff>", prompt)
        self.assertIn("Incremental review", prompt)
        self.assertLess(prompt.index("<untrusted_pr_metadata>"), prompt.index('"title": "feat: test"'))

    def test_load_docs_marks_omitted_docs_with_unknown_instruction(self):
        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                pathlib.Path("REVIEW.md").write_text("r" * 60, encoding="utf-8")
                pathlib.Path("PROJECT_CHECKLIST.md").write_text("p" * 60, encoding="utf-8")
                pathlib.Path("CLAUDE.md").write_text("c" * 60, encoding="utf-8")
                docs = pr_review.load_docs(["host/a.ts"], budget=400)
                joined = "\n".join(docs)
                self.assertIn("omitted due to budget", joined)
                self.assertIn("CLAUDE.md", joined)
                self.assertIn("mark dependent checklist items unknown", joined.lower())
                self.assertLessEqual(sum(len(d.encode("utf-8")) for d in docs), 400)
            finally:
                os.chdir(old_cwd)

    def test_load_docs_counts_utf8_bytes(self):
        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                pathlib.Path("REVIEW.md").write_text("汉" * 50, encoding="utf-8")
                docs = pr_review.load_docs(["host/a.ts"], budget=400)
                joined = "\n".join(docs)
                self.assertLessEqual(sum(len(d.encode("utf-8")) for d in docs), 400)
                self.assertIn("omitted due to budget", joined)
            finally:
                os.chdir(old_cwd)

    def test_read_required_rejects_missing_file(self):
        with self.assertRaises(SystemExit) as ctx:
            pr_review.read_required("does-not-exist.txt")
        self.assertIn("Missing does-not-exist.txt", str(ctx.exception))

    def test_read_optional_missing_and_truncation(self):
        self.assertEqual(pr_review.read_optional("does-not-exist.txt"), "")
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "sample.txt"
            path.write_text("x" * 100, encoding="utf-8")
            truncated = pr_review.read_optional(str(path), limit=40)
            self.assertTrue(truncated.endswith("[truncated at 40 bytes]"))
            self.assertLessEqual(len(truncated.encode("utf-8")), 40)
            self.assertEqual(pr_review.read_optional(str(path), limit=5), "")


class MainTests(unittest.TestCase):
    def test_main_builds_payload_and_writes_review(self):
        captured = {}

        class FakeResponse:
            def __init__(self, payload):
                self._payload = payload

            def read(self, *args):
                return self._payload

            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

        def fake_urlopen(request, timeout=0):
            captured["url"] = request.full_url
            captured["payload"] = json.loads(request.data.decode("utf-8"))
            captured["headers"] = dict(request.header_items())
            body = {"choices": [{"message": {"content": " # Review: ok\n"}}]}
            return FakeResponse(json.dumps(body).encode("utf-8"))

        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                pathlib.Path("pr.diff.capped").write_text("diff --git a/x b/x\n+added\n", encoding="utf-8")
                pathlib.Path("pr-stat.txt").write_text("1 file changed", encoding="utf-8")
                pathlib.Path("pr-files.txt").write_text("x.py\n", encoding="utf-8")
                pathlib.Path("pr-unreviewed.txt").write_text("big.ts\n", encoding="utf-8")
                pathlib.Path("REVIEW.md").write_text("review-rule-marker", encoding="utf-8")
                env = {
                    "DEEPSEEK_API_KEY": "test-key",
                    "DEEPSEEK_BASE_URL": "https://api.example.test",
                    "DEEPSEEK_MODEL": "deepseek-flash",
                    "PR_BODY": "a" * 4100 + "TAIL_MARKER",
                    "BASE_SHA": "event-base",
                    "REVIEW_BASE_SHA": "incremental-base",
                    "REVIEW_MODE": "incremental",
                }
                with (
                    mock.patch.dict(os.environ, env, clear=False),
                    mock.patch.object(pr_review, "_urlopen", side_effect=fake_urlopen),
                ):
                    pr_review.main()
                self.assertEqual(captured["url"], "https://api.example.test/chat/completions")
                self.assertEqual(captured["payload"]["model"], "deepseek-flash")
                self.assertEqual(captured["payload"]["thinking"], {"type": "disabled"})
                self.assertEqual(captured["payload"]["max_tokens"], 16384)
                self.assertIn("Bearer test-key", captured["headers"].values())
                self.assertEqual(captured["headers"].get("User-agent"), "code-remote-pr-review/1.0")
                prompt = captured["payload"]["messages"][1]["content"]
                self.assertIn("a" * 4000, prompt)
                self.assertNotIn("TAIL_MARKER", prompt)
                self.assertIn("review-rule-marker", prompt)
                self.assertIn('"base_sha": "incremental-base"', prompt)
                self.assertIn('"review_mode": "incremental"', prompt)
                self.assertNotIn('"base_sha": "event-base"', prompt)
                self.assertEqual(pathlib.Path("review.md").read_text(encoding="utf-8"), "# Review: ok")
            finally:
                os.chdir(old_cwd)

    def _run_main_with_error(self, error):
        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                pathlib.Path("pr.diff.capped").write_text("diff --git a/x b/x\n+added\n", encoding="utf-8")
                pathlib.Path("pr-stat.txt").write_text("1 file changed", encoding="utf-8")
                pathlib.Path("pr-files.txt").write_text("x.py\n", encoding="utf-8")
                env = {
                    "DEEPSEEK_API_KEY": "test-key",
                    "DEEPSEEK_BASE_URL": "https://api.example.test",
                    "DEEPSEEK_MODEL": "deepseek-flash",
                }
                with (
                    mock.patch.dict(os.environ, env, clear=False),
                    mock.patch.object(pr_review, "_urlopen", side_effect=error),
                ):
                    pr_review.main()
            finally:
                os.chdir(old_cwd)

    def test_main_reports_http_error_body(self):
        error = urllib.error.HTTPError(
            "https://api.example.test/chat/completions",
            500,
            "Server Error",
            {},
            io.BytesIO(b"upstream boom"),
        )
        with self.assertRaises(SystemExit) as ctx:
            self._run_main_with_error(error)
        self.assertIn("HTTP 500: upstream boom", str(ctx.exception))

    def test_main_reports_network_error(self):
        with self.assertRaises(SystemExit) as ctx:
            self._run_main_with_error(urllib.error.URLError("network down"))
        self.assertIn("DeepSeek API request failed", str(ctx.exception))


if __name__ == "__main__":
    unittest.main()
