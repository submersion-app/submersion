#!/usr/bin/env python3
"""Tests for reading and comparing the contract files of the drift check.

The tests of the run itself (the check, the report, the issue and the command
line) are in catalogue_contract_drift_run_test.py. No test touches the network.
"""

import json
import sys
import unittest
from pathlib import Path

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


def details(differences):
    return [(difference.detail, difference.ahead) for difference in differences]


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
        #
        # Nothing here pins a name, a position or a count: adding, moving or
        # removing a type is the app's business and must not fail this test.
        # The attribute keys fixture is written from the same enum, so every
        # type it names has to be among the names read.
        names = drift.equipment_type_names(
            (REPO_ROOT / drift.APP_ENUM_PATH).read_text(encoding="utf-8")
        )
        self.assertEqual(len(names), len(set(names)))
        fixture = REPO_ROOT / "test" / "fixtures" / "equipment_catalogue" / "attribute-keys.json"
        with_keys = json.loads(fixture.read_text(encoding="utf-8"))
        self.assertTrue(with_keys)
        self.assertEqual(sorted(set(with_keys) - set(names)), [])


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

    def test_a_name_listed_twice_is_reported_once(self):
        self.assertEqual(
            details(drift.compare_names(["tank", "kite", "kite"], ["tank", "scooter", "scooter"])),
            [
                ("`kite` is only in the app", APP),
                ("`scooter` is only in the catalogue", CATALOGUE),
            ],
        )

    def test_an_empty_name_is_shown_as_one(self):
        self.assertEqual(
            details(drift.compare_names(["", "tank"], ["tank"])),
            [('`""` is only in the app', APP)],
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

    def test_an_added_value_does_not_hide_another_order(self):
        # Reported alone, the order would turn up a week after the value was
        # copied, as a second round of the same fix.
        self.assertEqual(
            details(drift.compare_json({"choices": ["a", "b", "c"]}, {"choices": ["c", "a"]})),
            [
                ('`choices` has `"b"` only in the app', APP),
                ("`choices` holds the values both sides have in another order", UNCLEAR),
            ],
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

    def test_reordered_items_are_moved_not_added_on_each_side(self):
        # Both sides hold both items, so neither is ahead of the other.
        self.assertEqual(
            details(drift.compare_json([{"id": "x"}, {"id": "y"}], [{"id": "y"}, {"id": "x"}])),
            [("`[1]` is at `[0]` in the catalogue", UNCLEAR)],
        )

    def test_a_moved_item_beside_an_added_one_keeps_them_apart(self):
        app = {"records": [{"id": "a"}, {"id": "b"}, {"id": "new"}]}
        catalogue = {"records": [{"id": "b"}, {"id": "a"}]}
        self.assertEqual(
            details(drift.compare_json(app, catalogue)),
            [
                ("`records[1]` is at `records[0]` in the catalogue", UNCLEAR),
                ("`records[2]` is only in the app", APP),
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

    def test_a_key_that_is_not_a_plain_name_is_quoted_in_the_path(self):
        # An empty key used to read as the whole file, and a dot in a key as
        # one more level.
        self.assertEqual(
            details(drift.compare_json({"": 1, "t": {"": 1, "a.b": 1}}, {"": 2, "t": {}})),
            [
                ('`[""]` is `1` in the app and `2` in the catalogue', UNCLEAR),
                ('`t[""]` is only in the app', APP),
                ('`t["a.b"]` is only in the app', APP),
            ],
        )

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

    def test_a_byte_order_mark_is_a_byte_difference(self):
        # Refused as unreadable, a file that does differ would fail the run
        # every week and never reach the issue.
        (difference,) = drift.compare_bytes(b'{"a": 1}\n', b'\xef\xbb\xbf{"a": 1}\n')
        self.assertIn("same JSON", difference.detail)
        self.assertIn("byte order mark", difference.detail)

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

if __name__ == "__main__":
    unittest.main()
