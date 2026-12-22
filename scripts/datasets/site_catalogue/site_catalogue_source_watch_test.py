#!/usr/bin/env python3
"""Tests for the OpenCaves source watcher."""

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))

import site_catalogue_source_watch as watch  # noqa: E402


class SourceWatchTest(unittest.TestCase):
    def setUp(self):
        self.documents = {
            "opencaves": "<html><body><h1>Caves</h1><p>Nohoch Nah Chich</p></body></html>",
        }
        self.snapshot = watch.make_snapshot(self.documents, "2026-12-22T00:00:00Z")

    def test_hash_ignores_scripts_and_whitespace(self):
        equivalent = {
            "opencaves": "<body> Caves <p>Nohoch Nah Chich</p><script>different()</script></body>",
        }
        self.assertEqual(
            self.snapshot["sources"][0]["sha256"],
            watch.make_snapshot(equivalent, "later")["sources"][0]["sha256"],
        )

    def test_missing_previous_state_marks_all_sources_changed(self):
        changed = watch.changed_sources(None, self.snapshot)
        self.assertEqual([source["key"] for source in changed], ["opencaves"])

    def test_same_state_has_no_changes(self):
        previous = json.loads(json.dumps(self.snapshot))
        self.assertEqual(watch.changed_sources(previous, self.snapshot), [])

    def test_one_changed_source_is_reported(self):
        previous = json.loads(json.dumps(self.snapshot))
        previous["sources"][0]["sha256"] = "old"
        changed = watch.changed_sources(previous, self.snapshot)
        self.assertEqual([source["key"] for source in changed], ["opencaves"])

    def test_state_is_read_from_issue_marker(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "issue.md"
            path.write_text(watch.render_report(self.snapshot, []), encoding="utf-8")
            self.assertEqual(watch.load_previous_body(path), self.snapshot)

    def test_report_contains_review_route_and_machine_state(self):
        report = watch.render_report(self.snapshot, [self.snapshot["sources"][0]])
        self.assertIn("OpenCaves cave catalogue", report)
        self.assertIn("submersion-app/site-catalogue", report)
        self.assertIn("source-watch-state:", report)


if __name__ == "__main__":
    unittest.main()
