#!/usr/bin/env python3
"""Unit tests for check_catalogue_names.py (issue #5881).

Run: python3 scripts/datasets/species_names/check_catalogue_names_test.py

No test touches the network: the fetch functions are stubbed.
"""

import importlib.util
import os
import unittest
from unittest import mock

_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "check_catalogue_names", os.path.join(_HERE, "check_catalogue_names.py")
)
chk = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(chk)

OCTOPUS = {"id": "sp_common_octopus", "commonName": "Common Octopus", "scientificName": "Octopus vulgaris"}
WORMS = "World Register of Marine Species"
COL = "Catalogue of Life"


def v(name, lang="deu", source=""):
    return {"vernacularName": name, "language": lang, "source": source}


class KeyMappingTest(unittest.TestCase):
    def test_arb_key(self):
        self.assertEqual(chk.arb_key("sp_common_octopus"), "species_common_octopus_name")

    def test_id_without_prefix(self):
        self.assertEqual(chk.arb_key("odd"), "species_odd_name")


class ClassifyTest(unittest.TestCase):
    def run_one(self, match, gbif, inat, current):
        return chk.check_species(OCTOPUS, match, gbif, inat, {"de": current})["de"]

    def test_same_ignores_case(self):
        row = self.run_one({"key": 1}, [v("gewöhnlicher krake")], [], "Gewöhnlicher Krake")
        self.assertEqual(row["status"], "same")

    def test_differs_reports_both(self):
        row = self.run_one({"key": 1}, [v("Gemeiner Krake")], [], "Gewöhnlicher Krake")
        self.assertEqual(row["status"], "differs")
        self.assertEqual(row["currentName"], "Gewöhnlicher Krake")
        self.assertEqual(row["sourceName"], "Gemeiner Krake")

    def test_no_source(self):
        row = self.run_one({"key": 1}, [v("Pulpo", lang="spa")], [], "Gewöhnlicher Krake")
        self.assertEqual(row["status"], "no_source")
        self.assertEqual(row["sourceName"], "")

    def test_no_gbif_match(self):
        row = self.run_one(None, [], [], "Gewöhnlicher Krake")
        self.assertEqual(row["status"], "no_gbif_match")

    def test_duplicates_of_english_and_scientific_are_dropped(self):
        gbif = [v("Common Octopus"), v("Octopus vulgaris"), v("Octopus vulgaris", source=WORMS)]
        row = self.run_one({"key": 1}, gbif, [], "Gewöhnlicher Krake")
        self.assertEqual(row["status"], "no_source")

    def test_duplicate_does_not_beat_real_name(self):
        gbif = [v("Common Octopus", source="a"), v("Common Octopus", source="b"), v("Gemeiner Krake")]
        row = self.run_one({"key": 1}, gbif, [], "x")
        self.assertEqual(row["sourceName"], "Gemeiner Krake")


class MatchTest(unittest.TestCase):
    def test_exact_accepted(self):
        got = chk.match_gbif({"matchType": "EXACT", "rank": "SPECIES", "status": "ACCEPTED", "usageKey": 7})
        self.assertEqual(got["key"], 7)
        self.assertFalse(got["synonym"])

    def test_synonym_uses_accepted_key(self):
        got = chk.match_gbif(
            {"matchType": "EXACT", "rank": "SPECIES", "status": "SYNONYM", "usageKey": 7, "acceptedUsageKey": 9}
        )
        self.assertEqual(got["key"], 9)
        self.assertTrue(got["synonym"])

    def test_rejects_fuzzy_genus_and_garbage(self):
        self.assertIsNone(chk.match_gbif({"matchType": "FUZZY", "rank": "SPECIES", "status": "ACCEPTED", "usageKey": 1}))
        self.assertIsNone(chk.match_gbif({"matchType": "EXACT", "rank": "GENUS", "status": "ACCEPTED", "usageKey": 1}))
        self.assertIsNone(chk.match_gbif({"matchType": "NONE"}))
        self.assertIsNone(chk.match_gbif([]))


class PickNameTest(unittest.TestCase):
    def test_inat_preferred_wins_when_gbif_lists_it(self):
        gbif = [v("Alpha", source="a"), v("Alpha", source="b"), v("Beta")]
        self.assertEqual(chk.pick_name(gbif, "beta"), "Beta")

    def test_most_datasets_win(self):
        gbif = [v("Alpha", source="a"), v("Beta", source="a"), v("Beta", source="b")]
        self.assertEqual(chk.pick_name(gbif, None), "Beta")

    def test_worms_before_col_before_other(self):
        self.assertEqual(chk.pick_name([v("Zed", source=COL), v("Yak", source=WORMS)], None), "Yak")
        self.assertEqual(chk.pick_name([v("Aaa", source="x"), v("Zed", source=COL)], None), "Zed")

    def test_alphabet_last(self):
        self.assertEqual(chk.pick_name([v("Beta", source="x"), v("Alpha", source="y")], None), "Alpha")

    def test_inat_alone_and_none(self):
        self.assertEqual(chk.pick_name([], "solo"), "Solo")
        self.assertIsNone(chk.pick_name([], None))

    def test_first_of_comma_list(self):
        self.assertEqual(chk.pick_name([v("krake, pulpo")], None), "Krake")


class RunCheckTest(unittest.TestCase):
    def test_run_with_stubbed_fetches(self):
        arbs = {"de": {"species_common_octopus_name": "Gewöhnlicher Krake"}}
        match = {"matchType": "EXACT", "rank": "SPECIES", "status": "ACCEPTED", "usageKey": 5}
        with mock.patch.object(chk, "fetch_gbif_match", return_value=match), mock.patch.object(
            chk, "fetch_gbif_vernacular", return_value=[v("Gemeiner Krake")]
        ), mock.patch.object(chk, "fetch_inat_names", return_value=[]):
            rows, synonyms = chk.run_check([OCTOPUS], arbs, "unused")
        self.assertEqual(rows["de"][0]["status"], "differs")
        self.assertEqual(synonyms, {})


if __name__ == "__main__":
    unittest.main()
