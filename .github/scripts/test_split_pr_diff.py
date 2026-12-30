import os
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import split_pr_diff  # noqa: E402


class SplitDiffTests(unittest.TestCase):
    def test_keeps_all_chunks_when_under_cap(self):
        raw = "diff --git a/a.ts b/a.ts\n+one\n" + "diff --git a/b.ts b/b.ts\n+two\n"
        kept, skipped = split_pr_diff.split_diff(raw, cap=1000)
        self.assertEqual(skipped, [])
        self.assertIn("a/a.ts", kept)
        self.assertIn("b/b.ts", kept)

    def test_skips_whole_files_over_cap_and_lists_paths(self):
        raw = "diff --git a/a.ts b/a.ts\n+small\n" + "diff --git a/big.ts b/big.ts\n+" + "x" * 200 + "\n"
        kept, skipped = split_pr_diff.split_diff(raw, cap=80)
        self.assertIn("a/a.ts", kept)
        self.assertNotIn("big.ts", kept)
        self.assertEqual(skipped, ["big.ts"])

    def test_extracts_path_fallback_for_quoted_and_deleted_files(self):
        quoted = (
            "diff --git \"a/dir/with space.ts\" \"b/dir/with space.ts\"\n"
            "--- \"a/dir/with space.ts\"\n"
            "+++ \"b/dir/with space.ts\"\n+small\n"
        )
        deleted = "diff --git a/old.ts b/old.ts\ndeleted file mode 100644\n--- a/old.ts\n+++ /dev/null\n-x\n"
        kept, skipped = split_pr_diff.split_diff(quoted + deleted, cap=1)
        self.assertEqual(kept, "")
        self.assertEqual(skipped, ["old.ts", "dir/with space.ts"])

    def test_single_oversized_file_keeps_empty_diff_but_lists_path(self):
        raw = "diff --git a/huge.ts b/huge.ts\n+" + "x" * 200 + "\n"
        kept, skipped = split_pr_diff.split_diff(raw, cap=50)
        self.assertEqual(kept, "")
        self.assertEqual(skipped, ["huge.ts"])

    def test_exact_cap_boundary_is_kept(self):
        chunk = "diff --git a/a.ts b/a.ts\n+one\n"
        kept, skipped = split_pr_diff.split_diff(chunk, cap=len(chunk.encode("utf-8")))
        self.assertEqual(kept, chunk)
        self.assertEqual(skipped, [])

    def test_prioritizes_code_and_excludes_acceptance_artifacts(self):
        raw = (
            "diff --git a/docs/acceptance/screenshots/a.png b/docs/acceptance/screenshots/a.png\n"
            "Binary files a/x and b/x differ\n"
            "diff --git a/docs/plans/t/test/acceptance/report.html b/docs/plans/t/test/acceptance/report.html\n"
            "+" + "r" * 300 + "\n"
            "diff --git a/docs/plans/t/design/prototype.html b/docs/plans/t/design/prototype.html\n"
            "+" + "p" * 200 + "\n"
            "diff --git a/docs/notes.md b/docs/notes.md\n+doc\n"
            "diff --git a/ios/CodeRemote/AttentionCenter.swift b/ios/CodeRemote/AttentionCenter.swift\n"
            "+code\n"
        )
        kept, skipped, excluded = split_pr_diff.split_diff_details(raw, cap=100)
        self.assertIn("AttentionCenter.swift", kept)
        self.assertNotIn("prototype.html", kept)
        self.assertNotIn("report.html", kept)
        self.assertEqual(skipped, ["docs/notes.md"])
        self.assertEqual(len(excluded), 3)

    def test_empty_input(self):
        kept, skipped = split_pr_diff.split_diff("", cap=100)
        self.assertEqual(kept, "")
        self.assertEqual(skipped, [])

    def test_main_writes_capped_diff_and_unreviewed_manifest(self):
        old_cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            os.chdir(tmp)
            try:
                pathlib.Path("pr.diff").write_text(
                    "diff --git a/a.ts b/a.ts\n+one\n", encoding="utf-8"
                )
                split_pr_diff.main()
                self.assertIn(
                    "a/a.ts", pathlib.Path("pr.diff.capped").read_text(encoding="utf-8")
                )
                self.assertEqual(
                    pathlib.Path("pr-unreviewed.txt").read_text(encoding="utf-8"), ""
                )
            finally:
                os.chdir(old_cwd)


if __name__ == "__main__":
    unittest.main()
