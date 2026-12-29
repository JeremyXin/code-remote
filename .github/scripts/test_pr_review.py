import pathlib
import sys
import tempfile
import unittest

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


class PromptTests(unittest.TestCase):
    def test_doc_paths_include_language_references_by_surface(self):
        ios = pr_review.doc_paths_for(["ios/CodeRemote/AppModel.swift"])
        self.assertIn(".claude/skills/code-remote-review/references/swift.md", ios)
        host = pr_review.doc_paths_for(["host/src/server.ts"])
        self.assertIn(".claude/skills/code-remote-review/references/typescript.md", host)
        docs = pr_review.doc_paths_for(["docs/README.md"])
        self.assertNotIn(".claude/skills/code-remote-review/references/swift.md", docs)
        self.assertNotIn(".claude/skills/code-remote-review/references/typescript.md", docs)

    def test_build_prompt_embeds_metadata_template_rules_and_diff(self):
        meta = {"title": "feat: test", "head_sha": "abc123", "base_sha": "def456"}
        prompt = pr_review.build_prompt(
            meta=meta,
            template="# Review: <template-marker>",
            docs=["### REVIEW.md\nrule-marker"],
            files_text=".github/workflows/pr-review.yml\n",
            stat="1 file changed, 1 insertion(+)",
            diff="diff --git a/x b/x\n+added-line\n",
        )
        self.assertIn('"title": "feat: test"', prompt)
        self.assertIn("# Review: <template-marker>", prompt)
        self.assertIn("rule-marker", prompt)
        self.assertIn(".github/workflows/pr-review.yml", prompt)
        self.assertIn("+added-line", prompt)
        self.assertIn("Follow the repository review rules", prompt)

    def test_read_optional_missing_and_truncation(self):
        self.assertEqual(pr_review.read_optional("does-not-exist.txt"), "")
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "sample.txt"
            path.write_text("abcdef", encoding="utf-8")
            self.assertEqual(pr_review.read_optional(str(path), limit=3), "abc")


if __name__ == "__main__":
    unittest.main()
