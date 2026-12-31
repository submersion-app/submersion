#!/usr/bin/env python3
"""Tests for the OpenCaves source watcher."""

import json
import runpy
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError, URLError
from urllib.request import Request

sys.path.insert(0, str(Path(__file__).parent))

import site_catalogue_source_watch as watch  # noqa: E402


class _FakeHeaders:
    def get_content_charset(self):
        return "utf-8"


class _FakeResponse:
    def __init__(self, document):
        self.headers = _FakeHeaders()
        self._document = document

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc_value, traceback):
        return False

    def read(self):
        return self._document.encode("utf-8")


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

    def test_fetch_decodes_the_source_and_sets_the_user_agent(self):
        url = "https://example.test/caves"
        with patch.object(
            watch, "urlopen", return_value=_FakeResponse("<p>OpenCaves</p>")
        ) as opener:
            self.assertEqual(watch.fetch(url), "<p>OpenCaves</p>")

        request = opener.call_args.args[0]
        self.assertIsInstance(request, Request)
        self.assertEqual(request.full_url, url)
        self.assertEqual(request.get_header("User-agent"), watch.USER_AGENT)

    def test_fetch_wraps_network_and_decode_failures(self):
        errors = (
            HTTPError("https://example.test/caves", 503, "busy", {}, None),
            URLError("offline"),
            TimeoutError("timed out"),
            UnicodeError("bad encoding"),
        )
        for error in errors:
            with self.subTest(error=type(error).__name__):
                with patch.object(watch, "urlopen", side_effect=error):
                    with self.assertRaisesRegex(
                        RuntimeError, "could not fetch https://example.test/caves"
                    ):
                        watch.fetch("https://example.test/caves")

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

    def test_a_missing_previous_state_is_a_first_run(self):
        with tempfile.TemporaryDirectory() as directory:
            directory = Path(directory)
            self.assertIsNone(watch.load_previous_body(None))
            self.assertIsNone(watch.load_previous_body(directory / "missing.md"))

            for name, body in (("empty.md", ""), ("no-marker.md", "old issue body")):
                path = directory / name
                path.write_text(body, encoding="utf-8")
                self.assertIsNone(watch.load_previous_body(path))

    def test_a_saved_state_that_cannot_be_read_is_refused(self):
        # Taken for a first run, it would switch off the short-page guard.
        body = watch.render_report(self.snapshot, [])
        length = self.snapshot["sources"][0]["visible_chars"]
        stray_comma = body.replace(f'"visible_chars":{length}', '"visible_chars":0,')
        self.assertNotEqual(stray_comma, body)
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "issue.md"
            for broken in (
                stray_comma,
                "<!-- source-watch-state: {not json} -->",
                "<!-- source-watch-state: gone -->",
            ):
                with self.subTest(body=broken[:60]):
                    self.assertIsNotNone(watch.watch_issue([{"body": broken}]))
                    path.write_text(broken, encoding="utf-8")
                    with self.assertRaisesRegex(RuntimeError, "cannot be read"):
                        watch.load_previous_body(path)

    def test_a_saved_state_of_the_wrong_shape_is_refused(self):
        # Valid JSON is not enough: without a length to compare with, the
        # short-page guard would accept an outage page.
        def state(**changes):
            source = dict(self.snapshot["sources"][0], **changes)
            return {"sources": [{k: v for k, v in source.items() if v != "gone"}]}

        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "issue.md"

            def save(saved):
                path.write_text(
                    f"<!-- source-watch-state: {json.dumps(saved)} -->", encoding="utf-8"
                )

            for broken in (
                {},
                {"source": self.snapshot["sources"]},
                {"sources": None},
                {"sources": []},
                {"sources": ["opencaves"]},
                state(key="gone"),
                state(sha256="gone"),
                state(sha256=None),
                state(visible_chars="gone"),
                state(visible_chars=None),
                state(visible_chars="499"),
                state(visible_chars=True),
            ):
                with self.subTest(state=broken):
                    save(broken)
                    with self.assertRaisesRegex(RuntimeError, "cannot be read"):
                        watch.load_previous_body(path)

            # The way out the short-page error gives.
            save(state(visible_chars=0))
            self.assertEqual(watch.load_previous_body(path), state(visible_chars=0))

    def test_cli_writes_nothing_when_the_saved_state_cannot_be_read(self):
        with tempfile.TemporaryDirectory() as directory:
            directory = Path(directory)
            previous = directory / "previous.md"
            previous.write_text("<!-- source-watch-state: {,} -->", encoding="utf-8")
            report = directory / "report.md"
            output = directory / "output.json"
            with patch.object(watch, "fetch", return_value="<p>Down for maintenance</p>"):
                with self.assertRaisesRegex(RuntimeError, "cannot be read"):
                    watch.main(
                        [
                            "--previous-body",
                            str(previous),
                            "--report",
                            str(report),
                            "--output",
                            str(output),
                        ]
                    )
            self.assertFalse(report.exists())
            self.assertFalse(output.exists())

    def test_cli_writes_changed_report_and_machine_output(self):
        with tempfile.TemporaryDirectory() as directory:
            directory = Path(directory)
            report = directory / "report.md"
            output = directory / "output.json"
            stdout = StringIO()
            with patch.object(watch, "fetch", return_value=self.documents["opencaves"]):
                with redirect_stdout(stdout):
                    self.assertEqual(
                        watch.main(
                            ["--report", str(report), "--output", str(output)]
                        ),
                        0,
                    )

            self.assertIn("changed=True", stdout.getvalue())
            self.assertIn("changed_sources=opencaves", stdout.getvalue())
            self.assertIn("OpenCaves cave catalogue", report.read_text(encoding="utf-8"))
            self.assertTrue(json.loads(output.read_text(encoding="utf-8"))["changed"])

            unchanged_report = directory / "unchanged-report.md"
            unchanged_output = directory / "unchanged-output.json"
            stdout = StringIO()
            with patch.object(watch, "fetch", return_value=self.documents["opencaves"]):
                with redirect_stdout(stdout):
                    self.assertEqual(
                        watch.main(
                            [
                                "--previous-body",
                                str(report),
                                "--report",
                                str(unchanged_report),
                                "--output",
                                str(unchanged_output),
                            ]
                        ),
                        0,
                    )
            self.assertEqual(stdout.getvalue().strip(), "changed=False")
            self.assertFalse(
                json.loads(unchanged_output.read_text(encoding="utf-8"))["changed"]
            )

    def test_a_page_with_no_visible_text_is_refused(self):
        for document in ("", "<html><script>app()</script></html>"):
            with self.subTest(document=document):
                empty = watch.make_snapshot({"opencaves": document}, "later")
                with self.assertRaisesRegex(RuntimeError, "no visible text"):
                    watch.require_plausible(None, empty)

    def test_a_page_under_half_its_last_length_is_refused(self):
        long_page = watch.make_snapshot({"opencaves": "<p>" + "cave " * 100 + "</p>"}, "t")
        outage = watch.make_snapshot({"opencaves": "<p>Down for maintenance</p>"}, "later")
        with self.assertRaisesRegex(RuntimeError, "https://opencaves.org/caves"):
            watch.require_plausible(long_page, outage)

    def test_an_ordinary_edit_or_a_first_run_is_accepted(self):
        before = watch.make_snapshot({"opencaves": "<p>" + "cave " * 100 + "</p>"}, "t")
        after = watch.make_snapshot({"opencaves": "<p>" + "cave " * 60 + "</p>"}, "later")
        watch.require_plausible(before, after)
        watch.require_plausible(None, after)

    def test_a_saved_length_of_zero_or_none_accepts_a_shorter_page(self):
        # The way out the error message gives when the page really shrank.
        for saved in (0, None):
            with self.subTest(saved=saved):
                previous = json.loads(json.dumps(self.snapshot))
                previous["sources"][0]["visible_chars"] = saved
                watch.require_plausible(previous, self.snapshot)

    def test_cli_keeps_the_old_state_when_the_page_is_an_outage(self):
        with tempfile.TemporaryDirectory() as directory:
            directory = Path(directory)
            previous = directory / "previous.md"
            long_page = watch.make_snapshot(
                {"opencaves": "<p>" + "cave " * 100 + "</p>"}, "t"
            )
            previous.write_text(watch.render_report(long_page, []), encoding="utf-8")
            report = directory / "report.md"
            output = directory / "output.json"
            with patch.object(watch, "fetch", return_value="<p>Down for maintenance</p>"):
                with self.assertRaises(RuntimeError):
                    watch.main(
                        [
                            "--previous-body",
                            str(previous),
                            "--report",
                            str(report),
                            "--output",
                            str(output),
                        ]
                    )
            self.assertFalse(report.exists())
            self.assertFalse(output.exists())

    def test_the_watch_issue_is_the_newest_one_the_watcher_wrote(self):
        body = watch.render_report(self.snapshot, [])
        by_hand = {"number": 9, "state": "OPEN", "body": "Add three Tulum caves"}
        blank = {"number": 8, "state": "OPEN", "body": None}
        newest = {"number": 7, "state": "CLOSED", "body": body}
        older = {"number": 5, "state": "OPEN", "body": body}
        self.assertEqual(watch.watch_issue([by_hand, blank, newest, older]), newest)
        self.assertIsNone(watch.watch_issue([by_hand, blank]))
        self.assertIsNone(watch.watch_issue([]))

    def test_the_workflow_leaves_the_choice_of_issue_to_watch_issue(self):
        workflow = Path(watch.__file__).parents[3].joinpath(
            ".github", "workflows", "site-catalogue-source-watch.yml"
        )
        text = workflow.read_text(encoding="utf-8")
        self.assertIn("watch_issue(", text)
        self.assertNotIn("--limit 1 ", text)

    def test_the_workflow_notifies_before_it_saves_the_new_state(self):
        # Saved first, a comment that then fails is an alert nobody gets: the
        # next run finds no change.
        workflow = Path(watch.__file__).parents[3].joinpath(
            ".github", "workflows", "site-catalogue-source-watch.yml"
        )
        text = workflow.read_text(encoding="utf-8")
        self.assertLess(text.index("gh issue comment"), text.index("gh issue edit"))

    def test_script_entrypoint_runs_the_real_cli_with_mocked_network(self):
        with tempfile.TemporaryDirectory() as directory:
            directory = Path(directory)
            report = directory / "report.md"
            output = directory / "output.json"
            argv = [
                str(Path(watch.__file__)),
                "--report",
                str(report),
                "--output",
                str(output),
            ]
            with patch("urllib.request.urlopen", return_value=_FakeResponse("<p>cave</p>")):
                with patch.object(sys, "argv", argv):
                    with self.assertRaises(SystemExit) as exit_info:
                        runpy.run_path(watch.__file__, run_name="__main__")
            self.assertEqual(exit_info.exception.code, 0)

            self.assertTrue(report.exists())
            self.assertTrue(json.loads(output.read_text(encoding="utf-8"))["changed"])

    def test_report_contains_review_route_and_machine_state(self):
        report = watch.render_report(self.snapshot, [self.snapshot["sources"][0]])
        self.assertIn("OpenCaves cave catalogue", report)
        self.assertIn("submersion-app/site-catalogue", report)
        self.assertIn("source-watch-state:", report)

    def test_report_links_work_from_an_issue(self):
        # In an issue a relative link resolves below /issues/, not the repository.
        report = watch.render_report(self.snapshot, self.snapshot["sources"])
        self.assertIn(
            "(https://github.com/submersion-app/submersion/actions/workflows/"
            "site-catalogue-release.yml)",
            report,
        )
        self.assertNotIn("](..", report)

    def test_report_says_what_the_watched_page_cannot_show(self):
        report = watch.render_report(self.snapshot, self.snapshot["sources"])
        self.assertIn("does not raise this alert", report)


if __name__ == "__main__":
    unittest.main()
