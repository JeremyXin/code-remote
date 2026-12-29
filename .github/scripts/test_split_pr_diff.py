import pathlib
import sys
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

    def test_empty_input(self):
        kept, skipped = split_pr_diff.split_diff("", cap=100)
        self.assertEqual(kept, "")
        self.assertEqual(skipped, [])


if __name__ == "__main__":
    unittest.main()
