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
        got = chk.match_gbif(
            {"matchType": "EXACT", "rank": "SPECIES", "status": "ACCEPTED", "usageKey": 7, "canonicalName": "A b"}
        )
        self.assertEqual(got["key"], 7)
        self.assertEqual(got["name"], "A b")
        self.assertFalse(got["synonym"])

    def test_synonym_uses_accepted_key(self):
        got = chk.match_gbif(
            {
                "matchType": "EXACT", "rank": "SPECIES", "status": "SYNONYM", "usageKey": 7,
                "acceptedUsageKey": 9, "canonicalName": "Old b", "species": "New b",
            }
        )
        self.assertEqual(got["key"], 9)
        self.assertEqual(got["name"], "New b")
        self.assertTrue(got["synonym"])

    def test_doubtful_is_read_like_accepted(self):
        got = chk.match_gbif(
            {"matchType": "EXACT", "rank": "SPECIES", "status": "DOUBTFUL", "usageKey": 4, "canonicalName": "D e"}
        )
        self.assertEqual(got["key"], 4)
        self.assertFalse(got["synonym"])

    def test_describe_unmatched_keeps_real_answer(self):
        got = chk.describe_unmatched(
            {"matchType": "FUZZY", "rank": "SPECIES", "status": "ACCEPTED", "species": "Carcharhinus perezii"}
        )
        self.assertEqual(got, {"matchType": "FUZZY", "status": "ACCEPTED", "suggested": "Carcharhinus perezii"})
        self.assertEqual(chk.describe_unmatched({"matchType": "NONE"})["matchType"], "NONE")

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


class ChineseTest(unittest.TestCase):
    def test_is_traditional(self):
        self.assertTrue(chk.is_traditional("章魚"))
        self.assertFalse(chk.is_traditional("章鱼"))
        self.assertFalse(chk.is_traditional("海龟"))

    def test_traditional_gbif_names_are_dropped_for_zh(self):
        gbif = [v("章魚", lang="zho", source="a"), v("章魚", lang="zho", source="b"), v("章鱼", lang="zho")]
        got = chk.names_for(OCTOPUS, gbif, [])
        self.assertEqual(got["zh"], "章鱼")

    def test_zh_falls_back_to_inat_when_gbif_is_all_traditional(self):
        gbif = [v("章魚", lang="zho")]
        inat = [{"locale": "zh-CN", "name": "普通章鱼", "position": 0}]
        self.assertEqual(chk.names_for(OCTOPUS, gbif, inat)["zh"], "普通章鱼")


def wd(taxon, lang, text):
    return {"name": {"value": taxon}, "lang": {"value": lang}, "text": {"value": text}}


class WikidataParseTest(unittest.TestCase):
    def test_label_and_common_names_by_locale(self):
        got = chk.parse_wikidata(
            [
                wd("Octopus vulgaris", "de", "Gemeiner Krake"),
                wd("Octopus vulgaris", "de", "gewoehnlicher krake, Pulpo"),
                wd("Octopus vulgaris", "fr", "Poulpe commun"),
                wd("Octopus vulgaris", "sv", "Vanlig bläckfisk"),
            ]
        )
        self.assertEqual(
            got["Octopus vulgaris"],
            {"de": {"Gemeiner Krake", "Gewoehnlicher krake"}, "fr": {"Poulpe commun"}},
        )

    def test_chinese_variants(self):
        got = chk.parse_wikidata(
            [
                wd("A b", "zh-hans", "章鱼"),
                wd("A b", "zh-cn", "真章鱼"),
                wd("A b", "zh-hant", "章魚"),
                wd("A b", "zh-tw", "章魚"),
                wd("A b", "zh-hk", "八爪魚"),
                wd("A b", "zh", "章魚"),
            ]
        )
        self.assertEqual(got["A b"]["zh"], {"章鱼", "真章鱼"})

    def test_malformed_rows_are_skipped(self):
        self.assertEqual(chk.parse_wikidata([{}, {"name": {"value": "A b"}}, wd("A b", "de", "")]), {})

    def test_latin_label_is_ignored_by_signals(self):
        names = chk.parse_wikidata([wd("Octopus vulgaris", "de", "Octopus vulgaris")])
        sig = chk.source_signals(OCTOPUS, "de", [], [], names["Octopus vulgaris"])
        self.assertEqual(sig["wikidata"], set())

    def test_query_lists_names_and_languages(self):
        query = chk.wikidata_query(["Octopus vulgaris", 'Odd "x"'])
        self.assertIn('"Octopus vulgaris"', query)
        self.assertIn('"Odd \\"x\\""', query)
        self.assertIn('"zh-hans"', query)
        self.assertNotIn("zh-hant", query)

    def test_fetch_wikidata_batches_and_merges(self):
        rows = {"results": {"bindings": [wd("A b", "de", "Alpha")]}}
        more = {"results": {"bindings": [wd("A b", "de", "Beta"), wd("C d", "fr", "Gamma")]}}
        with mock.patch.object(chk, "_WIKIDATA_BATCH", 1), mock.patch.object(
            chk, "_WIKIDATA_INTERVAL", 0
        ), mock.patch.object(chk, "_get_json", side_effect=[rows, more]) as get:
            got = chk.fetch_wikidata(["A b", "C d", "A b"], "unused")
        self.assertEqual(get.call_count, 2)
        self.assertEqual(got, {"A b": {"de": {"Alpha", "Beta"}}, "C d": {"fr": {"Gamma"}}})


class ConfidenceTest(unittest.TestCase):
    def signals(self, inat=(), curated=(), wikidata=()):
        return {"inat": set(inat), "gbif_curated": set(curated), "wikidata": set(wikidata)}

    def test_two_sources_are_high(self):
        tier, src = chk.confidence("Alt", "Neu", self.signals(inat=["neu"], wikidata=["neu"]))
        self.assertEqual((tier, src), ("high", ["inat", "wikidata"]))

    def test_one_source_is_review(self):
        tier, src = chk.confidence("Alt", "Neu", self.signals(curated=["neu"]))
        self.assertEqual((tier, src), ("review", ["gbif_curated"]))

    def test_no_source_is_review(self):
        self.assertEqual(chk.confidence("Alt", "Neu", self.signals()), ("review", []))

    def test_source_backing_current_name_demotes(self):
        sig = self.signals(inat=["neu"], curated=["neu"], wikidata=["alt"])
        self.assertEqual(chk.confidence("Alt", "Neu", sig)[0], "review")

    def test_comparison_ignores_case(self):
        sig = self.signals(inat=["gemeiner krake"], curated=["gemeiner krake"])
        self.assertEqual(chk.confidence("x", "Gemeiner Krake", sig)[0], "high")

    def test_signals_use_curated_gbif_only(self):
        gbif = [v("Krake", source="Some Dataset"), v("Pulpo", source=WORMS), v("Oktopus", source=COL)]
        sig = chk.source_signals(OCTOPUS, "de", gbif, [], {"de": {"Tintenfisch"}})
        self.assertEqual(sig["gbif_curated"], {"pulpo", "oktopus"})
        self.assertEqual(sig["wikidata"], {"tintenfisch"})

    def test_row_gets_tier_only_when_it_differs(self):
        gbif = [v("Gemeiner Krake", source=WORMS)]
        inat = [{"locale": "de", "name": "Gemeiner Krake", "position": 0}]
        rows = chk.check_species(
            OCTOPUS, {"key": 1}, gbif, inat, {"de": "Alt"}, {"de": {"Gemeiner Krake"}}
        )
        self.assertEqual(rows["de"]["confidence"], "high")
        self.assertEqual(rows["de"]["sources"], "inat+gbif_curated+wikidata")
        same = chk.check_species(OCTOPUS, {"key": 1}, gbif, inat, {"de": "Gemeiner Krake"})
        self.assertEqual((same["de"]["confidence"], same["de"]["sources"]), ("", ""))
        none = chk.check_species(OCTOPUS, None, [], [], {"de": "Alt"})
        self.assertEqual(none["de"]["confidence"], "")


class RunCheckTest(unittest.TestCase):
    def test_synonym_queries_inat_with_accepted_name(self):
        arbs = {"de": {"species_common_octopus_name": "x"}}
        match = {
            "matchType": "EXACT", "rank": "SPECIES", "status": "SYNONYM", "usageKey": 5,
            "acceptedUsageKey": 6, "species": "Octopus nova",
        }
        asked = []
        with mock.patch.object(chk, "fetch_gbif_match", return_value=match), mock.patch.object(
            chk, "fetch_gbif_vernacular", return_value=[]
        ), mock.patch.object(chk, "fetch_wikidata", return_value={}), mock.patch.object(
            chk, "fetch_inat_names", side_effect=lambda n, w: asked.append(n) or []
        ):
            _, synonyms, _ = chk.run_check([OCTOPUS], arbs, "unused")
        self.assertEqual(asked, ["Octopus nova"])
        self.assertEqual(synonyms, {"sp_common_octopus": "Octopus nova"})

    def test_unmatched_is_recorded(self):
        arbs = {"de": {}}
        with mock.patch.object(
            chk, "fetch_gbif_match", return_value={"matchType": "FUZZY", "status": "ACCEPTED"}
        ), mock.patch.object(chk, "fetch_wikidata", return_value={}):
            rows, _, unmatched = chk.run_check([OCTOPUS], arbs, "unused")
        self.assertEqual(rows["de"][0]["status"], "no_gbif_match")
        self.assertEqual(unmatched["sp_common_octopus"]["matchType"], "FUZZY")

    def test_run_with_stubbed_fetches(self):
        arbs = {"de": {"species_common_octopus_name": "Gewöhnlicher Krake"}}
        match = {"matchType": "EXACT", "rank": "SPECIES", "status": "ACCEPTED", "usageKey": 5, "canonicalName": "Octopus vulgaris"}
        with mock.patch.object(chk, "fetch_gbif_match", return_value=match), mock.patch.object(
            chk, "fetch_gbif_vernacular", return_value=[v("Gemeiner Krake")]
        ), mock.patch.object(chk, "fetch_inat_names", return_value=[]), mock.patch.object(
            chk, "fetch_wikidata", return_value={"Octopus vulgaris": {"de": {"Gemeiner Krake"}}}
        ):
            rows, synonyms, unmatched = chk.run_check([OCTOPUS], arbs, "unused")
        self.assertEqual(rows["de"][0]["status"], "differs")
        # GBIF's source is not curated and iNaturalist has nothing: only
        # Wikidata confirms.
        self.assertEqual(rows["de"][0]["confidence"], "review")
        self.assertEqual(rows["de"][0]["sources"], "wikidata")
        self.assertEqual(synonyms, {})
        self.assertEqual(unmatched, {})


if __name__ == "__main__":
    unittest.main()
