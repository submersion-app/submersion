#!/usr/bin/env python3
"""Tests for a run of the catalogue contract drift check.

The check over all contracts, the report, the issue it keeps and the command
line. Reading and comparing single files is tested in
catalogue_contract_drift_test.py. No test touches the network.
"""

import json
import re
import runpy
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from http.client import IncompleteRead
from io import BytesIO, StringIO, TextIOWrapper
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError, URLError
from urllib.request import Request

sys.path.insert(0, str(Path(__file__).parent))

import catalogue_contract_drift as drift  # noqa: E402

REPO_ROOT = Path(__file__).resolve().parents[3]
APP, CATALOGUE, UNCLEAR = drift.APP, drift.CATALOGUE, drift.UNCLEAR


def schema(names):
    return json.dumps({"$defs": {"equipmentType": {"enum": list(names)}}})


def as_bytes(value):
    return (json.dumps(value, indent=2) + "\n").encode("utf-8")


def details(differences):
    return [(difference.detail, difference.ahead) for difference in differences]


class _FakeResponse:
    def __init__(self, payload):
        self._payload = payload

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc_value, traceback):
        return False

    def read(self):
        return self._payload


class _Sides:
    """An app tree and two catalogue repositories that start out in step."""

    def __init__(self):
        sample = as_bytes({"format": 1, "records": [{"id": "example"}]})
        firmware = as_bytes({"format": 1, "models": [{"id": "example"}]})
        keys = {"tank": {"volume_l": {"kind": "number"}}, "bag": {}}
        self.app = {
            "test/fixtures/equipment_catalogue/sample.json": sample,
            "test/fixtures/equipment_catalogue/attribute-keys.json": as_bytes(keys),
            "test/fixtures/firmware_catalogue/sample.json": firmware,
            drift.APP_ENUM_PATH: b"enum EquipmentType { tank, bag }",
        }
        equipment = drift.RAW_URL.format(repo="equipment-catalogue", path="schema/")
        firmware_url = drift.RAW_URL.format(repo="firmware-catalogue", path="schema/")
        self.remote = {
            equipment + "sample.json": sample,
            # The catalogue's copy is formatted differently: compared as JSON.
            equipment + "attribute-keys.json": json.dumps(keys).encode("utf-8"),
            equipment + "format-1.schema.json": schema(["tank", "bag"]).encode("utf-8"),
            firmware_url + "sample.json": firmware,
            firmware_url + "format-1.schema.json": schema(["bag", "tank"]).encode("utf-8"),
        }
        self.equipment_url = equipment
        self.firmware_url = firmware_url
        self.fetched = []

    def read_app(self, path):
        return self.app[path]

    def fetch(self, url):
        self.fetched.append(url)
        return self.remote[url]

    def check(self):
        return drift.check(self.read_app, self.fetch)

    def write_app(self, root):
        for path, payload in self.app.items():
            target = root.joinpath(*path.split("/"))
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(payload)


class CheckTest(unittest.TestCase):
    def setUp(self):
        self.sides = _Sides()

    def drifted(self):
        return {
            finding.contract.key: details(finding.differences)
            for finding in self.sides.check()
            if finding.differences
        }

    def test_sides_in_step_have_no_differences(self):
        findings = self.sides.check()
        self.assertEqual(
            [finding.contract.key for finding in findings],
            [
                "equipment-sample",
                "equipment-attribute-keys",
                "firmware-sample",
                "equipment-types-equipment",
                "equipment-types-firmware",
            ],
        )
        self.assertEqual(self.drifted(), {})

    def test_every_catalogue_file_is_read_from_main_once(self):
        self.sides.check()
        self.assertEqual(sorted(self.sides.fetched), sorted(self.sides.remote))
        for url in self.sides.fetched:
            self.assertRegex(
                url,
                r"^https://raw\.githubusercontent\.com/submersion-app/"
                r"(equipment|firmware)-catalogue/main/schema/[\w.-]+$",
            )

    def test_a_sample_that_differs_only_in_bytes_is_drift(self):
        url = self.sides.equipment_url + "sample.json"
        self.sides.remote[url] = self.sides.remote[url].replace(b"\n", b"\r\n")
        drifted = self.drifted()
        self.assertEqual(list(drifted), ["equipment-sample"])
        self.assertIn("same JSON", drifted["equipment-sample"][0][0])

    def test_attribute_keys_are_compared_as_json(self):
        keys = {"tank": {"volume_l": {"kind": "number"}}, "bag": {}, "fillCard": {}}
        self.sides.app["test/fixtures/equipment_catalogue/attribute-keys.json"] = as_bytes(keys)
        self.assertEqual(
            self.drifted(),
            {"equipment-attribute-keys": [("`fillCard` is only in the app", APP)]},
        )

    def test_a_new_app_type_is_reported_against_both_catalogues(self):
        self.sides.app[drift.APP_ENUM_PATH] = b"enum EquipmentType { tank, bag, fillCard }"
        only_in_app = [("`fillCard` is only in the app", APP)]
        self.assertEqual(
            self.drifted(),
            {"equipment-types-equipment": only_in_app, "equipment-types-firmware": only_in_app},
        )

    def test_a_type_one_catalogue_has_copied_is_reported_against_the_other(self):
        self.sides.app[drift.APP_ENUM_PATH] = b"enum EquipmentType { tank, bag, fillCard }"
        self.sides.remote[self.sides.firmware_url + "format-1.schema.json"] = schema(
            ["tank", "bag", "fillCard"]
        ).encode("utf-8")
        self.assertEqual(
            self.drifted(),
            {"equipment-types-equipment": [("`fillCard` is only in the app", APP)]},
        )

    def test_a_byte_order_mark_does_not_make_a_file_unreadable(self):
        mark = b"\xef\xbb\xbf"
        for name in ("attribute-keys.json", "format-1.schema.json"):
            url = self.sides.equipment_url + name
            self.sides.remote[url] = mark + self.sides.remote[url]
        self.assertEqual(self.drifted(), {})

        url = self.sides.firmware_url + "sample.json"
        self.sides.remote[url] = mark + self.sides.remote[url]
        self.assertEqual(list(self.drifted()), ["firmware-sample"])

    def test_a_catalogue_file_that_cannot_be_read_is_an_error_not_drift(self):
        cases = (
            (self.sides.equipment_url + "format-1.schema.json", b"<html>rate limited</html>"),
            (self.sides.firmware_url + "format-1.schema.json", b"{}"),
            (self.sides.equipment_url + "attribute-keys.json", b"\xff not json"),
            # A sample is compared byte for byte, but an error page served
            # with status 200 is not a sample that differs.
            (self.sides.equipment_url + "sample.json", b"<html>busy</html>"),
            (self.sides.firmware_url + "sample.json", b'{"format": 1'),
        )
        for url, payload in cases:
            with self.subTest(url=url):
                sides = _Sides()
                sides.remote[url] = payload
                with self.assertRaisesRegex(RuntimeError, "cannot read .*" + url.rsplit("/", 1)[1]):
                    sides.check()

    def test_an_app_file_that_cannot_be_read_is_an_error_not_drift(self):
        cases = (
            (drift.APP_ENUM_PATH, b"// the enum moved"),
            ("test/fixtures/firmware_catalogue/sample.json", b"<<<<<<< HEAD"),
            ("test/fixtures/equipment_catalogue/attribute-keys.json", b""),
        )
        for path, payload in cases:
            with self.subTest(path=path):
                sides = _Sides()
                sides.app[path] = payload
                with self.assertRaisesRegex(RuntimeError, "cannot read " + path):
                    sides.check()

    def test_a_failed_fetch_is_passed_on(self):
        def fetch(url):
            raise RuntimeError(f"could not fetch {url}: offline")

        with self.assertRaisesRegex(RuntimeError, "could not fetch"):
            drift.check(self.sides.read_app, fetch)


class ReportTest(unittest.TestCase):
    def setUp(self):
        self.sides = _Sides()
        self.sides.app[drift.APP_ENUM_PATH] = b"enum EquipmentType { tank, bag, fillCard }"
        self.sides.remote[self.sides.firmware_url + "format-1.schema.json"] = schema(
            ["tank", "bag", "scooter"]
        ).encode("utf-8")
        self.findings = self.sides.check()
        self.report = drift.render_report(self.findings, "2026-12-31T08:00:00Z")

    def test_names_each_difference_and_the_side_that_is_ahead(self):
        self.assertIn("- App ahead: `fillCard` is only in the app", self.report)
        self.assertIn("- Catalogue ahead: `scooter` is only in the catalogue", self.report)
        self.assertIn("lib/core/constants/app_enums.dart", self.report)
        self.assertIn(
            "https://github.com/submersion-app/firmware-catalogue/blob/main/"
            "schema/format-1.schema.json",
            self.report,
        )

    def test_a_changed_value_is_not_given_a_side(self):
        keys = self.sides.app["test/fixtures/equipment_catalogue/attribute-keys.json"]
        self.sides.app["test/fixtures/equipment_catalogue/attribute-keys.json"] = keys.replace(
            b"number", b"text"
        )
        report = drift.render_report(self.sides.check(), "now")
        self.assertIn("- Side unclear: `tank.volume_l.kind` is", report)

    def test_the_guidance_covers_every_case_given_no_side(self):
        # A moved item, another order and other bytes carry the same label
        # as a changed value, so the advice must not speak of values alone.
        guidance = self.report.split("## What to do", 1)[1]
        unclear = next(line for line in guidance.splitlines() if "Side unclear" in line)
        for case in ("differs", "another order or position", "other bytes"):
            self.assertIn(case, unclear)

    def test_sides_in_step_are_reported_as_in_step(self):
        report = drift.render_report(_Sides().check(), "2026-12-31T08:00:00Z")
        self.assertIn("found no differences", report)
        self.assertNotIn("no longer match", report)
        self.assertNotIn("## Out of step", report)
        self.assertNotIn("## What to do", report)
        self.assertIn("test/fixtures/firmware_catalogue/sample.json", report)
        self.assertIn("Last checked: `2026-12-31T08:00:00Z`.", report)

    def test_lists_the_contracts_that_are_in_step(self):
        in_step = self.report.split("## In step", 1)[1]
        self.assertIn("test/fixtures/equipment_catalogue/sample.json", in_step)
        self.assertNotIn("app_enums.dart", in_step)

    def test_a_long_list_of_differences_is_cut_with_a_count(self):
        keys = {f"type{number:03}": {} for number in range(drift.MAX_LISTED + 25)}
        self.sides.app["test/fixtures/equipment_catalogue/attribute-keys.json"] = as_bytes(keys)
        report = drift.render_report(self.sides.check(), "now")
        self.assertIn(f"`type{drift.MAX_LISTED - 1:03}` is only in the app", report)
        self.assertNotIn(f"`type{drift.MAX_LISTED:03}` is only in the app", report)
        self.assertIn("and 27 more", report)

    def test_uses_no_dash_as_punctuation(self):
        for dash in ("\u2014", "\u2013", " - ", "--"):
            self.assertNotIn(dash, self.report.split("-->", 1)[1])

    def test_the_fingerprint_is_saved_in_the_body(self):
        self.assertEqual(
            drift.previous_fingerprint(self.report), drift.fingerprint(self.findings)
        )

    def test_a_body_without_a_fingerprint_has_none(self):
        for body in ("", "written by hand", "<!-- contract-drift-state: {broken -->"):
            with self.subTest(body=body):
                self.assertIsNone(drift.previous_fingerprint(body))

    def test_the_fingerprint_follows_the_differences_not_the_date(self):
        later = drift.render_report(self.findings, "2027-01-07T08:00:00Z")
        self.assertEqual(drift.previous_fingerprint(later), drift.fingerprint(self.findings))

        self.sides.app[drift.APP_ENUM_PATH] = b"enum EquipmentType { tank, bag }"
        self.assertNotEqual(
            drift.fingerprint(self.sides.check()), drift.fingerprint(self.findings)
        )

    def test_the_fingerprint_does_not_follow_the_order_of_a_file(self):
        # The same differences found in another order are the same drift:
        # a file whose keys were only sorted must not earn a comment.
        url = self.sides.equipment_url + "attribute-keys.json"
        self.sides.remote[url] = json.dumps({"tank": {}, "bag": {}, "kite": {}, "sled": {}}).encode()
        first = drift.fingerprint(self.sides.check())
        self.sides.remote[url] = json.dumps({"sled": {}, "kite": {}, "bag": {}, "tank": {}}).encode()
        self.assertEqual(drift.fingerprint(self.sides.check()), first)


class WatchIssuesTest(unittest.TestCase):
    def setUp(self):
        self.body = drift.render_report(_Sides().check(), "now")

    def test_lists_the_issues_this_check_wrote_newest_first(self):
        issues = [
            {"number": 9, "body": "filed by hand under the label"},
            {"number": 8, "body": None},
            {"number": 7, "body": self.body},
            {"number": 6, "body": self.body},
        ]
        self.assertEqual([issue["number"] for issue in drift.watch_issues(issues)], [7, 6])

    def test_a_pull_request_is_never_one_of_them(self):
        # The REST list of issues holds pull requests too. One that quotes
        # the report must not have its description replaced, or be closed.
        issues = [
            {"number": 9, "body": self.body, "pull_request": {"url": "https://example.test"}},
            {"number": 7, "body": self.body},
        ]
        self.assertEqual([issue["number"] for issue in drift.watch_issues(issues)], [7])

    def test_no_issue_of_its_own_is_an_empty_list(self):
        self.assertEqual(drift.watch_issues([]), [])
        self.assertEqual(drift.watch_issues([{"number": 9, "body": "by hand"}]), [])


class FetchTest(unittest.TestCase):
    URL = "https://example.test/schema/sample.json"

    def test_returns_the_bytes_and_sends_no_credential(self):
        with patch.object(drift, "urlopen", return_value=_FakeResponse(b'{"a":1}\r\n')) as opener:
            self.assertEqual(drift.fetch(self.URL), b'{"a":1}\r\n')

        request = opener.call_args.args[0]
        self.assertIsInstance(request, Request)
        self.assertEqual(request.full_url, self.URL)
        self.assertEqual(request.get_header("User-agent"), drift.USER_AGENT)
        self.assertIsNone(request.get_header("Authorization"))

    def test_an_empty_response_is_a_failed_fetch(self):
        # Compared as it is, it would be reported as a file that differs.
        with patch.object(drift, "urlopen", return_value=_FakeResponse(b"")):
            with self.assertRaisesRegex(RuntimeError, "could not fetch .*empty"):
                drift.fetch(self.URL)

    def test_wraps_network_failures(self):
        errors = (
            HTTPError(self.URL, 404, "missing", {}, None),
            URLError("offline"),
            TimeoutError("timed out"),
            ConnectionResetError("reset"),
            IncompleteRead(b"{", 40),
        )
        self.addCleanup(errors[0].close)
        for error in errors:
            with self.subTest(error=type(error).__name__):
                with patch.object(drift, "urlopen", side_effect=error):
                    with self.assertRaisesRegex(RuntimeError, "could not fetch " + self.URL):
                        drift.fetch(self.URL)


class MainTest(unittest.TestCase):
    def setUp(self):
        self.sides = _Sides()
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)
        self.root = self.directory / "repo"
        self.report = self.directory / "report.md"
        self.outputs = self.directory / "github-output.txt"
        self.issues = self.directory / "issues.json"

    def run_main(self, *extra):
        self.sides.write_app(self.root)
        stdout, stderr = StringIO(), StringIO()
        with patch.object(drift, "fetch", self.sides.fetch):
            with redirect_stdout(stdout), redirect_stderr(stderr):
                code = drift.main(
                    [
                        "--root",
                        str(self.root),
                        "--report",
                        str(self.report),
                        "--github-output",
                        str(self.outputs),
                        *extra,
                    ]
                )
        return code, stdout.getvalue(), stderr.getvalue()

    def output_lines(self):
        return self.outputs.read_text(encoding="utf-8").splitlines()

    def add_drift(self):
        self.sides.app[drift.APP_ENUM_PATH] = b"enum EquipmentType { tank, bag, fillCard }"

    def test_sides_in_step_report_no_drift(self):
        code, stdout, _ = self.run_main()
        self.assertEqual(code, 0)
        self.assertEqual(
            self.output_lines(), ["drift=false", "changed=false", "issue=", "older="]
        )
        self.assertIn("drift=false", stdout)

    def test_sides_in_step_write_a_report_that_says_so(self):
        self.run_main()
        report = self.report.read_text(encoding="utf-8")
        self.assertIn("found no differences", report)
        self.assertNotIn("no longer match", report)

    def test_a_run_in_step_replaces_the_report_of_an_earlier_run(self):
        # Left in place, the file would go on listing differences that the
        # run it was just named in did not find.
        self.add_drift()
        self.run_main()
        self.assertIn("fillCard", self.report.read_text(encoding="utf-8"))
        self.sides = _Sides()
        self.run_main()
        self.assertNotIn("fillCard", self.report.read_text(encoding="utf-8"))

    def test_the_workflow_reads_only_outputs_the_script_writes(self):
        # An output the script does not write is an empty string to the
        # workflow: every step's condition would be false, and the weekly
        # job would stay green while never opening an issue.
        workflow = REPO_ROOT.joinpath(".github", "workflows", drift.WORKFLOW_URL.rsplit("/", 1)[1])
        steps = workflow.read_text(encoding="utf-8")
        self.assertIn("id: drift\n", steps)
        read = set(re.findall(r"steps\.drift\.outputs\.(\w+)", steps))
        self.run_main()
        written = {line.split("=", 1)[0] for line in self.output_lines()}
        self.assertEqual(read, written)

    def test_drift_writes_the_report_and_asks_for_an_issue(self):
        self.add_drift()
        code, stdout, _ = self.run_main()
        self.assertEqual(code, 0)
        self.assertEqual(
            self.output_lines(), ["drift=true", "changed=true", "issue=", "older="]
        )
        self.assertIn("`fillCard` is only in the app", self.report.read_text(encoding="utf-8"))
        self.assertIn("equipment-types-equipment: `fillCard` is only in the app", stdout)

    def test_the_same_drift_as_the_open_issue_is_not_a_change(self):
        self.add_drift()
        self.run_main()
        self.issues.write_text(
            json.dumps(
                [
                    {"number": 12, "body": "by hand"},
                    {"number": 11, "body": self.report.read_text(encoding="utf-8")},
                ]
            ),
            encoding="utf-8",
        )
        self.outputs.unlink()
        self.run_main("--issues", str(self.issues))
        self.assertEqual(
            self.output_lines(), ["drift=true", "changed=false", "issue=11", "older="]
        )

    def test_older_issues_of_its_own_are_named_for_closing(self):
        # One issue is kept. A second one is open when somebody reopened an
        # old one, and nothing else would ever update or close it.
        self.add_drift()
        self.run_main()
        body = self.report.read_text(encoding="utf-8")
        self.issues.write_text(
            json.dumps(
                [
                    {"number": 14, "body": body, "pull_request": {}},
                    {"number": 13, "body": body},
                    {"number": 12, "body": "by hand"},
                    {"number": 11, "body": body},
                    {"number": 10, "body": body},
                ]
            ),
            encoding="utf-8",
        )
        self.outputs.unlink()
        self.run_main("--issues", str(self.issues))
        self.assertEqual(self.output_lines()[2:], ["issue=13", "older=11 10"])

    def test_other_drift_than_the_open_issue_is_a_change(self):
        self.add_drift()
        self.run_main()
        self.issues.write_text(
            json.dumps([{"number": 11, "body": self.report.read_text(encoding="utf-8")}]),
            encoding="utf-8",
        )
        self.outputs.unlink()
        self.sides.app[drift.APP_ENUM_PATH] = b"enum EquipmentType { tank, bag, fillCard, kite }"
        self.run_main("--issues", str(self.issues))
        self.assertEqual(
            self.output_lines(), ["drift=true", "changed=true", "issue=11", "older="]
        )

    def test_sides_back_in_step_name_the_issue_to_close(self):
        self.add_drift()
        self.run_main()
        self.issues.write_text(
            json.dumps([{"number": 11, "body": self.report.read_text(encoding="utf-8")}]),
            encoding="utf-8",
        )
        self.outputs.unlink()
        self.sides = _Sides()
        self.run_main("--issues", str(self.issues))
        self.assertEqual(
            self.output_lines(), ["drift=false", "changed=true", "issue=11", "older="]
        )

    def test_outputs_are_added_to_the_file_not_written_over_it(self):
        self.outputs.write_text("earlier=1\n", encoding="utf-8")
        self.run_main()
        self.assertEqual(self.output_lines()[0], "earlier=1")
        self.assertEqual(len(self.output_lines()), 5)

    def test_the_report_and_outputs_are_optional_for_a_run_by_hand(self):
        self.add_drift()
        self.sides.write_app(self.root)
        stdout = StringIO()
        with patch.object(drift, "fetch", self.sides.fetch), redirect_stdout(stdout):
            self.assertEqual(drift.main(["--root", str(self.root)]), 0)
        self.assertIn("drift=true", stdout.getvalue())
        self.assertFalse(self.report.exists())

    def test_a_difference_the_stream_cannot_encode_is_escaped(self):
        # Piped or redirected on Windows, stdout is the locale's code page.
        # The comparison has succeeded by then: it must not end in a traceback.
        kanji = chr(0x6F5C)
        path = "test/fixtures/equipment_catalogue/sample.json"
        self.sides.app[path] = as_bytes({"format": 1, "records": [{"id": kanji}]})
        self.sides.write_app(self.root)
        raw = BytesIO()
        stream = TextIOWrapper(raw, encoding="cp1252")
        with patch.object(drift, "fetch", self.sides.fetch), redirect_stdout(stream):
            self.assertEqual(drift.main(["--root", str(self.root)]), 0)
        stream.flush()
        self.assertIn(b"\\u6f5c", raw.getvalue())

    def test_a_failed_fetch_fails_the_run_and_writes_nothing(self):
        self.add_drift()
        self.sides.write_app(self.root)

        def offline(url):
            raise RuntimeError(f"could not fetch {url}: offline")

        stderr = StringIO()
        with patch.object(drift, "fetch", offline), redirect_stderr(stderr):
            code = drift.main(
                ["--root", str(self.root), "--report", str(self.report),
                 "--github-output", str(self.outputs)]
            )
        self.assertEqual(code, 1)
        self.assertIn("could not fetch", stderr.getvalue())
        self.assertIn("not reported as drift", stderr.getvalue())
        self.assertFalse(self.report.exists())
        self.assertFalse(self.outputs.exists())

    def test_a_missing_app_file_fails_the_run_and_writes_nothing(self):
        self.sides.write_app(self.root)
        self.root.joinpath(*drift.APP_ENUM_PATH.split("/")).unlink()
        stderr = StringIO()
        with patch.object(drift, "fetch", self.sides.fetch), redirect_stderr(stderr):
            code = drift.main(["--root", str(self.root), "--report", str(self.report)])
        self.assertEqual(code, 1)
        self.assertIn("app_enums.dart", stderr.getvalue())
        self.assertFalse(self.report.exists())

    def test_the_default_root_is_this_repository(self):
        self.assertEqual(drift.parse_args([]).root, REPO_ROOT)

    def test_runs_as_a_script(self):
        self.sides.write_app(self.root)
        argv = ["catalogue_contract_drift.py", "--root", str(self.root)]
        with patch("urllib.request.urlopen", side_effect=URLError("offline")):
            with patch.object(sys, "argv", argv), redirect_stderr(StringIO()):
                with self.assertRaises(SystemExit) as exit_:
                    runpy.run_path(drift.__file__, run_name="__main__")
        self.assertEqual(exit_.exception.code, 1)


if __name__ == "__main__":
    unittest.main()
