#!/usr/bin/env python3
"""Tests for the catalogue contract drift check. No test touches the network."""

import json
import runpy
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from http.client import IncompleteRead
from io import StringIO
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError, URLError
from urllib.request import Request

sys.path.insert(0, str(Path(__file__).parent))

import catalogue_contract_drift as drift  # noqa: E402

REPO_ROOT = Path(__file__).resolve().parents[3]
APP, CATALOGUE, UNCLEAR = drift.APP, drift.CATALOGUE, drift.UNCLEAR

DART_ENUM = """\
enum Earlier { tank, other }

enum EquipmentType {
  regulator('Regulator'),
  // The regulator's parts (issue #1487), so a diver's hoses, too; see below.
  firstStage('First Stage'),
  trayHandle('Tray // Handle; (both)'),
  /* a block comment, with a comma and a ; */
  other("Other");

  final String displayName;
  const EquipmentType(this.displayName);
}

enum Later { later }
"""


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


class EquipmentTypeNamesTest(unittest.TestCase):
    def test_reads_the_names_in_order_past_comments_and_strings(self):
        self.assertEqual(
            drift.equipment_type_names(DART_ENUM),
            ["regulator", "firstStage", "trayHandle", "other"],
        )

    def test_reads_an_enum_without_constructor_arguments(self):
        self.assertEqual(
            drift.equipment_type_names("enum EquipmentType { tank, light,\n bag }"),
            ["tank", "light", "bag"],
        )

    def test_raw_and_triple_quoted_strings_do_not_swallow_members(self):
        source = (
            "enum EquipmentType {\n"
            "  tank(r'C:\\'),\n"
            "  light('''it's, here; (really)'''),\n"
            '  reel(r"\\"), bag("""a "quoted", word"""),\n'
            "  other('x');\n"
            "}"
        )
        self.assertEqual(
            drift.equipment_type_names(source), ["tank", "light", "reel", "bag", "other"]
        )

    def test_a_missing_enum_is_an_error_not_an_empty_list(self):
        for source in ("", "enum EquipmentTypes { tank }", "enum EquipmentType {}"):
            with self.subTest(source=source):
                with self.assertRaisesRegex(ValueError, "enum EquipmentType"):
                    drift.equipment_type_names(source)

    def test_a_member_that_is_not_a_plain_name_is_an_error(self):
        with self.assertRaisesRegex(ValueError, "cannot read"):
            drift.equipment_type_names("enum EquipmentType { tank, @deprecated bag }")

    def test_reads_the_enum_the_app_ships(self):
        # The weekly job parses this file; a restructured enum should fail
        # here, on the pull request, and not a week later on the schedule.
        names = drift.equipment_type_names(
            (REPO_ROOT / drift.APP_ENUM_PATH).read_text(encoding="utf-8")
        )
        self.assertEqual(names[0], "regulator")
        self.assertEqual(names[-1], "other")
        self.assertGreater(len(names), 40)
        self.assertEqual(len(names), len(set(names)))


class SchemaEquipmentTypesTest(unittest.TestCase):
    def test_reads_the_enum_list(self):
        self.assertEqual(drift.schema_equipment_types(schema(["tank", "bag"])), ["tank", "bag"])

    def test_a_schema_without_a_usable_list_is_an_error(self):
        broken = (
            "{not json",
            "[]",
            json.dumps({"$defs": {}}),
            json.dumps({"$defs": {"equipmentType": {"enum": "tank"}}}),
            json.dumps({"$defs": {"equipmentType": {"enum": []}}}),
            json.dumps({"$defs": {"equipmentType": {"enum": ["tank", 3]}}}),
        )
        for text in broken:
            with self.subTest(text=text):
                with self.assertRaises(ValueError):
                    drift.schema_equipment_types(text)


class CompareNamesTest(unittest.TestCase):
    def test_the_same_names_in_another_order_do_not_differ(self):
        self.assertEqual(drift.compare_names(["tank", "bag"], ["bag", "tank"]), [])

    def test_a_name_only_in_the_app_puts_the_app_ahead(self):
        self.assertEqual(
            details(drift.compare_names(["tank", "fillCard", "bag"], ["tank", "bag"])),
            [("`fillCard` is only in the app", APP)],
        )

    def test_a_name_only_in_the_catalogue_puts_the_catalogue_ahead(self):
        self.assertEqual(
            details(drift.compare_names(["tank"], ["tank", "scooter"])),
            [("`scooter` is only in the catalogue", CATALOGUE)],
        )


class CompareJsonTest(unittest.TestCase):
    def test_key_order_does_not_differ(self):
        self.assertEqual(drift.compare_json({"a": 1, "b": {"c": 2}}, {"b": {"c": 2}, "a": 1}), [])

    def test_a_key_only_in_the_app_is_named_by_its_path(self):
        app = {"regulator": {"connection": {"kind": "choice"}, "din_thread": {"kind": "choice"}}}
        catalogue = {"regulator": {"connection": {"kind": "choice"}}}
        self.assertEqual(
            details(drift.compare_json(app, catalogue)),
            [("`regulator.din_thread` is only in the app", APP)],
        )

    def test_a_key_only_in_the_catalogue_is_named_by_its_path(self):
        self.assertEqual(
            details(drift.compare_json({"tank": {}}, {"tank": {}, "scooter": {}})),
            [("`scooter` is only in the catalogue", CATALOGUE)],
        )

    def test_a_changed_value_shows_both_sides_and_claims_no_direction(self):
        self.assertEqual(
            details(drift.compare_json({"mount": {"kind": "choice"}}, {"mount": {"kind": "text"}})),
            [('`mount.kind` is `"choice"` in the app and `"text"` in the catalogue', UNCLEAR)],
        )

    def test_a_value_of_another_shape_is_a_changed_value(self):
        self.assertEqual(
            details(drift.compare_json({"mount": ["wrist"]}, {"mount": {"kind": "text"}})),
            [('`mount` is `["wrist"]` in the app and `{"kind": "text"}` in the catalogue', UNCLEAR)],
        )

    def test_a_long_changed_value_is_shortened(self):
        (difference,) = drift.compare_json({"note": "a" * 500}, {"note": "b" * 500})
        self.assertLess(len(difference.detail), 300)
        self.assertIn("...", difference.detail)

    def test_long_values_that_differ_late_are_still_told_apart(self):
        # Cut to the same opening, the two sides would read as equal, and a
        # later change to one of them would leave the fingerprint where it was.
        start = "https://example.com/" + "x" * 80
        (first,) = drift.compare_json({"url": start + "/a"}, {"url": start + "/b"})
        app_side, catalogue_side = first.detail.split(" in the app and ")
        self.assertNotEqual(app_side.split(" is ", 1)[1], catalogue_side.split(" in the ")[0])

        (second,) = drift.compare_json({"url": start + "/a"}, {"url": start + "/c"})
        self.assertNotEqual(first.detail, second.detail)

    def test_items_added_to_a_list_of_plain_values_name_the_side(self):
        app = {"choices": ["wrist", "console", "hud", "boom"]}
        catalogue = {"choices": ["wrist", "console", "hud", "retractor"]}
        self.assertEqual(
            details(drift.compare_json(app, catalogue)),
            [
                ('`choices` has `"boom"` only in the app', APP),
                ('`choices` has `"retractor"` only in the catalogue', CATALOGUE),
            ],
        )

    def test_a_reordered_list_of_plain_values_claims_no_direction(self):
        self.assertEqual(
            details(drift.compare_json({"choices": ["din", "yoke"]}, {"choices": ["yoke", "din"]})),
            [("`choices` holds the same values in another order", UNCLEAR)],
        )

    def test_values_repeated_differently_claim_no_direction(self):
        for app, catalogue in ((["din", "din"], ["din"]), (["a", "a", "b"], ["a", "b", "b"])):
            with self.subTest(app=app):
                self.assertEqual(
                    details(drift.compare_json({"choices": app}, {"choices": catalogue})),
                    [("`choices` holds the same values a different number of times", UNCLEAR)],
                )

    def test_plain_values_are_told_apart_as_json_not_as_python(self):
        self.assertEqual(drift.compare_json([1, True], [1, True]), [])
        self.assertEqual(
            details(drift.compare_json({"flag": True, "many": [1]}, {"flag": 1, "many": [True]})),
            [
                ("`flag` is `true` in the app and `1` in the catalogue", UNCLEAR),
                ("`many` has `1` only in the app", APP),
                ("`many` has `true` only in the catalogue", CATALOGUE),
            ],
        )

    def test_a_list_of_objects_is_compared_item_by_item(self):
        app = {"models": [{"id": "a", "model": "Perdix 2"}, {"id": "b"}, {"id": "c"}]}
        catalogue = {"models": [{"id": "a", "model": "Perdix"}, {"id": "b"}]}
        self.assertEqual(
            details(drift.compare_json(app, catalogue)),
            [
                ('`models[0].model` is `"Perdix 2"` in the app and `"Perdix"` in the catalogue', UNCLEAR),
                ("`models[2]` is only in the app", APP),
            ],
        )

    def test_an_item_added_at_the_front_is_the_only_difference(self):
        # Paired by position, every later item would look changed and the
        # last one, which both sides have, would be called new.
        app = [{"id": "new"}, {"id": "a"}, {"id": "b"}]
        catalogue = [{"id": "a"}, {"id": "b"}]
        self.assertEqual(
            details(drift.compare_json(app, catalogue)),
            [("`[0]` is only in the app", APP)],
        )

    def test_an_item_missing_from_the_middle_is_the_only_difference(self):
        app = {"records": [{"id": "a"}, {"id": "c"}]}
        catalogue = {"records": [{"id": "a"}, {"id": "b"}, {"id": "c"}]}
        self.assertEqual(
            details(drift.compare_json(app, catalogue)),
            [("`records[1]` is only in the catalogue", CATALOGUE)],
        )

    def test_a_changed_item_beside_an_added_one_is_paired_then_counted(self):
        app = {"records": [{"id": "a", "n": 1}, {"id": "b"}, {"id": "z"}]}
        catalogue = {"records": [{"id": "a", "n": 2}, {"id": "z"}]}
        self.assertEqual(
            details(drift.compare_json(app, catalogue)),
            [
                ("`records[0].n` is `1` in the app and `2` in the catalogue", UNCLEAR),
                ("`records[1]` is only in the app", APP),
            ],
        )

    def test_a_longer_catalogue_list_of_objects_puts_the_catalogue_ahead(self):
        self.assertEqual(
            details(drift.compare_json([{"id": "a"}], [{"id": "a"}, {"id": "b"}])),
            [("`[1]` is only in the catalogue", CATALOGUE)],
        )

    def test_text_from_the_files_cannot_leave_its_code_span(self):
        # The report is an issue body. A backtick would end the code span and
        # let the rest be read as markdown, where an @name notifies someone.
        app = {"a`b\nc": {"note": "x` @someone"}, "types": ["p`q"]}
        catalogue = {"a`b\nc": {"note": "y"}, "types": []}
        for difference in drift.compare_json(app, catalogue) + drift.compare_names(["r`s\nt"], []):
            with self.subTest(detail=difference.detail):
                self.assertNotIn("\n", difference.detail)
                self.assertEqual(difference.detail.count("`") % 2, 0)
                spans = difference.detail.split("`")[1::2]
                self.assertTrue(any("'" in span for span in spans), spans)
                self.assertNotIn("@someone", "".join(difference.detail.split("`")[0::2]))

    def test_a_difference_at_the_top_is_named_as_the_whole_file(self):
        (difference,) = drift.compare_json(1, 2)
        self.assertEqual(difference.detail, "the whole file is `1` in the app and `2` in the catalogue")


class CompareBytesTest(unittest.TestCase):
    def test_equal_bytes_do_not_differ(self):
        self.assertEqual(drift.compare_bytes(b'{"a": 1}\n', b'{"a": 1}\n'), [])

    def test_the_same_json_in_other_bytes_is_one_formatting_difference(self):
        (difference,) = drift.compare_bytes(b'{"a": 1}\n', b'{"a":1}\r\n')
        self.assertIn("same JSON", difference.detail)
        self.assertEqual(difference.ahead, UNCLEAR)

    def test_different_json_is_reported_value_by_value(self):
        self.assertEqual(
            details(drift.compare_bytes(b'{"a": 1, "b": 2}', b'{"a": 1}')),
            [("`b` is only in the app", APP)],
        )

    def test_two_formatting_differences_are_told_apart(self):
        # The fingerprint is made from the details, so a reformatted file has
        # to read differently from the last reformatted file.
        (first,) = drift.compare_bytes(b'{"a": 1}\n', b'{"a":1}\n')
        (second,) = drift.compare_bytes(b'{"a": 1}\n', b'{"a":1}\r\n')
        self.assertNotEqual(first.detail, second.detail)

    def test_a_file_that_is_not_json_is_an_error_not_a_difference(self):
        for app, catalogue in ((b"{broken", b"{}"), (b"\xff\xfe", b"{}"), (b"{}", b"gone")):
            with self.subTest(app=app, catalogue=catalogue):
                with self.assertRaises(ValueError):
                    drift.compare_bytes(app, catalogue)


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


class WatchIssueTest(unittest.TestCase):
    def test_picks_the_first_issue_this_check_wrote(self):
        body = drift.render_report(_Sides().check(), "now")
        issues = [
            {"number": 9, "body": "filed by hand under the label"},
            {"number": 8, "body": None},
            {"number": 7, "body": body},
            {"number": 6, "body": body},
        ]
        self.assertEqual(drift.watch_issue(issues)["number"], 7)

    def test_no_issue_of_its_own_is_none(self):
        self.assertIsNone(drift.watch_issue([]))
        self.assertIsNone(drift.watch_issue([{"number": 9, "body": "by hand"}]))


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
        self.assertEqual(self.output_lines(), ["drift=false", "changed=false", "issue="])
        self.assertIn("drift=false", stdout)

    def test_drift_writes_the_report_and_asks_for_an_issue(self):
        self.add_drift()
        code, stdout, _ = self.run_main()
        self.assertEqual(code, 0)
        self.assertEqual(self.output_lines(), ["drift=true", "changed=true", "issue="])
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
        self.assertEqual(self.output_lines(), ["drift=true", "changed=false", "issue=11"])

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
        self.assertEqual(self.output_lines(), ["drift=true", "changed=true", "issue=11"])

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
        self.assertEqual(self.output_lines(), ["drift=false", "changed=true", "issue=11"])

    def test_outputs_are_added_to_the_file_not_written_over_it(self):
        self.outputs.write_text("earlier=1\n", encoding="utf-8")
        self.run_main()
        self.assertEqual(self.output_lines()[0], "earlier=1")
        self.assertEqual(len(self.output_lines()), 4)

    def test_the_report_and_outputs_are_optional_for_a_run_by_hand(self):
        self.add_drift()
        self.sides.write_app(self.root)
        stdout = StringIO()
        with patch.object(drift, "fetch", self.sides.fetch), redirect_stdout(stdout):
            self.assertEqual(drift.main(["--root", str(self.root)]), 0)
        self.assertIn("drift=true", stdout.getvalue())
        self.assertFalse(self.report.exists())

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
