"""Offline batch contract. The source and patches in these tests are synthetic."""

import importlib.util
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


worker_path = os.environ.get("PERSONNEL_DEV_TEST_WORKER")
if worker_path is None:
    worker_path = Path(__file__).resolve().parents[2] / "modules/server/misc/personnel-dev/worker.py"
SPEC = importlib.util.spec_from_file_location("personnel_dev_worker", worker_path)
worker = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(worker)
REVISION = "ab" * 20


class BatchTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.source = self.root / "source"
        self.scratch = self.root / "scratch"
        self.scratch.mkdir()
        self.config = {"revision": REVISION, "source": str(self.source),
                       "scratch": str(self.scratch), "git": shutil.which("git")}
        for name in worker.FILES:
            path = self.source / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("before\naaaa\n")
        self.edits = [{"path": name, "old": "before", "new": "after"} for name in worker.FILES]

    def test_batch_one_patch_and_test(self):
        def check_tree(config, tree):
            for name in worker.FILES:
                self.assertEqual("after\naaaa\n", (tree / name).read_text())
            return "passed"
        with patch.object(worker, "test", side_effect=check_tree) as test:
            result = worker.handle(self.config, {"revision": REVISION, "edits": self.edits})
        test.assert_called_once()
        self.assertEqual("passed", result["status"])
        self.assertEqual(3, result["diff"].count("diff --git "))
        subprocess.run(["git", "apply", "--check", "-"], cwd=self.source,
                       input=result["diff"], text=True, check=True)
        self.assertEqual([], list(self.scratch.iterdir()))

    def test_flat_and_single_edit_have_identical_result(self):
        with patch.object(worker, "test", return_value="failed") as test:
            flat = worker.handle(self.config, {"revision": REVISION, **self.edits[0]})
            batch = worker.handle(self.config, {"revision": REVISION, "edits": self.edits[:1]})
        self.assertEqual(2, test.call_count)
        self.assertEqual("failed", flat["status"])
        self.assertEqual(flat["diff"], batch["diff"])

    def test_invalid_shapes_never_reach_test(self):
        first = self.edits[0]
        bad = [
            {"revision": "cc" * 20, "edits": self.edits}, {"revision": REVISION},
            {"revision": REVISION, "edits": self.edits, **first},
        ]
        for edits in (None, {}, [], self.edits + [first], [first, first], [None],
                      [{**first, "path": []}], [{**first, "path": "../source/pipe.py"}],
                      [{**first, "old": ""}], [{**first, "new": "before"}],
                      [{**first, "old": "\0"}], [{**first, "new": "x" * 4097}],
                      [{**first, "extra": True}]):
            bad.append({"revision": REVISION, "edits": edits})
        with patch.object(worker, "test") as test:
            for request in bad:
                with self.subTest(request=repr(request)[:80]), self.assertRaises(worker.InvalidEdit):
                    worker.handle(self.config, request)
            test.assert_not_called()
        self.assertEqual([], list(self.scratch.iterdir()))

    def test_missing_or_ambiguous_second_edit_aborts_whole_batch(self):
        for old in ("missing", "aaa"):
            edits = [self.edits[0], {**self.edits[1], "old": old}]
            with patch.object(worker, "test") as test, self.assertRaises(worker.InvalidEdit):
                worker.handle(self.config, {"revision": REVISION, "edits": edits})
            test.assert_not_called()
            self.assertEqual("before\naaaa\n", (self.source / worker.FILES[0]).read_text())
            self.assertEqual([], list(self.scratch.iterdir()))

    def test_aggregate_patch_limit(self):
        for name in worker.FILES:
            (self.source / name).write_text("x" * 3000 + "\n")
        edits = [{"path": name, "old": "x" * 3000, "new": "y" * 3000} for name in worker.FILES]
        with patch.object(worker, "test") as test, self.assertRaises(worker.InvalidEdit):
            worker.handle(self.config, {"revision": REVISION, "edits": edits})
        test.assert_not_called()


if __name__ == "__main__":
    unittest.main()
