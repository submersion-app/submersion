#!/usr/bin/env python3
"""Generate the country name table the app resolves site countries with.

    python3 scripts/datasets/geography/generate_country_names.py

A dive site's country is free text: typed by the diver, imported, or filled
by reverse geocoding, often in the local language. To put a flag beside it
(issue #4426) the app maps that text to an ISO 3166-1 alpha-2 code through
the table this script writes to lib/core/geography/country_names.generated.dart.

The names come from CLDR (Unicode licence), pinned to CLDR_VERSION:

- every territory name in the app's twelve place-name languages, including
  CLDR's short and variant forms ("UK", "Mexique");
- each country's own name in its official languages (from territoryInfo),
  so "República Dominicana" and Arabic "مصر" resolve. A language CLDR ships
  no locale data for is skipped.

Only assigned country codes are kept: those with both an alpha-3 code and an
ISO numeric code below 900 (900-999 is private use). A name that two
countries share after folding is dropped, because no flag beats a wrong one.

The fold mirrors `normalize` in lib/core/text/fuzzy_match.dart (trim,
lowercase, strip the same diacritics) and also drops periods; the Dart side
folds a stored country the same way before looking it up, and a Dart test
checks the two agree.

It also writes lib/core/geography/country_display_names.generated.dart: each
country's plain CLDR name in every place-name language but English, so the
country fields can suggest names in the diver's place-name language
(issue #5019). English suggestions keep the app's own list
(isoCountryNames), so the English names go in a map of their own, for the
places that name a country from its code: that list leaves out territories
such as Greenland (issue #6007). Kosovo is named too, in every language; its
code is only user-assigned, so the lookup table leaves it out.
"""

from __future__ import annotations

import json
import os
import urllib.request

CLDR_VERSION = "49.0.0"
_BASE_URL = (
    "https://raw.githubusercontent.com/unicode-org/cldr-json/"
    f"{CLDR_VERSION}/cldr-json/"
)
# The app's place-name languages, as PlaceNameLanguage.supportedCodes lists
# them in lib/core/constants/place_name_language.dart.
PLACE_NAME_LANGUAGES = (
    "en", "es", "fr", "de", "it", "nl", "pt", "hu", "ar", "he", "zh", "ja",
)
# The languages the suggestion names are written in: English suggestions
# come from the app's own list (isoCountryNames).
DISPLAY_LANGUAGES = tuple(code for code in PLACE_NAME_LANGUAGES if code != "en")
# Codes that are named although ISO 3166-1 has not assigned them: XK is the
# user-assigned code in common use for Kosovo.
NAMED_UNASSIGNED_CODES = frozenset({"XK"})
_OFFICIAL_STATUSES = {"official", "de_facto_official", "official_regional"}
# Folded names CLDR maps to one country that people commonly use for
# another: plain "Congo" is as often the Democratic Republic (CD) as the
# Republic (CG), which CLDR gives it to. No flag beats a wrong one.
DENIED_NAMES = frozenset({"congo"})
_ALT_SUFFIXES = ("-alt-short", "-alt-variant")

_REPO = os.path.dirname(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
)
OUTPUT_PATH = os.path.join(
    _REPO, "lib", "core", "geography", "country_names.generated.dart"
)
DISPLAY_OUTPUT_PATH = os.path.join(
    _REPO, "lib", "core", "geography", "country_display_names.generated.dart"
)

# Mirrors _diacriticMap in lib/core/text/fuzzy_match.dart (#4498 widened it
# to Latin Extended-A and spelled out ß, æ, œ, þ and ð).
_DIACRITICS = {
    0xDF: "ss", 0xE0: "a", 0xE1: "a", 0xE2: "a", 0xE3: "a", 0xE4: "a",
    0xE5: "a", 0xE6: "ae", 0xE7: "c", 0xE8: "e", 0xE9: "e", 0xEA: "e",
    0xEB: "e", 0xEC: "i", 0xED: "i", 0xEE: "i", 0xEF: "i", 0xF0: "d",
    0xF1: "n", 0xF2: "o", 0xF3: "o", 0xF4: "o", 0xF5: "o", 0xF6: "o",
    0xF8: "o", 0xF9: "u", 0xFA: "u", 0xFB: "u", 0xFC: "u", 0xFD: "y",
    0xFE: "th", 0xFF: "y", 0x101: "a", 0x103: "a", 0x105: "a", 0x107: "c",
    0x109: "c", 0x10B: "c", 0x10D: "c", 0x10F: "d", 0x111: "d", 0x113: "e",
    0x115: "e", 0x117: "e", 0x119: "e", 0x11B: "e", 0x11D: "g", 0x11F: "g",
    0x121: "g", 0x123: "g", 0x125: "h", 0x127: "h", 0x129: "i", 0x12B: "i",
    0x12D: "i", 0x12F: "i", 0x131: "i", 0x133: "ij", 0x135: "j", 0x137: "k",
    0x138: "k", 0x13A: "l", 0x13C: "l", 0x13E: "l", 0x140: "l", 0x142: "l",
    0x144: "n", 0x146: "n", 0x148: "n", 0x149: "n", 0x14B: "n", 0x14D: "o",
    0x14F: "o", 0x151: "o", 0x153: "oe", 0x155: "r", 0x157: "r", 0x159: "r",
    0x15B: "s", 0x15D: "s", 0x15F: "s", 0x161: "s", 0x163: "t", 0x165: "t",
    0x167: "t", 0x169: "u", 0x16B: "u", 0x16D: "u", 0x16F: "u", 0x171: "u",
    0x173: "u", 0x175: "w", 0x177: "y", 0x17A: "z", 0x17C: "z", 0x17E: "z",
    0x17F: "s", 0x219: "s", 0x21B: "t",
}


# Punctuation people type in more than one way, mirrored by _punctuation in
# lib/core/geography/country_code.dart: a typed straight apostrophe finds
# CLDR's curly one ("Cote d'Ivoire"), and a hyphen or dash reads as a space
# ("Guinea Bissau", "Timor Leste").
_PUNCTUATION = {
    "’": "'", "‘": "'", "ʼ": "'", "`": "'",
    "-": " ", "‐": " ", "‑": " ", "–": " ",
}


def _is_combining_mark(ch: str) -> bool:
    return 0x300 <= ord(ch) <= 0x36F


def fold(text: str) -> str:
    """The lookup key for [text], as countryLookupKey in Dart builds it.

    The Dart text fold (trim, lowercase, common diacritics), then periods
    removed, apostrophes made straight, hyphens and dashes read as spaces,
    "&" read as "and", runs of whitespace collapsed to one space,
    and a leading "the " dropped: "The Bahamas", "Trinidad & Tobago" and
    "Trinidad and Tobago" all find their country.
    """
    folded = "".join(_DIACRITICS.get(ord(ch), ch) for ch in text.strip().lower())
    # Decomposed accents ("e" + U+0301) drop their mark, as normalize drops
    # them, and apostrophes and dashes fold to one form each.
    folded = "".join(
        _PUNCTUATION.get(ch, ch)
        for ch in folded
        if not _is_combining_mark(ch)
    )
    folded = folded.replace(".", "").replace("&", " and ")
    folded = " ".join(folded.split())
    return folded[4:] if folded.startswith("the ") else folded


def _is_assigned(entry: dict) -> bool:
    numeric = entry.get("_numeric", "")
    return bool(entry.get("_alpha3")) and numeric.isdigit() and int(numeric) < 900


def assigned_codes(code_mappings: dict, deprecated=frozenset()) -> set[str]:
    """The alpha-2 codes CLDR maps to a current country.

    [deprecated] holds the withdrawn codes (CLDR's territoryAlias: YU, ZR,
    SU and the like), which keep their old numeric and alpha-3 codes.
    """
    return {
        code
        for code, entry in code_mappings.items()
        if len(code) == 2
        and code.isalpha()
        and code not in deprecated
        and _is_assigned(entry)
    }


def alpha3_map(code_mappings: dict, deprecated=frozenset()) -> dict[str, str]:
    """Alpha-3 to alpha-2, for assigned codes only."""
    assigned = assigned_codes(code_mappings, deprecated)
    return {code_mappings[code]["_alpha3"]: code for code in assigned}


def names_from_locale(
    territories: dict, assigned: set[str], only: set[str] | None = None
) -> list[tuple[str, str]]:
    """(name, code) pairs from one locale's territory names.

    [only] limits the result to those codes: a country's own-language name is
    taken from that language's locale, and nothing else in it.
    """
    pairs = []
    for key, name in territories.items():
        code = key
        for suffix in _ALT_SUFFIXES:
            if key.endswith(suffix):
                code = key[: -len(suffix)]
        if code not in assigned or (only is not None and code not in only):
            continue
        pairs.append((name, code))
    return pairs


def display_names(territories: dict, assigned: set[str]) -> dict[str, str]:
    """Code to the locale's plain name, for the assigned codes and
    NAMED_UNASSIGNED_CODES.

    The short and variant forms ("UK") are left out: a suggestion offers the
    name a diver would write in full.
    """
    return {
        code: name
        for code, name in territories.items()
        if (code in assigned or code in NAMED_UNASSIGNED_CODES) and name.strip()
    }


def official_languages(territory_info: dict) -> dict[str, set[str]]:
    """Each language mapped to the territories where it is official."""
    result: dict[str, set[str]] = {}
    for code, info in territory_info.items():
        for language, details in info.get("languagePopulation", {}).items():
            if details.get("_officialStatus") in _OFFICIAL_STATUSES:
                result.setdefault(language, set()).add(code)
    return result


def build_table(pairs, denied=frozenset(), codes=frozenset()) -> dict[str, str]:
    """Folded name to code, dropping blank names and any name two codes share.

    [denied] holds folded names CLDR gives one country but people use for
    more than one (DENIED_NAMES), which are dropped too. [codes] holds every
    assigned alpha-2 and alpha-3 code, folded: the app reads such text as a
    code before it looks at names, so a name that folds to one (Spanish
    CLDR's "RU" for the UK) could never match and is dropped.
    """
    table: dict[str, str] = {}
    ambiguous: set[str] = set(denied) | set(codes)
    for name, code in pairs:
        key = fold(name)
        if not key or key in ambiguous:
            continue
        if key in table and table[key] != code:
            del table[key]
            ambiguous.add(key)
            continue
        table[key] = code
    return table


def _dart_string(value: str) -> str:
    return "'" + value.replace("\\", "\\\\").replace("'", "\\'").replace("$", "\\$") + "'"


def render_dart(
    names: dict[str, str],
    alpha3: dict[str, str],
    assigned: set[str],
    version: str,
) -> str:
    """The Dart source of the generated table, sorted so reruns diff cleanly."""
    lines = [
        "// GENERATED FILE. Do not edit by hand.",
        "// Generated by scripts/datasets/geography/generate_country_names.py from",
        f"// CLDR {version} (Unicode licence). Rerun the script to update it.",
        "",
        "/// Folded country name to ISO 3166-1 alpha-2 code (issue #4426).",
        "const Map<String, String> cldrCountryNameCodes = {",
    ]
    lines += [f"  {_dart_string(k)}: {_dart_string(v)}," for k, v in sorted(names.items())]
    lines += [
        "};",
        "",
        "/// ISO 3166-1 alpha-3 code to alpha-2 code, for assigned countries.",
        "const Map<String, String> alpha3ToAlpha2 = {",
    ]
    lines += [f"  {_dart_string(k)}: {_dart_string(v)}," for k, v in sorted(alpha3.items())]
    lines += [
        "};",
        "",
        "/// Every assigned ISO 3166-1 alpha-2 code.",
        "const Set<String> assignedAlpha2Codes = {",
    ]
    lines += [f"  {_dart_string(code)}," for code in sorted(assigned)]
    lines += ["};", ""]
    return "\n".join(lines)


def render_display_dart(
    names: dict[str, dict[str, str]], english: dict[str, str], version: str
) -> str:
    """The Dart source of the display names, sorted so reruns diff cleanly."""
    lines = [
        "// GENERATED FILE. Do not edit by hand.",
        "// Generated by scripts/datasets/geography/generate_country_names.py from",
        f"// CLDR {version} (Unicode licence). Rerun the script to update it.",
        "",
        "/// Place-name language code to each country's CLDR name in that",
        "/// language, keyed by ISO 3166-1 alpha-2 code (issue #5019). English is",
        "/// absent: its suggestions come from isoCountryNames.",
        "const Map<String, Map<String, String>> cldrCountryDisplayNames = {",
    ]
    for language, by_code in sorted(names.items()):
        lines.append(f"  {_dart_string(language)}: {{")
        lines += [
            f"    {_dart_string(code)}: {_dart_string(name)},"
            for code, name in sorted(by_code.items())
        ]
        lines.append("  },")
    lines += [
        "};",
        "",
        "/// Each country's English CLDR name by ISO 3166-1 alpha-2 code, the",
        "/// territories isoCountryNames leaves out included (issue #6007).",
        "const Map<String, String> cldrEnglishCountryNames = {",
    ]
    lines += [
        f"  {_dart_string(code)}: {_dart_string(name)},"
        for code, name in sorted(english.items())
    ]
    lines += ["};", ""]
    return "\n".join(lines)


def _write(path: str, source: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as out:
        out.write(source)


def _fetch(path: str) -> dict:
    with urllib.request.urlopen(_BASE_URL + path, timeout=60) as response:
        return json.load(response)


def _territories(locale: str) -> dict:
    data = _fetch(f"cldr-localenames-full/main/{locale}/territories.json")
    return data["main"][locale]["localeDisplayNames"]["territories"]


def main() -> None:
    code_mappings = _fetch("cldr-core/supplemental/codeMappings.json")[
        "supplemental"
    ]["codeMappings"]
    deprecated = set(
        _fetch("cldr-core/supplemental/aliases.json")["supplemental"]["metadata"][
            "alias"
        ]["territoryAlias"]
    )
    assigned = assigned_codes(code_mappings, deprecated)
    available = set(
        _fetch("cldr-core/availableLocales.json")["availableLocales"]["full"]
    )
    pairs = []
    shown: dict[str, dict[str, str]] = {}
    english: dict[str, str] = {}
    for language in PLACE_NAME_LANGUAGES:
        territories = _territories(language)
        pairs += names_from_locale(territories, assigned)
        if language in DISPLAY_LANGUAGES:
            shown[language] = display_names(territories, assigned)
        else:
            english = display_names(territories, assigned)
    territory_info = _fetch("cldr-core/supplemental/territoryInfo.json")[
        "supplemental"
    ]["territoryInfo"]
    for language, codes in sorted(official_languages(territory_info).items()):
        if language in PLACE_NAME_LANGUAGES or language not in available:
            continue
        pairs += names_from_locale(_territories(language), assigned, only=codes)
    alpha3 = alpha3_map(code_mappings, deprecated)
    table = build_table(
        pairs,
        denied=DENIED_NAMES,
        codes={fold(code) for code in [*assigned, *alpha3]},
    )
    source = render_dart(
        table, alpha3, assigned, CLDR_VERSION
    )
    _write(OUTPUT_PATH, source)
    _write(DISPLAY_OUTPUT_PATH, render_display_dart(shown, english, CLDR_VERSION))
    print(f"wrote {len(table)} names for {len(assigned)} codes to {OUTPUT_PATH}")
    print(f"wrote names in {len(shown) + 1} languages to {DISPLAY_OUTPUT_PATH}")


if __name__ == "__main__":
    main()
