#!/usr/bin/env python3
"""Compares the built-in species catalogue's localized names with vernacular
names from GBIF, iNaturalist and Wikidata (issue #5881).

The catalogue (assets/data/species.json) keeps one English name per species;
its names in the other app languages live in the ARB files under
`species_<id without the sp_ prefix>_name` and were translated from the
English. This check looks each species up by its scientific name and picks
a source name per language with the same rule the species pack uses, so a
name the pack would show for an outside species is judged by the same
standard as the catalogue's own. `pick_name` and the GBIF and iNaturalist
reading start from names.py of submersion-app/species-pack; this copy adds
the checks below (script, Traditional Chinese, wider list separators, an
English-equal current name), which the pack does not have yet.

Per species and locale the check reports one status:

- same: the source name equals the current name (case ignored)
- differs: the source has a name and it differs from the current one
- no_source: the source has no name; the current name stays
- no_gbif_match: the scientific name has no exact GBIF species match
  (fuzzy matches are not taken; when GBIF stops at a higher rank because
  several authors' usages of the name compete, the single accepted exact
  species among its alternatives is taken)

A current name that is the English or scientific name again (Orca, Zander)
is still a real name in many languages, so for its own locale a source that
lists it confirms it; English duplicates are dropped only for other names.

Arabic, Hebrew, Japanese and Chinese source names with no character of that
script (romanised names such as "Hamour") are dropped before the pick.
Chinese: the app's is Simplified, so GBIF and plain-zh Wikidata names with
Traditional-only characters are dropped too (`is_traditional`, a Big5/GB2312
heuristic with an allowlist of rare characters both scripts use);
iNaturalist's zh-CN is Simplified already.

`flags` marks problems with the current name itself: current_script (not in
the locale's script), current_traditional (Traditional-only characters in
Chinese) and accent_only (the suggestion differs only in accents, which is
never rated high).

Each `differs` row also gets a confidence tier. Three sources are read
independently: (a) iNaturalist's preferred name, (b) GBIF names from curated
checklists only (WoRMS, Catalogue of Life), (c) Wikidata's label and
"taxon common name" (P1843) in the language, found by the taxon name (P225).
`sources` lists those that confirm the suggested name (case ignored, after
`normalise`):

- high: at least two sources confirm the suggestion and none confirms the
  current name; a candidate for an automatic correction
- review: anything else (fewer than two sources, a source that backs the
  current name, or a difference in accents only)

Nothing is written to the ARB files; the report is for a human to review.
GBIF vernacular names can be regional or plain wrong, so a suggestion is a
lead, not a correction.

Run: python3 scripts/datasets/species_names/check_catalogue_names.py \
         [--work <cache dir>] [--out <report dir>] [--limit N]

Network access is only in the `fetch_*` functions; the test file stubs them.
Re-running is cheap: every response is cached under the work folder. For a
species GBIF treats as a synonym, iNaturalist and Wikidata are also asked for
the catalogue's own name, since they may still file the species under it.
"""

import argparse
import csv
import hashlib
import http.client
import json
import os
import re
import sys
import tempfile
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request

_REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
_SPECIES = os.path.join(_REPO, "assets", "data", "species.json")
_ARB_DIR = os.path.join(_REPO, "lib", "l10n", "arb")

GBIF_API = "https://api.gbif.org/v1"
INAT_API = "https://api.inaturalist.org/v1"
WIKIDATA_SPARQL = "https://query.wikidata.org/sparql"
USER_AGENT = "submersion-species-name-check"

# App locale: (GBIF ISO 639-3 codes, iNaturalist locales in preference
# order). iNaturalist's plain `zh` is Traditional Chinese; the app's
# Chinese is Simplified, so only `zh-CN` is read for it.
LOCALES = {
    "ar": (("ara",), ("ar",)),
    "de": (("deu", "ger"), ("de",)),
    "es": (("spa",), ("es", "es-MX")),
    "fr": (("fra", "fre"), ("fr",)),
    "he": (("heb",), ("he", "iw")),
    "hu": (("hun",), ("hu",)),
    "it": (("ita",), ("it",)),
    "ja": (("jpn",), ("ja",)),
    "nl": (("nld", "dut"), ("nl",)),
    "pt": (("por",), ("pt", "pt-BR")),
    "zh": (("zho", "chi"), ("zh-CN",)),
}

# App locale: Wikidata language codes, preferred first. Chinese reads only
# the Simplified variants (plain `zh` labels are filtered like GBIF's).
WIKIDATA_LANGS = {
    "ar": ("ar",),
    "de": ("de",),
    "es": ("es",),
    "fr": ("fr",),
    "he": ("he",),
    "hu": ("hu",),
    "it": ("it",),
    "ja": ("ja",),
    "nl": ("nl",),
    "pt": ("pt", "pt-br"),
    "zh": ("zh-hans", "zh-cn", "zh-sg", "zh"),
}
_WIKIDATA_BATCH = 50
_WIKIDATA_INTERVAL = 2.0
_last_wikidata = [0.0]

STATUSES = ("same", "differs", "no_source", "no_gbif_match")
SOURCE_ORDER = ("inat", "gbif_curated", "wikidata")

_WORMS = "World Register of Marine Species"
_COL = "Catalogue of Life"

# iNaturalist asks for no more than about one request a second.
_INAT_INTERVAL = 1.0
_last_inat = [0.0]
_RETRIES = 4
_MAX_RETRY_AFTER = 120

# Name list separators: Latin, CJK and Arabic commas and semicolons.
_LIST_SEPARATORS = re.compile("[,\uff0c\u3001;\uff1b\u060c\u061b]")
# A trailing alternate in parentheses, ASCII or full-width.
_TRAILING_ALTERNATE = re.compile("\\s*[(\uff08][^()\uff08\uff09]*[)\uff09]\\s*$")

# App locale: the code point ranges of its script. A source name in one of
# these locales needs at least one character from them.
_HAN = ((0x3400, 0x4DBF), (0x4E00, 0x9FFF), (0xF900, 0xFAFF), (0x20000, 0x3134F))
_SCRIPTS = {
    "ar": ((0x0600, 0x06FF), (0x0750, 0x077F), (0x08A0, 0x08FF), (0xFB50, 0xFDFF), (0xFE70, 0xFEFF)),
    "he": ((0x0590, 0x05FF), (0xFB1D, 0xFB4F)),
    "ja": ((0x3040, 0x30FF), (0x31F0, 0x31FF), (0xFF66, 0xFF9F)) + _HAN,
    "zh": _HAN,
}

# Characters Big5 has and GB2312 lacks that Simplified Chinese uses as well
# (stingray, frogfish, sea bass and loggerhead turtle names).
_SHARED_HAN = frozenset("\u9b5f\u8e84\u9ba8\u8835")


def normalise(name):
    """The first name of a list (comma, semicolon, CJK or Arabic separators),
    without a trailing alternate in parentheses, trimmed, its first letter
    upper-cased (as the English name is built); empty when nothing is
    left."""
    first = _LIST_SEPARATORS.split(name or "")[0].strip()
    first = _TRAILING_ALTERNATE.sub("", first).strip() or first
    return first[:1].upper() + first[1:] if first else ""


def in_script(name, locale):
    """True when `name` has a character of `locale`'s script, or the locale
    has no script rule (Latin-script languages)."""
    ranges = _SCRIPTS.get(locale)
    if not ranges:
        return True
    return any(lo <= ord(char) <= hi for char in name or "" for lo, hi in ranges)


def fold_marks(text):
    """`text` case-folded and without accents or other combining marks."""
    decomposed = unicodedata.normalize("NFD", text or "")
    bare = "".join(char for char in decomposed if not unicodedata.combining(char))
    return unicodedata.normalize("NFC", bare).casefold()


def accent_only(current, suggestion):
    """True when the two names differ, but only in accents."""
    a, b = normalise(current), normalise(suggestion)
    return a.casefold() != b.casefold() and fold_marks(a) == fold_marks(b)


def _source_rank(source):
    source = source or ""
    if _WORMS in source:
        return 0
    if _COL in source:
        return 1
    return 2


def pick_name(gbif, inat_preferred):
    """One name from `gbif`, GBIF's vernacular names in one language
    (`vernacularName`, `source`), and iNaturalist's preferred name in that
    language: iNaturalist's when GBIF lists it too; else the name the most
    GBIF datasets list, ties to WoRMS, then Catalogue of Life, then the
    alphabet; else iNaturalist's alone. None when there is no name."""
    sources = {}
    spelled = {}
    for entry in gbif:
        name = normalise(entry.get("vernacularName"))
        if not name:
            continue
        key = name.casefold()
        spelled.setdefault(key, name)
        sources.setdefault(key, set()).add(entry.get("source") or "")
    preferred = normalise(inat_preferred)
    if preferred and preferred.casefold() in spelled:
        return spelled[preferred.casefold()]
    if spelled:
        best = min(
            spelled,
            key=lambda k: (-len(sources[k]), min(_source_rank(s) for s in sources[k]), spelled[k]),
        )
        return spelled[best]
    return preferred or None


def _inat_preferred(inat_names, locales, same=frozenset(), app_locale=None):
    for locale in locales:
        valid = [
            n
            for n in inat_names
            if n.get("locale") == locale
            and n.get("is_valid", True)
            and n.get("name")
            and normalise(n["name"]).casefold() not in same
            and in_script(normalise(n["name"]), app_locale)
        ]
        if valid:
            return min(valid, key=lambda n: n.get("position", 0))["name"]
    return None


def is_traditional(name):
    """True when `name` has a character only Traditional Chinese uses.

    The stdlib has no Traditional-to-Simplified table, so this uses the two
    legacy encodings: Big5 covers Traditional characters and GB2312
    Simplified ones, hence a character Big5 encodes and GB2312 does not is
    Traditional-only. Characters both share (and Simplified-only ones, which
    Big5 lacks) never trigger it, nor do the rare characters in
    `_SHARED_HAN`, which GB2312 lacks but Simplified Chinese uses too. A
    heuristic: a Traditional name made only of shared characters passes.
    """
    for char in name:
        if char in _SHARED_HAN:
            continue
        try:
            char.encode("gb2312")
            continue
        except UnicodeEncodeError:
            pass
        try:
            char.encode("big5")
        except UnicodeEncodeError:
            continue
        return True
    return False


def _same_names(candidate, keep=frozenset()):
    """The English and scientific names (case-folded), which are dropped as
    source names, except those in `keep` (a current name that is the
    English word again)."""
    return {
        (candidate.get("commonName") or "").casefold(),
        (candidate.get("scientificName") or "").casefold(),
    } - set(keep)


def _gbif_listed(gbif_results, locale, same):
    """GBIF's names in `locale`'s language, without English or scientific
    duplicates and, for Chinese, without Traditional-only names (the app's
    Chinese is Simplified; many GBIF datasets are Traditional)."""
    gbif_codes = LOCALES[locale][0]
    return [
        r
        for r in gbif_results
        if r.get("language") in gbif_codes
        and normalise(r.get("vernacularName")).casefold() not in same
        and in_script(normalise(r.get("vernacularName")), locale)
        and not (locale == "zh" and is_traditional(r.get("vernacularName") or ""))
    ]


def names_for(candidate, gbif_results, inat_names, locales=None, keep=frozenset()):
    """`candidate`'s names by app locale, without English, and without a
    name that is only its English or scientific name again (unless it is in
    `keep`)."""
    same = _same_names(candidate, keep)
    out = {}
    # Left out before choosing, so an English or scientific duplicate that
    # many sources list never wins and leaves the language with no name.
    for locale, (gbif_codes, inat_locales) in LOCALES.items():
        if locales is not None and locale not in locales:
            continue
        listed = _gbif_listed(gbif_results, locale, same)
        name = pick_name(listed, _inat_preferred(inat_names, inat_locales, same, locale))
        if name:
            out[locale] = name
    return out


def arb_key(species_id):
    """The ARB key of a species' name: `sp_common_octopus` becomes
    `species_common_octopus_name`."""
    stem = species_id[3:] if species_id.startswith("sp_") else species_id
    return f"species_{stem}_name"


def classify(current, source, matched=True):
    """The status of one species in one locale."""
    if not matched:
        return "no_gbif_match"
    if not source:
        return "no_source"
    if normalise(current).casefold() == normalise(source).casefold():
        return "same"
    return "differs"


def parse_wikidata(bindings):
    """Wikidata names from SPARQL result `bindings` (rows with `name`, `lang`
    and `text`): {taxon name: {locale: set of names}}. A row's language
    code is mapped to an app locale through WIKIDATA_LANGS, so Traditional
    Chinese variants (zh-hant, zh-tw, zh-hk) are ignored; plain `zh` text
    with Traditional-only characters is dropped. Names are `normalise`d."""
    by_lang = {}
    for locale, langs in WIKIDATA_LANGS.items():
        for lang in langs:
            by_lang[lang] = locale
    out = {}
    for row in bindings:
        try:
            taxon = row["name"]["value"]
            lang = row["lang"]["value"].lower()
            text = row["text"]["value"]
        except (KeyError, TypeError):
            continue
        locale = by_lang.get(lang)
        name = normalise(text)
        if not locale or not name or not in_script(name, locale):
            continue
        if locale == "zh" and is_traditional(name):
            continue
        out.setdefault(taxon, {}).setdefault(locale, set()).add(name)
    return out


def source_signals(species, locale, gbif_results, inat_names, wikidata_names, keep=frozenset()):
    """The names the three independent sources give `species` in `locale`,
    as case-folded sets: {"inat", "gbif_curated", "wikidata"}. English and
    scientific duplicates are dropped as in `names_for`."""
    same = _same_names(species, keep)
    inat = normalise(_inat_preferred(inat_names, LOCALES[locale][1], same, locale))
    curated = {
        normalise(r.get("vernacularName")).casefold()
        for r in _gbif_listed(gbif_results, locale, same)
        if _WORMS in (r.get("source") or "") or _COL in (r.get("source") or "")
    }
    wikidata = {
        n.casefold() for n in (wikidata_names or {}).get(locale, ()) if n.casefold() not in same
    }
    return {
        "inat": {inat.casefold()} if inat else set(),
        "gbif_curated": curated,
        "wikidata": wikidata,
    }


def confidence(current, suggestion, signals):
    """(tier, confirming sources) for a `differs` row. `high` when at least
    two sources confirm `suggestion`, none confirms `current` and they
    differ in more than accents; `review` otherwise. `signals` is the
    result of `source_signals`."""
    want = normalise(suggestion).casefold()
    have = normalise(current).casefold()
    confirming = [s for s in SOURCE_ORDER if want in signals.get(s, ())]
    backs_current = any(have in signals.get(s, ()) for s in SOURCE_ORDER)
    high = len(confirming) >= 2 and not backs_current and not accent_only(current, suggestion)
    return ("high" if high else "review"), confirming


def current_flags(current, locale, status, source):
    """Problems with the current name itself, "+"-joined (see the module
    docstring)."""
    flags = []
    if current and not in_script(current, locale):
        flags.append("current_script")
    if locale == "zh" and current and is_traditional(current):
        flags.append("current_traditional")
    if status == "differs" and accent_only(current, source):
        flags.append("accent_only")
    return "+".join(flags)


def check_species(species, gbif_match, gbif_results, inat_names, current_by_locale, wikidata_names=None):
    """One report row per locale for `species`. `gbif_match` is the
    result of `match_gbif` (None for no match); `current_by_locale` maps a
    locale to the species' ARB name; `wikidata_names` maps a locale to the
    Wikidata names of the species (see `parse_wikidata`)."""
    rows = {}
    for locale, current in current_by_locale.items():
        # The current name is kept even when it is the English word again,
        # so a source listing it confirms it.
        keep = {normalise(current).casefold()} if current else set()
        source = ""
        if gbif_match is not None:
            source = names_for(species, gbif_results, inat_names, {locale}, keep).get(locale, "")
        status = classify(current, source, gbif_match is not None)
        tier, confirming = "", []
        if status == "differs":
            signals = source_signals(species, locale, gbif_results, inat_names, wikidata_names, keep)
            tier, confirming = confidence(current, source, signals)
        rows[locale] = {
            "id": species["id"],
            "scientificName": species.get("scientificName", ""),
            "englishName": species.get("commonName", ""),
            "currentName": current,
            "sourceName": source,
            "status": status,
            "confidence": tier,
            "sources": "+".join(confirming),
            "flags": current_flags(current, locale, status, source),
        }
    return rows


def match_gbif(response):
    """Which GBIF species to read names from, from a `/species/match`
    response, or None. Only an exact match at species rank counts; ACCEPTED
    and DOUBTFUL read the matched species, a synonym its accepted species.
    `name` is the species whose names are read (the accepted name for a
    synonym), used to query iNaturalist.

    A HIGHERRANK answer (several authors' usages of the name compete, as for
    Elodea canadensis) is resolved when exactly one of its `alternatives`
    (asked for with verbose=true) is an exact, accepted species."""
    if not isinstance(response, dict):
        return None
    if response.get("matchType") == "HIGHERRANK":
        accepted = [
            a
            for a in response.get("alternatives") or []
            if isinstance(a, dict)
            and a.get("matchType") == "EXACT"
            and a.get("rank") == "SPECIES"
            and a.get("status") == "ACCEPTED"
        ]
        if len(accepted) != 1:
            return None
        response = accepted[0]
    if response.get("matchType") != "EXACT" or response.get("rank") != "SPECIES":
        return None
    status = response.get("status")
    if status in ("ACCEPTED", "DOUBTFUL"):
        key = response.get("usageKey")
        name = response.get("canonicalName") or response.get("species") or ""
    elif status == "SYNONYM":
        key = response.get("acceptedUsageKey")
        name = response.get("species") or ""
    else:
        return None
    if not isinstance(key, int) or not name:
        return None
    return {"key": key, "synonym": status == "SYNONYM", "name": name}


def describe_unmatched(response):
    """What GBIF answered for a species that ended up unmatched: the
    matchType, the status, and the species it suggests (a fuzzy match is
    not taken: it is a different spelling, to be judged by a person)."""
    if not isinstance(response, dict):
        return {"matchType": "", "status": "", "suggested": ""}
    return {
        "matchType": response.get("matchType") or "",
        "status": response.get("status") or "",
        "suggested": response.get("species") or response.get("scientificName") or "",
    }


# Failures worth another attempt: connection and read errors (including a
# read timeout, which is socket.timeout, an OSError, before Python 3.10), a
# truncated or garbled body.
_TRANSIENT = (OSError, http.client.HTTPException, ValueError)


def _read_cache(cache):
    """(True, data) for a readable cache file, else (False, None): a missing,
    truncated or garbled file is a miss and gets fetched again."""
    try:
        with open(cache, encoding="utf-8") as fh:
            return True, json.load(fh)
    except (OSError, ValueError):
        return False, None


def _write_cache(cache, data):
    """Writes `data` to a temporary file next to `cache`, then moves it into
    place, so an interrupted write never leaves a truncated cache file."""
    folder = os.path.dirname(cache) or "."
    os.makedirs(folder, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=folder, prefix=".", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, ensure_ascii=False)
        os.replace(tmp, cache)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def _retry_after(error, default):
    """The seconds an HTTP error's Retry-After header asks for (capped), or
    `default` when it has none in seconds."""
    headers = getattr(error, "headers", None) or {}
    try:
        return min(max(int(headers.get("Retry-After")), 0), _MAX_RETRY_AFTER)
    except (TypeError, ValueError):
        return default


def _get_json(url, cache):
    """`url` as JSON, read from `cache` when it is there. A 404 is cached as
    an empty object; other failures are retried, then raised."""
    found, data = _read_cache(cache)
    if found:
        return data
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    data = None
    for attempt in range(_RETRIES):
        wait = 2 ** (attempt + 1)
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                data = json.loads(response.read().decode("utf-8"))
            break
        except urllib.error.HTTPError as error:
            if error.code == 404:
                data = {}
                break
            if attempt == _RETRIES - 1:
                raise
            wait = _retry_after(error, wait)
        except _TRANSIENT:
            if attempt == _RETRIES - 1:
                raise
        time.sleep(wait)
    _write_cache(cache, data)
    return data


def _digest(text):
    return hashlib.sha1(text.encode("utf-8")).hexdigest()


def fetch_gbif_match(scientific_name, work):
    """GBIF's strict match of `scientific_name` (raw `/species/match`)."""
    query = urllib.parse.urlencode(
        {"name": scientific_name, "strict": "true", "rank": "SPECIES", "verbose": "true"}
    )
    cache = os.path.join(work, "gbif-match", f"{_digest(scientific_name)}.json")
    return _get_json(f"{GBIF_API}/species/match?{query}", cache)


def fetch_gbif_vernacular(key, work):
    """Every GBIF vernacular name of species `key`, page after page until
    GBIF reports the last."""
    results = []
    offset = 0
    while True:
        query = f"limit=1000&offset={offset}" if offset else "limit=1000"
        name = f"{key}-{offset}.json" if offset else f"{key}.json"
        data = _get_json(
            f"{GBIF_API}/species/{key}/vernacularNames?{query}",
            os.path.join(work, "vernacular", name),
        )
        page = data.get("results", [])
        results.extend(page)
        # An empty page that claims more would loop for ever: stop there.
        if data.get("endOfRecords", True) or not page:
            return results
        offset += len(page)


def fetch_inat_names(scientific_name, work):
    """iNaturalist's names of the species named exactly `scientific_name`
    (case ignored), or [] when it has none."""
    cache = os.path.join(work, "inat", f"{_digest(scientific_name)}.json")
    if not os.path.exists(cache):
        wait = _INAT_INTERVAL - (time.monotonic() - _last_inat[0])
        if wait > 0:
            time.sleep(wait)
        _last_inat[0] = time.monotonic()
    query = urllib.parse.urlencode(
        {"q": scientific_name, "rank": "species", "all_names": "true", "per_page": 10}
    )
    data = _get_json(f"{INAT_API}/taxa?{query}", cache)
    wanted = scientific_name.casefold()
    for taxon in data.get("results", []):
        if taxon.get("rank") == "species" and (taxon.get("name") or "").casefold() == wanted:
            return taxon.get("names") or []
    return []


def _sparql_literal(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def wikidata_query(taxon_names):
    """SPARQL for the labels and common names (P1843) of the taxon items
    whose taxon name (P225) is one of `taxon_names`."""
    langs = sorted({lang for langs in WIKIDATA_LANGS.values() for lang in langs})
    in_langs = ", ".join(_sparql_literal(lang) for lang in langs)
    values = " ".join(_sparql_literal(n) for n in taxon_names)
    return (
        "SELECT ?name ?lang ?text WHERE { "
        f"VALUES ?name {{ {values} }} "
        "?item wdt:P225 ?name . "
        "{ ?item rdfs:label ?text } UNION { ?item wdt:P1843 ?text } "
        "BIND(LANG(?text) AS ?lang) "
        f"FILTER(?lang IN ({in_langs})) }}"
    )


def fetch_wikidata(taxon_names, work):
    """Wikidata names of `taxon_names` in batches: the merged result of
    `parse_wikidata`. Every batch response is cached under the work folder;
    uncached requests are paced."""
    out = {}
    names = sorted(set(taxon_names))
    for start in range(0, len(names), _WIKIDATA_BATCH):
        batch = names[start : start + _WIKIDATA_BATCH]
        cache = os.path.join(work, "wikidata", f"{_digest(chr(10).join(batch))}.json")
        if not os.path.exists(cache):
            wait = _WIKIDATA_INTERVAL - (time.monotonic() - _last_wikidata[0])
            if wait > 0:
                time.sleep(wait)
            _last_wikidata[0] = time.monotonic()
        query = urllib.parse.urlencode({"query": wikidata_query(batch), "format": "json"})
        data = _get_json(f"{WIKIDATA_SPARQL}?{query}", cache)
        bindings = ((data or {}).get("results") or {}).get("bindings") or []
        for taxon, by_locale in parse_wikidata(bindings).items():
            merged = out.setdefault(taxon, {})
            for locale, found in by_locale.items():
                merged.setdefault(locale, set()).update(found)
    return out


def load_species(path=_SPECIES):
    """The catalogue's species. A group ("Turtle") is no one species, so no
    source names it and it is left out."""
    with open(path, encoding="utf-8") as fh:
        return [s for s in json.load(fh)["species"] if not s.get("isGroup")]


def available_locales(arb_dir=_ARB_DIR):
    """App locales with both an ARB file and a LOCALES entry."""
    return [
        locale
        for locale in LOCALES
        if os.path.exists(os.path.join(arb_dir, f"app_{locale}.arb"))
    ]


def load_arb(locale, arb_dir=_ARB_DIR):
    with open(os.path.join(arb_dir, f"app_{locale}.arb"), encoding="utf-8") as fh:
        return json.load(fh)


def run_check(species_list, arbs, work):
    """Rows by locale for every species, fetching through the `fetch_*`
    functions. Also returns the accepted names of species matched as
    synonyms, and GBIF's answer for the unmatched ones, both by species id."""
    rows = {locale: [] for locale in arbs}
    synonyms = {}
    unmatched = {}
    fetched = []
    for i, species in enumerate(species_list, 1):
        sci = species.get("scientificName") or ""
        response = fetch_gbif_match(sci, work) if sci else None
        match = match_gbif(response)
        if match is None:
            gbif, inat = [], []
            unmatched[species["id"]] = describe_unmatched(response)
        else:
            if match["synonym"]:
                synonyms[species["id"]] = match["name"]
            gbif = fetch_gbif_vernacular(match["key"], work)
            # iNaturalist usually files a synonym under its accepted name,
            # but not always: fall back to the catalogue's own name.
            inat = fetch_inat_names(match["name"], work)
            if not inat and _other_name(sci, match):
                inat = fetch_inat_names(sci, work)
        fetched.append((species, match, gbif, inat))
        if i % 50 == 0:
            print(f"species: {i} of {len(species_list)}", flush=True)
    wanted = []
    for species, match, _, _ in fetched:
        if match:
            wanted.append(match["name"])
            sci = species.get("scientificName") or ""
            if _other_name(sci, match):
                wanted.append(sci)
    wikidata = fetch_wikidata(wanted, work)
    for species, match, gbif, inat in fetched:
        current = {
            locale: arb.get(arb_key(species["id"]), "") for locale, arb in arbs.items()
        }
        wd = {}
        if match:
            # A synonym's Wikidata item may carry either name.
            names = [match["name"]]
            sci = species.get("scientificName") or ""
            if _other_name(sci, match):
                names.append(sci)
            for name in names:
                for locale, found in wikidata.get(name, {}).items():
                    wd[locale] = wd.get(locale, set()) | set(found)
        for locale, row in check_species(species, match, gbif, inat, current, wd).items():
            rows[locale].append(row)
    for locale in rows:
        rows[locale].sort(key=lambda r: r["id"])
    return rows, synonyms, unmatched


def _other_name(sci, match):
    """True when a synonym match's catalogue name `sci` differs from the
    accepted name, so it is worth a second lookup."""
    return bool(match["synonym"] and sci and sci.casefold() != match["name"].casefold())


def write_csv(path, rows):
    fields = [
        "id", "scientificName", "englishName", "currentName", "sourceName",
        "status", "confidence", "sources", "flags",
    ]
    with open(path, "w", encoding="utf-8", newline="") as fh:
        writer = csv.DictWriter(fh, fieldnames=fields, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def counts(rows):
    out = {status: 0 for status in STATUSES}
    out.update({"high": 0, "review": 0})
    for row in rows:
        out[row["status"]] += 1
        if row.get("confidence"):
            out[row["confidence"]] += 1
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument(
        "--work",
        default=os.path.join(tempfile.gettempdir(), "submersion-species-names"),
        help="cache folder for API responses",
    )
    parser.add_argument("--out", required=True, help="folder for the per-locale CSV files")
    parser.add_argument("--limit", type=int, default=0, help="check only the first N species")
    args = parser.parse_args(argv)

    species_list = load_species()
    if args.limit > 0:
        species_list = species_list[: args.limit]
    arbs = {locale: load_arb(locale) for locale in available_locales()}
    rows, synonyms, unmatched = run_check(species_list, arbs, args.work)

    os.makedirs(args.out, exist_ok=True)
    print("locale  same differs(high review) no_source no_gbif_match")
    for locale, locale_rows in rows.items():
        write_csv(os.path.join(args.out, f"{locale}.csv"), locale_rows)
        c = counts(locale_rows)
        print(
            f"{locale:6} {c['same']:5} {c['differs']:7} ({c['high']:4} {c['review']:4})"
            f" {c['no_source']:9} {c['no_gbif_match']:13}"
        )
    print(f"synonym matches: {len(synonyms)}")
    os.makedirs(args.work, exist_ok=True)
    with open(os.path.join(args.work, "matches.json"), "w", encoding="utf-8") as fh:
        json.dump(
            {"synonyms": synonyms, "unmatched": unmatched},
            fh, ensure_ascii=False, indent=1, sort_keys=True,
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
