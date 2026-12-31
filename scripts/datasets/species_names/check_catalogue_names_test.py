#!/usr/bin/env python3
"""Unit tests for check_catalogue_names.py (issue #5881).

Run: python3 scripts/datasets/species_names/check_catalogue_names_test.py

No test touches the network: the fetch functions are stubbed.
"""

import csv
import http.client
import importlib.util
import io
import json
import os
import socket
import tempfile
import unittest
import urllib.error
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
        # The accepted name first; with nothing there, the catalogue's own.
        self.assertEqual(asked, ["Octopus nova", "Octopus vulgaris"])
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


class FakeResponse:
    def __init__(self, payload):
        self._body = payload if isinstance(payload, bytes) else json.dumps(payload).encode("utf-8")

    def read(self):
        return self._body

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


def http_error(code):
    return urllib.error.HTTPError("http://x", code, "err", {}, io.BytesIO(b""))


class GetJsonTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.cache = os.path.join(self._tmp.name, "sub", "x.json")
        sleep = mock.patch.object(chk.time, "sleep")
        sleep.start()
        self.addCleanup(sleep.stop)

    def get(self, side_effect):
        with mock.patch.object(chk.urllib.request, "urlopen", side_effect=side_effect) as op:
            return chk._get_json("http://x", self.cache), op

    def test_fetches_then_reads_the_cache(self):
        data, op = self.get([FakeResponse({"a": 1})])
        self.assertEqual(data, {"a": 1})
        self.assertEqual(op.call_count, 1)
        data, op = self.get([])
        self.assertEqual(data, {"a": 1})
        self.assertEqual(op.call_count, 0)

    def test_404_is_cached_as_empty(self):
        data, op = self.get([http_error(404)])
        self.assertEqual(data, {})
        self.assertEqual(chk._get_json("http://x", self.cache), {})

    def test_retries_then_succeeds(self):
        data, op = self.get([http_error(503), urllib.error.URLError("down"), FakeResponse(b"nope"), FakeResponse({"ok": 1})])
        self.assertEqual(data, {"ok": 1})
        self.assertEqual(op.call_count, 4)

    def test_http_error_is_raised_after_the_last_retry(self):
        with self.assertRaises(urllib.error.HTTPError):
            self.get([http_error(500)] * chk._RETRIES)
        self.assertFalse(os.path.exists(self.cache))

    def test_network_error_is_raised_after_the_last_retry(self):
        with self.assertRaises(urllib.error.URLError):
            self.get([urllib.error.URLError("down")] * chk._RETRIES)


class FetchTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.work = self._tmp.name

    def stub(self, responses):
        """Patch `_get_json` so each call returns the next canned response
        (the real cache logic is covered by GetJsonTest)."""
        return mock.patch.object(chk, "_get_json", side_effect=responses)

    def test_gbif_match_asks_strictly_and_caches_by_name(self):
        with self.stub([{"matchType": "EXACT"}]) as get:
            self.assertEqual(chk.fetch_gbif_match("Octopus vulgaris", self.work), {"matchType": "EXACT"})
        url, cache = get.call_args[0]
        self.assertIn("/species/match?", url)
        self.assertIn("strict=true", url)
        self.assertIn("Octopus+vulgaris", url)
        self.assertTrue(cache.startswith(os.path.join(self.work, "gbif-match")))

    def test_gbif_vernacular_follows_pages_until_the_last(self):
        pages = [
            {"results": [{"vernacularName": "a"}, {"vernacularName": "b"}], "endOfRecords": False},
            {"results": [{"vernacularName": "c"}], "endOfRecords": True},
        ]
        with self.stub(pages) as get:
            got = chk.fetch_gbif_vernacular(7, self.work)
        self.assertEqual([r["vernacularName"] for r in got], ["a", "b", "c"])
        self.assertIn("offset=2", get.call_args_list[1][0][0])
        self.assertTrue(get.call_args_list[1][0][1].endswith("7-2.json"))

    def test_gbif_vernacular_stops_on_an_empty_page(self):
        pages = [{"results": [{"vernacularName": "a"}], "endOfRecords": False}, {"results": [], "endOfRecords": False}]
        with self.stub(pages) as get:
            got = chk.fetch_gbif_vernacular(7, self.work)
        self.assertEqual(len(got), 1)
        self.assertEqual(get.call_count, 2)

    def test_inat_takes_only_the_exact_species_name(self):
        data = {
            "results": [
                {"rank": "genus", "name": "Octopus vulgaris", "names": [{"name": "genus"}]},
                {"rank": "species", "name": "Octopus vulgaroides", "names": [{"name": "other"}]},
                {"rank": "species", "name": "octopus VULGARIS", "names": [{"name": "right"}]},
            ]
        }
        with mock.patch.object(chk, "_INAT_INTERVAL", 0), self.stub([data]):
            self.assertEqual(chk.fetch_inat_names("Octopus vulgaris", self.work), [{"name": "right"}])

    def test_inat_without_exact_match_or_names_is_empty(self):
        with mock.patch.object(chk, "_INAT_INTERVAL", 0), self.stub([{"results": []}, {"results": [{"rank": "species", "name": "A b"}]}]):
            self.assertEqual(chk.fetch_inat_names("A b", self.work), [])
            self.assertEqual(chk.fetch_inat_names("A b", self.work), [])

    def test_inat_waits_between_uncached_requests_only(self):
        with mock.patch.object(chk, "_INAT_INTERVAL", 5.0), mock.patch.object(
            chk.time, "monotonic", return_value=100.0
        ), mock.patch.object(chk.time, "sleep") as sleep, mock.patch.object(
            chk, "_last_inat", [99.0]
        ), self.stub([{"results": []}]):
            chk.fetch_inat_names("A b", self.work)
        sleep.assert_called_once_with(4.0)
        # A cached response makes no request, so there is no wait either.
        cache = os.path.join(self.work, "inat", f"{chk._digest('A b')}.json")
        os.makedirs(os.path.dirname(cache), exist_ok=True)
        with open(cache, "w", encoding="utf-8") as fh:
            fh.write("{}")
        with mock.patch.object(chk.time, "sleep") as sleep, self.stub([{"results": []}]):
            chk.fetch_inat_names("A b", self.work)
        sleep.assert_not_called()

    def test_wikidata_waits_for_uncached_batches(self):
        with mock.patch.object(chk, "_WIKIDATA_INTERVAL", 5.0), mock.patch.object(
            chk.time, "monotonic", return_value=100.0
        ), mock.patch.object(chk.time, "sleep") as sleep, mock.patch.object(
            chk, "_last_wikidata", [99.0]
        ), self.stub([{}]):
            self.assertEqual(chk.fetch_wikidata(["A b"], self.work), {})
        sleep.assert_called_once_with(4.0)

    def test_wikidata_query_is_sent_as_a_get_parameter(self):
        with mock.patch.object(chk, "_WIKIDATA_INTERVAL", 0), self.stub([{"results": {"bindings": []}}]) as get:
            chk.fetch_wikidata(["A b"], self.work)
        url, cache = get.call_args[0]
        self.assertTrue(url.startswith(chk.WIKIDATA_SPARQL + "?query="))
        self.assertIn("format=json", url)
        self.assertTrue(cache.startswith(os.path.join(self.work, "wikidata")))


class LoadTest(unittest.TestCase):
    def test_load_species_arb_and_locales(self):
        with tempfile.TemporaryDirectory() as tmp:
            species = os.path.join(tmp, "species.json")
            with open(species, "w", encoding="utf-8") as fh:
                json.dump({"species": [OCTOPUS]}, fh)
            arb_dir = os.path.join(tmp, "arb")
            os.makedirs(arb_dir)
            for locale in ("de", "xx"):
                with open(os.path.join(arb_dir, f"app_{locale}.arb"), "w", encoding="utf-8") as fh:
                    json.dump({"k": locale}, fh)
            self.assertEqual(chk.load_species(species), [OCTOPUS])
            self.assertEqual(chk.available_locales(arb_dir), ["de"])
            self.assertEqual(chk.load_arb("de", arb_dir), {"k": "de"})

    def test_load_species_leaves_groups_out(self):
        # A group ("Octopus") is no one species, so no source names it.
        group = {"id": "sp_group_octopus", "scientificName": None, "isGroup": True}
        with tempfile.TemporaryDirectory() as tmp:
            species = os.path.join(tmp, "species.json")
            with open(species, "w", encoding="utf-8") as fh:
                json.dump({"species": [OCTOPUS, group]}, fh)
            self.assertEqual(chk.load_species(species), [OCTOPUS])

    def test_counts_tiers_and_statuses(self):
        rows = [
            {"status": "same", "confidence": ""},
            {"status": "differs", "confidence": "high"},
            {"status": "differs", "confidence": "review"},
            {"status": "no_source", "confidence": ""},
        ]
        got = chk.counts(rows)
        self.assertEqual((got["same"], got["differs"], got["high"], got["review"], got["no_source"]), (1, 2, 1, 1, 1))


class MainTest(unittest.TestCase):
    def run_main(self, species, extra=()):
        arbs = {"de": {"species_common_octopus_name": "Gewoehnlicher Krake"}}
        match = {"matchType": "EXACT", "rank": "SPECIES", "status": "ACCEPTED", "usageKey": 5, "canonicalName": "Octopus vulgaris"}
        out = io.StringIO()
        with tempfile.TemporaryDirectory() as tmp:
            out_dir = os.path.join(tmp, "out")
            work = os.path.join(tmp, "work")
            with mock.patch.object(chk, "load_species", return_value=species), mock.patch.object(
                chk, "available_locales", return_value=["de"]
            ), mock.patch.object(chk, "load_arb", side_effect=lambda locale: arbs[locale]), mock.patch.object(
                chk, "fetch_gbif_match", return_value=match
            ), mock.patch.object(
                chk, "fetch_gbif_vernacular", return_value=[v("Gemeiner Krake", source=WORMS)]
            ), mock.patch.object(
                chk, "fetch_inat_names", return_value=[{"locale": "de", "name": "Gemeiner Krake", "position": 0}]
            ), mock.patch.object(chk, "fetch_wikidata", return_value={}), mock.patch("sys.stdout", out):
                code = chk.main(["--work", work, "--out", out_dir, *extra])
            with open(os.path.join(out_dir, "de.csv"), encoding="utf-8", newline="") as fh:
                rows = list(csv.reader(fh))
            with open(os.path.join(work, "matches.json"), encoding="utf-8") as fh:
                matches = json.load(fh)
        return code, rows, matches, out.getvalue()

    def test_writes_csv_matches_and_summary(self):
        code, rows, matches, printed = self.run_main([OCTOPUS])
        self.assertEqual(code, 0)
        self.assertEqual(
            rows[0],
            ["id", "scientificName", "englishName", "currentName", "sourceName", "status", "confidence", "sources",
             "flags"],
        )
        self.assertEqual(
            rows[1],
            ["sp_common_octopus", "Octopus vulgaris", "Common Octopus", "Gewoehnlicher Krake",
             "Gemeiner Krake", "differs", "high", "inat+gbif_curated", ""],
        )
        self.assertEqual(matches, {"synonyms": {}, "unmatched": {}})
        self.assertIn("de ", printed)
        self.assertIn("synonym matches: 0", printed)

    def test_limit_checks_only_the_first_species(self):
        other = dict(OCTOPUS, id="sp_other")
        _, rows, _, _ = self.run_main([OCTOPUS, other], ["--limit", "1"])
        self.assertEqual(len(rows), 2)

    def test_progress_is_printed_every_fifty_species(self):
        species = [dict(OCTOPUS, id=f"sp_{i}") for i in range(50)]
        _, _, _, printed = self.run_main(species)
        self.assertIn("species: 50 of 50", printed)


ORCA = {"id": "sp_orca", "commonName": "Orca", "scientificName": "Orcinus orca"}


class EnglishEqualCurrentNameTest(unittest.TestCase):
    """A current name that is the English word again (Orca, Zander) is a real
    name in many languages: sources that list it must confirm it."""

    def test_source_listing_the_english_word_confirms_it(self):
        gbif = [v("Orca", "spa", "a"), v("Orca", "spa", "b"), v("Espadarte", "spa", WORMS)]
        inat = [{"locale": "es", "name": "Orca", "position": 0}]
        row = chk.check_species(ORCA, {"key": 1}, gbif, inat, {"es": "Orca"})["es"]
        self.assertEqual((row["status"], row["sourceName"]), ("same", "Orca"))

    def test_only_source_is_the_english_word_is_same_not_no_source(self):
        row = chk.check_species(ORCA, {"key": 1}, [v("Orca", "spa")], [], {"es": "Orca"})["es"]
        self.assertEqual(row["status"], "same")

    def test_source_backing_the_english_word_demotes_a_suggestion(self):
        gbif = [v("Espadarte", "spa", WORMS)]
        inat = [{"locale": "es", "name": "Espadarte", "position": 0}]
        row = chk.check_species(ORCA, {"key": 1}, gbif, inat, {"es": "Orca"}, {"es": {"Orca"}})["es"]
        self.assertEqual((row["status"], row["confidence"]), ("differs", "review"))

    def test_other_locales_still_drop_the_english_word(self):
        gbif = [v("Orca", "deu", "a"), v("Orca", "deu", "b"), v("Schwertwal", "deu")]
        rows = chk.check_species(ORCA, {"key": 1}, gbif, [], {"de": "Schwertwal"})
        self.assertEqual(rows["de"]["status"], "same")


class ScriptTest(unittest.TestCase):
    """Arabic, Hebrew, Japanese and Chinese names must be in their own script;
    romanised names filed under those languages are not candidates."""

    def test_in_script(self):
        self.assertTrue(chk.in_script("هامور", "ar"))
        self.assertFalse(chk.in_script("Hamour", "ar"))
        self.assertTrue(chk.in_script("כריש ענק", "he"))
        self.assertFalse(chk.in_script("Karish anak", "he"))
        self.assertTrue(chk.in_script("マダコ", "ja"))
        self.assertTrue(chk.in_script("真蛸", "ja"))
        self.assertFalse(chk.in_script("Ma-dako tako", "ja"))
        self.assertTrue(chk.in_script("鲸鲨", "zh"))
        self.assertFalse(chk.in_script("Tofu sa", "zh"))
        self.assertTrue(chk.in_script("Hamour", "de"))

    def test_romanised_gbif_and_inat_names_are_dropped(self):
        gbif = [v("Hamour", "ara", "a"), v("Hamour", "ara", "b"), v("هامور", "ara")]
        inat = [{"locale": "ar", "name": "Hamrah", "position": 0}]
        self.assertEqual(chk.names_for(OCTOPUS, gbif, inat, {"ar"}), {"ar": "هامور"})

    def test_romanised_only_is_no_source(self):
        row = chk.check_species(OCTOPUS, {"key": 1}, [v("Hamour", "ara")], [], {"ar": "أخطبوط"})["ar"]
        self.assertEqual(row["status"], "no_source")

    def test_romanised_wikidata_names_are_dropped(self):
        got = chk.parse_wikidata([wd("A b", "ar", "Hamour"), wd("A b", "ar", "هامور")])
        self.assertEqual(got["A b"]["ar"], {"هامور"})

    def test_current_name_out_of_script_is_flagged(self):
        row = chk.check_species(OCTOPUS, {"key": 1}, [v("Samak el teen", "ara")], [], {"ar": "Samak el teen"})["ar"]
        self.assertEqual(row["flags"], "current_script")
        ok = chk.check_species(OCTOPUS, {"key": 1}, [], [], {"ar": "أخطبوط"})["ar"]
        self.assertEqual(ok["flags"], "")


class SharedHanTest(unittest.TestCase):
    """Rare characters both scripts use (outside GB2312, inside Big5) are not
    Traditional-only."""

    def test_simplified_names_with_shared_rare_characters_pass(self):
        for name in ("蓝点魟", "牛尾魟", "毛躄鱼", "蠵龟", "丝鳍拟花鮨"):
            self.assertFalse(chk.is_traditional(name), name)
        self.assertTrue(chk.is_traditional("章魚"))

    def test_traditional_current_zh_name_is_flagged(self):
        row = chk.check_species(OCTOPUS, {"key": 1}, [], [], {"zh": "北美河貍"})["zh"]
        self.assertEqual(row["flags"], "current_traditional")


class SynonymFallbackTest(unittest.TestCase):
    MATCH = {
        "matchType": "EXACT", "rank": "SPECIES", "status": "SYNONYM", "usageKey": 5,
        "acceptedUsageKey": 6, "species": "Octopus nova",
    }

    def run_synonym(self, inat_by_name, wikidata):
        arbs = {"de": {"species_common_octopus_name": "Alt"}}
        asked = []

        def inat(name, work):
            asked.append(name)
            return inat_by_name.get(name, [])

        with mock.patch.object(chk, "fetch_gbif_match", return_value=self.MATCH), mock.patch.object(
            chk, "fetch_gbif_vernacular", return_value=[v("Neu", source=WORMS)]
        ), mock.patch.object(chk, "fetch_inat_names", side_effect=inat), mock.patch.object(
            chk, "fetch_wikidata", return_value=wikidata
        ) as fw:
            rows, _, _ = chk.run_check([OCTOPUS], arbs, "unused")
        return rows["de"][0], asked, fw.call_args[0][0]

    def test_inat_falls_back_to_the_catalogue_name(self):
        names = {"Octopus vulgaris": [{"locale": "de", "name": "Neu", "position": 0}]}
        row, asked, _ = self.run_synonym(names, {})
        self.assertEqual(asked, ["Octopus nova", "Octopus vulgaris"])
        self.assertEqual(row["sources"], "inat+gbif_curated")

    def test_no_fallback_when_the_accepted_name_has_names(self):
        names = {"Octopus nova": [{"locale": "de", "name": "Neu", "position": 0}]}
        _, asked, _ = self.run_synonym(names, {})
        self.assertEqual(asked, ["Octopus nova"])

    def test_wikidata_is_asked_and_merged_for_both_names(self):
        row, _, wanted = self.run_synonym({}, {"Octopus vulgaris": {"de": {"Neu"}}})
        self.assertEqual(sorted(wanted), ["Octopus nova", "Octopus vulgaris"])
        self.assertEqual(row["sources"], "gbif_curated+wikidata")


class CacheResilienceTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.cache = os.path.join(self._tmp.name, "x.json")
        sleep = mock.patch.object(chk.time, "sleep")
        self.sleep = sleep.start()
        self.addCleanup(sleep.stop)

    def get(self, side_effect):
        with mock.patch.object(chk.urllib.request, "urlopen", side_effect=side_effect) as op:
            return chk._get_json("http://x", self.cache), op

    def test_truncated_cache_is_refetched(self):
        with open(self.cache, "w", encoding="utf-8") as fh:
            fh.write('{"a": ')
        data, op = self.get([FakeResponse({"a": 1})])
        self.assertEqual((data, op.call_count), ({"a": 1}, 1))
        with open(self.cache, encoding="utf-8") as fh:
            self.assertEqual(json.load(fh), {"a": 1})

    def test_write_leaves_no_temporary_files(self):
        self.get([FakeResponse({"a": 1})])
        self.assertEqual(os.listdir(self._tmp.name), ["x.json"])

    def test_failed_write_leaves_no_cache_file(self):
        with mock.patch.object(chk.json, "dump", side_effect=OSError("disk full")):
            with self.assertRaises(OSError):
                self.get([FakeResponse({"a": 1})])
        self.assertEqual(os.listdir(self._tmp.name), [])

    def test_failed_cleanup_still_raises_the_write_error(self):
        with mock.patch.object(chk.json, "dump", side_effect=OSError("disk full")), mock.patch.object(
            chk.os, "unlink", side_effect=OSError("busy")
        ):
            with self.assertRaisesRegex(OSError, "disk full"):
                self.get([FakeResponse({"a": 1})])

    def test_transient_read_errors_are_retried(self):
        errors = [
            http.client.IncompleteRead(b"x"),
            ConnectionResetError("reset"),
            socket.timeout("slow"),
            FakeResponse({"ok": 1}),
        ]
        data, op = self.get(errors)
        self.assertEqual((data, op.call_count), ({"ok": 1}, 4))

    def test_retry_after_is_honoured(self):
        error = urllib.error.HTTPError("http://x", 429, "slow down", {"Retry-After": "7"}, io.BytesIO(b""))
        self.get([error, FakeResponse({"ok": 1})])
        self.sleep.assert_called_once_with(7)

    def test_unparseable_retry_after_falls_back_to_backoff(self):
        error = urllib.error.HTTPError("http://x", 503, "busy", {"Retry-After": "soon"}, io.BytesIO(b""))
        self.get([error, FakeResponse({"ok": 1})])
        self.sleep.assert_called_once_with(2)


class SeparatorTest(unittest.TestCase):
    def test_list_separators_and_parenthesised_alternates(self):
        self.assertEqual(chk.normalise("美国短吻鳄、密河鳄"), "美国短吻鳄")
        self.assertEqual(chk.normalise("章鱼，真蛸"), "章鱼")
        self.assertEqual(chk.normalise("هامور، كشر"), "هامور")
        self.assertEqual(chk.normalise("krake; pulpo"), "Krake")
        self.assertEqual(chk.normalise("豹纹泽鳝（豹纹勾吻鯙）"), "豹纹泽鳝")
        self.assertEqual(chk.normalise("Gemeiner Krake (Mittelmeer)"), "Gemeiner Krake")
        self.assertEqual(chk.normalise("(nur Klammer)"), "(nur Klammer)")


class AccentOnlyTest(unittest.TestCase):
    def test_accent_only_difference_is_never_high(self):
        sig = {"inat": {"barbo indico"}, "gbif_curated": {"barbo indico"}, "wikidata": set()}
        self.assertEqual(chk.confidence("Barbo índico", "Barbo indico", sig)[0], "review")

    def test_accent_only_row_is_flagged(self):
        gbif = [v("Barbo indico", "spa", WORMS)]
        inat = [{"locale": "es", "name": "Barbo indico", "position": 0}]
        row = chk.check_species(OCTOPUS, {"key": 1}, gbif, inat, {"es": "Barbo índico"})["es"]
        self.assertEqual((row["status"], row["confidence"], row["flags"]), ("differs", "review", "accent_only"))


class HomonymMatchTest(unittest.TestCase):
    ELODEA = {
        "matchType": "HIGHERRANK", "rank": "PHYLUM", "status": "ACCEPTED", "usageKey": 7707728,
        "alternatives": [
            {"matchType": "EXACT", "rank": "SPECIES", "status": "ACCEPTED", "usageKey": 2865448,
             "canonicalName": "Elodea canadensis"},
            {"matchType": "EXACT", "rank": "SPECIES", "status": "SYNONYM", "usageKey": 8684406,
             "acceptedUsageKey": 2865448, "canonicalName": "Elodea canadensis"},
        ],
    }

    def test_single_accepted_exact_alternative_is_taken(self):
        got = chk.match_gbif(self.ELODEA)
        self.assertEqual(got, {"key": 2865448, "synonym": False, "name": "Elodea canadensis"})

    def test_two_accepted_alternatives_stay_unmatched(self):
        first = self.ELODEA["alternatives"][0]
        two = dict(self.ELODEA, alternatives=[first, dict(first, usageKey=9)])
        self.assertIsNone(chk.match_gbif(two))

    def test_fuzzy_alternatives_are_not_taken(self):
        fuzzy = dict(self.ELODEA, alternatives=[dict(self.ELODEA["alternatives"][0], matchType="FUZZY")])
        self.assertIsNone(chk.match_gbif(fuzzy))

    def test_match_asks_for_alternatives(self):
        with mock.patch.object(chk, "_get_json", return_value={}) as get:
            chk.fetch_gbif_match("Elodea canadensis", "unused")
        self.assertIn("verbose=true", get.call_args[0][0])


if __name__ == "__main__":
    unittest.main()
