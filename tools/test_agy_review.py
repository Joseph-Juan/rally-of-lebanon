"""Offline checks for the delegation guard. No credentials or live calls."""
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import agy_review as agy


def quota(weekly=0.9, short=0.7):
    profiles = [
        {"name": "Other", "buckets": [{"id": "3p-weekly", "remaining_fraction": 0.0}]},
        {"name": "Gemini Models", "buckets": [
            {"id": "gemini-5h", "remaining_fraction": short},
            {"id": "gemini-weekly", "remaining_fraction": weekly},
        ]},
    ]
    return {"status": "SUCCESS", "command": {"name": "usage", "data": {"groups": profiles}}}


class ReviewTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        self.log = self.folder / "usage.jsonl"
        self.cfg = self.folder / "settings.json"
        self.cfg.write_text('{"useG1Credits":false, "agentMode":""}')
        settings = patch.multiple(agy, LOG=self.log, SETTINGS=self.cfg)
        settings.start()
        self.addCleanup(settings.stop)

    def run_review(self):
        agy.review("agy", self.folder, "gemini-test", "private test input")

    def test_no_prompt_for_unknown_or_low_limits(self):
        for invalid in (quota(short=0.2), quota(weekly=0.01), quota(weekly=None),
                        quota(short=1.1), {}, {"status": "ERROR"}):
            with self.subTest(invalid=invalid), patch.object(agy, "cli", return_value=invalid) as run:
                with self.assertRaises((ValueError, RuntimeError)):
                    self.run_review()
                self.assertEqual(run.call_count, 1)
        self.assertFalse(self.log.exists())

    def test_no_credit_fallback(self):
        self.cfg.write_text('{"useG1Credits":true,"agentMode":""}')
        with patch.object(agy, "cli", return_value=quota()) as run:
            with self.assertRaises(RuntimeError):
                self.run_review()
            self.assertEqual(run.call_count, 1)

    def test_usage_only(self):
        with patch.object(agy, "cli", return_value=quota()) as run:
            agy.review("agy", self.folder, None, "")
            run.assert_called_once_with("agy", self.folder, "usage", "--json")
        self.assertFalse(self.log.exists())

    def test_review(self):
        response = {"status": "SUCCESS", "response": "private test output",
                    "usage": {"input_tokens": 24, "output_tokens": 10}}
        with patch.object(agy, "cli", side_effect=[quota(), response, quota(short=0.6)]) as run:
            self.run_review()
            self.assertEqual(run.call_count, 3)
            self.assertIn("plan", run.call_args_list[1].args)
            args = run.call_args_list[1].args
            self.assertIn("private test input", args[args.index("--print") + 1])
        entry = json.loads(self.log.read_text())
        self.assertEqual(entry["status"], "complete")
        self.assertEqual(entry["after"]["gemini-5h"], 0.6)
        self.assertEqual(entry["input_tokens"], 24)
        self.assertNotIn("private", self.log.read_text())

    def test_failure_is_recorded_without_retry(self):
        with patch.object(agy, "cli", side_effect=[quota(), RuntimeError(), quota()]) as run:
            with self.assertRaises(RuntimeError):
                self.run_review()
            self.assertEqual(run.call_count, 3)
        self.assertEqual(json.loads(self.log.read_text())["status"], "incomplete")

    def test_output_failure_is_incomplete(self):
        response = {"status": "SUCCESS", "response": "−1.05 m", "usage": {"output_tokens": 8}}
        with patch.object(agy, "cli", side_effect=[quota(), response, quota()]):
            with patch("sys.stdout.write", side_effect=OSError("closed")):
                with self.assertRaises(OSError):
                    self.run_review()
        entry = json.loads(self.log.read_text())
        self.assertEqual(entry["status"], "incomplete")
        self.assertEqual(entry["output_tokens"], 8)


if __name__ == "__main__":
    unittest.main()
