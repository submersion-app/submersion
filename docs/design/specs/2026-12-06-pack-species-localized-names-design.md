# Localized names for species created from the species pack

Issue: #5448. Release: v1.8.8.

## Why

Species identification creates every pack candidate outside the built-in
catalogue as a custom species named with its English common name, whatever
language the app runs in. A German species list then mixes translated
catalogue names ("Breitkeulen-Sepia") with English pack names ("Two-stick
stingfish", "Clear cleaner shrimp"). 8,472 of the pack's 9,151 candidates are
outside the catalogue. Research in the issue shows GBIF, supplemented by
iNaturalist, has a name for roughly 30% of them in German, 48% in French,
39% in Spanish, and less for the smaller locales, so English stays the common
fallback.

Success: accepting a suggestion in a non-English app creates the species with
that language's name when the pack has one, the suggestion list shows the same
name before accepting, and existing pack species the diver never renamed take
the localized name once.

## Goals

- A localized common name per app locale (ar, de, es, fr, he, hu, it, ja, nl,
  pt, zh) for pack candidates outside the catalogue, built by the pack
  pipeline.
- Devices that already hold the pack get the names by downloading one small
  file, not the 633 MB pack.
- New species from a suggestion are stored with the active locale's name,
  falling back to English, then the scientific name (as today).
- Suggestions show the localized name before they are accepted.
- Existing custom species still holding the pack's English name are renamed
  once to the active locale's name.

## Non-goals

- Catalogue species: they already translate at display time from ARB keys,
  and a candidate with a `catalogId` resolves to the catalogue species.
- Species from the iNaturalist online lookup (a separate flow, out of scope
  in the issue).
- Re-translating a pack species when the app language changes later. The
  name is stored once (decided).
- Filtering names that look wrong (decided: dataset agreement and source
  priority only; the diver can rename).

## Anti-goals

- Changing `candidates.json`, `text_embeddings.f16` or `regions.bin`: the
  measured naming bars hold only for those bytes (`manifest.py`
  `_MEASURED_CONTENTS`), so a change would drop every device to provisional
  bars.
- A new pack version: every user would be offered the full pack again.
- Any rename that can flip-flop through sync between devices in different
  locales, or that touches a species the diver renamed.

## Approaches considered

1. **Separate `names.json` in the current pack version (chosen).** The pack
   pipeline writes a new file, the manifest for the same pack version is
   republished listing it, and the app takes a republished manifest whose
   only file change is the names file by downloading that file alone.
   Keeps the measured bars and avoids a full download; costs a small
   extension of the adoption path.
2. **`commonNames` inside `candidates.json` in a new pack version** (the
   issue's proposal). Every user re-downloads 633 MB and the scorer must be
   rerun, or bars fall back to provisional.
3. **Names bundled as an app asset.** No download code, works without the
   pack, but each new pack's names wait for an app release and every install
   carries about 1 MB it may never use.

Storage, also decided: **store once** at creation (plus the one-time rename)
rather than resolving at display time, which would need a synced GBIF key
column on `species`, the names on every device, and changes at all 71 display
call sites.

## Design

### Pack (submersion-app/species-pack)

**File format.** `names.json`, UTF-8 JSON, keys sorted for a stable digest:

```json
{
  "2347127": { "de": "Glasgrundel", "fr": "Gobie de verre" },
  "...": {}
}
```

- Keyed by the candidate's GBIF key as a string.
- Only candidates without a `catalogId`, and only locales with a name. A
  candidate with no name in any non-English locale has no entry.
- No `en`: English stays in `candidates.json` `commonName`.
- A name equal (ignoring case) to the candidate's English `commonName` or its
  scientific name is dropped, since it adds nothing.

**Sources.** GBIF `GET /v1/species/{key}/vernacularNames` (already fetched
and cached for English by `fetch_species`), plus iNaturalist
`GET /v1/taxa?q=<scientific name>&all_names=true` matched to the exact
scientific name at species rank. Locale mapping: GBIF ISO 639-3 (`ara`,
`deu`, `spa`, `fra`, `heb`, `hun`, `ita`, `jpn`, `nld`, `por`, `zho`) and
iNaturalist lexicon/locale codes (`zh-CN` for `zh`).

**Selection rule, per candidate and locale (decided):**

1. Normalise each name as `_english_name` does: first entry of a comma list,
   trimmed, first letter upper-cased.
2. iNaturalist's preferred name for the locale, if GBIF lists the same name
   (compared ignoring case).
3. Else the GBIF name listed by the most distinct source datasets.
4. Ties broken by source priority: WoRMS, then Catalogue of Life, then any
   other; then alphabetically for a deterministic result.
5. Else iNaturalist's preferred name alone.
6. Else no name for that locale.

**Building it.** A `names.py` module (pure selection functions plus the
fetchers, with tests in `names_test.py` against recorded responses) and two
entry points:

- `build_pack.py` writes `names.json` for every new pack.
- A `add_names.py` tool, in the style of `relevel_manifest.py`, takes the
  published manifest and `candidates.json` of the live pack, writes
  `names.json`, and writes a manifest of the same pack version with
  `names.json` added to `files` (engine `all`, size, sha256) and the GBIF and
  iNaturalist credits added. It refuses any other change.

`names.json` is not added to `CONTENT_FILES`: it does not affect naming, so
the measured bars keep applying.

**Credits.** The manifest's credits gain an entry for GBIF vernacular names
(each source dataset keeps its own licence) and one for iNaturalist common
names.

**Publishing.** Republishing the live pack's release (2026.11.20.0513) with
`names.json` and the new manifest is outward-facing and waits for the
maintainer's explicit go, as every pack publish does.

### App

**Manifest and store.**

- `SpeciesPackManifest.namesFile = 'names.json'`. Optional: a pack without it
  is valid and every name falls back to English.
- `adoptableFrom` also accepts a published manifest whose only differences
  from the installed one (beyond what it accepts today) are the presence or
  digest of `names.json` and the credits. Adopting it downloads `names.json`
  alone (verified against its size and sha256, resumable like any pack
  file), writes it into the pack directory, then writes the manifest, in
  that order, so an interrupted adoption leaves the old manifest and is
  retried at the next check.
- A fresh install downloads `names.json` with the other files, since it is
  an `all` engine file.
- Older app builds see a file list that differs, so they do not adopt, and
  the pack version is unchanged, so they offer no update. A fresh install by
  an older build downloads the file and ignores it.

**Background check (decided).** Today the published manifest is fetched
only when the Marine life identification page opens
(`SpeciesPackController.refresh()` from its `initState`). So that existing
users get the names without opening that page, the app also checks in the
background:

- at launch, only when a pack is installed, at most once per 24 hours (the
  time of the last successful check is kept per device);
- skipped when offline, and while a pack download or another check is
  running;
- when the published manifest is adoptable (names file only, or levels and
  credits as today) it is adopted, downloading `names.json` alone without
  asking; a new pack version is never downloaded in the background, it only
  updates the "update available" state as the page does today;
- failures are logged and retried at the next launch after the interval.

If a later republish drops `names.json`, adopting it deletes the local copy,
and new species fall back to English.

**Loading.** `SpeciesPackStore` reads `names.json` when present into a
`PackNames` value: `String? nameFor(int gbifKey, String languageCode)`. A
missing or malformed names file never fails the pack: it logs and yields an
empty `PackNames`, because names are a nicety and the pack still names crops.

**Choosing the name.** One helper, used everywhere below:
`localizedCandidateName(candidate, names, languageCode)` returns the names
file's entry for the active language, else `candidate.commonName` (which is
already English, else the scientific name). The language is the app's
resolved locale language code (the one `AppLocalizations` uses); background
paths read it as other background code does,
`l10nForLocaleTag(ref.read(localeProvider))` (builder's call).

**Every candidate name on screen.** `candidateDisplayName` and its callers
(about 11 sites: live camera label, chips row, crop sheet, export overlay,
suggestion list) show the localized name, so a candidate reads the same
everywhere (builder's call).

**Accepting a suggestion.** `SuggestionAcceptor` takes the localized name
when it creates a custom species. Identifications store their candidates
with names (`candidates_json`); the stored English name is the fallback when
the pack, or its names file, is not installed. Finding an existing species
(catalogue id, then scientific name) is unchanged.

**Suggestion list.** `suggested_species_section.dart` shows the localized
candidate name for a candidate without a `catalogId` (catalogue candidates
keep `localizedSpeciesName`). Sorting and search that read the candidate's
name (`species_review_rules.dart`) use the same name as shown.

**One-time rename of existing species.** After the names file is loaded, the
app renames each custom species (`isBuiltIn == false`) when all of these
hold:

- its scientific name matches a pack candidate without a `catalogId`
  (compared as `findSpeciesByScientificName` does: trimmed, case ignored);
- its stored common name equals that candidate's English `commonName`
  exactly;
- the names file has a name for the active language.

The rename is a normal `updateSpecies` edit, stamped for sync. It only ever
goes from the English pack name to a localized one, so species the diver
renamed are never touched and two devices in different locales cannot keep
overwriting each other: whichever rename syncs last wins once, and neither
name equals English afterwards. The pass is idempotent, so it may simply run
whenever the names file is loaded and when the app language changes; a
species without a name in the first language can then pick up one in a later
language.

## Left to the builder

- Where exactly the rename pass is triggered (a provider listening to the
  loaded pack and the locale is the expected shape) and how it batches
  writes.
- iNaturalist request pacing, caching layout under the pipeline's work
  directory, and how a taxon match with several species-rank results is
  resolved (exact scientific name, else skip).
- Whether `zh` from GBIF `zho` needs filtering to simplified characters; at
  minimum iNaturalist `zh-CN` is preferred by the rule above.
- Tests: pack selection rule against fixtures; app manifest adoption with an
  added or changed names file; store loading with a missing, malformed and
  valid names file; acceptor, suggestion display and rename pass in German
  with and without a name.
