# Equipment catalogue typo matching: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: use superpowers:executing-plans
> to implement this plan task by task, in this session. Steps use checkbox
> (`- [ ]`) syntax for tracking.

**Goal:** a misspelled brand or model still finds its catalogue model in the
gear editor, on the gear review page and in the catalogue browser's search.

**Architecture:** one file of pure functions holds the word-by-word rule, on
top of the bounded edit distance moved out of the query suggester. The three
places call it only after today's matching has found nothing, so nothing that
matches today changes.

**Tech stack:** Dart, Flutter, `package:collection`; no new dependency.

**Spec:** `docs/design/specs/2026-12-23-equipment-catalogue-typo-matching-design.md`

## Global constraints

- One edit for words of 4 to 7 letters, two for 8 or more, by the shorter word.
- Digits, words under 4 letters and Roman numerals (`^[ivx]+$`) must be the same.
- Never link without the diver; a tie offers nothing; "Not this model" holds.
- Names and searches that match today give the same result as before.
- New strings in all 12 `.arb` files, then `flutter gen-l10n`.
- No em-dashes; colours, type and spacing from the UI conventions.
- Run only the test files named here. The pre-push hook runs the rest.

## Review focus

1. A brand the catalogue lacks for this type but knows for another ("Crest"
   fins): not treated as a typo. Pinned in Task 2.
2. A linked item renamed to another real model with the brand misspelled
   ("Shearwatr Perdix 2" linked to the Perdix): the link drops. Task 3.
3. Only one of the two names misspelled, the other an alias: the alias stays.
   Task 4.
4. Text with no words, or one very long word, in a field or the search box:
   nothing suggested, no error. Task 2.
5. A long closest list on a phone: the heading and rows do not overflow.
   Task 6.

---

### Task 1: Edit distance in `core/text`

**Files:** create `lib/core/text/edit_distance.dart`; modify
`lib/core/query/syntax/query_suggestions.dart`; test
`test/core/text/edit_distance_test.dart`.

**Produces:** `class EditDistanceRows { EditDistanceRows(int width); }` where
width is the longest second string plus one, and
`int editDistanceWithin(int limit, String a, String b, [EditDistanceRows? rows])`:
exact up to `limit`, any larger number past it.

- [ ] Test: `('perdx','perdix')` is 1, `('peridx','perdix')` is 1 (a swap),
  `('scubpro','scubapro')` is 1, equal strings 0, `('', 'abc')` 3 within 3,
  `('mares','bare')` within 1 is greater than 1, and rows shared by two calls
  give the same answers as fresh ones. Run it: fails to compile.
- [ ] Move `_DistanceRows` and `_distanceWithin` as they are, renamed; import
  them in the suggester.
- [ ] Run it and `test/core/query/syntax/query_suggestions_test.dart`: pass.
- [ ] Commit `refactor(text): share the bounded edit distance`.

### Task 2: The rule

**Files:** create
`lib/features/equipment/domain/catalogue/catalogue_name_typo.dart`; modify
`equipment_catalogue.dart`; test
`test/features/equipment/domain/catalogue/catalogue_name_typo_test.dart` and
`catalogue_typo_bundled_test.dart` beside it.

**Consumes:** `editDistanceWithin`. **Produces:**

- `bool EquipmentCatalogue.namesMaker(String brand)`: a maker of any type, by
  name or alias.
- `List<String> catalogueTypoWords(String value)`: letter runs and digit runs.
- `int? catalogueModelTypoEdits(String typed, Iterable<String> names)`: total
  edits to the nearest name with as many words, 0 for the same, null for none.
- `String? catalogueClosestMaker(EquipmentCatalogue catalogue, EquipmentType
  type, String? brand)`: the one nearest maker's own spelling; null when
  `brand` is blank, names any maker already, is close to none, or ties.
- `int? catalogueTypedEdits(String typed, Iterable<String> names)`: for text
  still being typed; every word matched on its own, the last one also against
  the start of a word; null when a word matches nothing or there are no words.

- [ ] Test `catalogueModelTypoEdits` hits: Perdx 2/Perdix 2, Perdx2/Perdix 2,
  Peridx AI/Perdix AI are 1. Misses (null): AL1200NP/AL1200WP, "Housing for
  Canon EOS R6 Mark II"/"... Mark III", i550/i550C, XTX40/XTX50, Mk 2/Mk 25,
  Geo 4.0/Veo 4.0, Perdx/Perdix 2, empty strings.
- [ ] Test `catalogueClosestMaker`: Shearwatr, Scubpro, Aqualng find theirs;
  an alias's typo gives the main spelling; two equally near give null; Crest
  for fins, known only for computers, gives null; blank gives null.
- [ ] Test `catalogueTypedEdits`: Shearwt/Shearwater 1; "Perdx 2" against
  Perdix 2 is 1 and against Perdix null; "Scubpro mk2" against [Scubapro,
  MK25 EVO] null; "Perdx A" against Perdix AI 1; "..." null; 400 letters null.
- [ ] Guard over `assets/data/equipment_catalogue.json` (read with `File`,
  parsed by the existing parser): for every record, no other record of its
  type and maker is within `catalogueModelTypoEdits` in 99% of cases or more.
- [ ] Implement, run both, pass. Commit
  `feat(equipment): a word-by-word typo rule for catalogue names`.

### Task 3: Links stay live through a typo

**Files:** modify `catalogue_name_match.dart`; test
`catalogue_name_match_test.dart`.

- [ ] Test `catalogueNamesRecord`: true for a misspelled brand with the exact
  model, a misspelled model, and both; false for a misspelled brand with
  another record's exact model, for "XTX40" against XTX50, and for a brand
  that is another maker. Existing cases unchanged.
- [ ] Implement: the maker is the brand, or `catalogueClosestMaker` when that
  names none; the exact-other-model check uses that maker; the model also
  matches on a non-null `catalogueModelTypoEdits`. Update the doc comments here
  and on `catalogueIdAfterRename`.
- [ ] Run, pass, commit `feat(equipment): keep a catalogue link through a typo`.

### Task 4: Pairing and applying existing gear

**Files:** modify `equipment_catalogue_offer.dart`,
`gear_catalogue_pairing.dart`; tests `gear_catalogue_pairing_test.dart`,
`equipment_catalogue_offer_test.dart`, `gear_catalogue_apply_service_test.dart`.

**Produces:** `offerFor(..., Set<String> misspelled = const {})`, holding
`'brand'` and `'model'`: those rows start ticked over the diver's text.

- [ ] Pairing tests, all `checkThese`: brand typo with exact model; with extra
  words; model typo; both. Nothing for a tie, a not-same record, or no brand.
  Only the misspelled field starts ticked; an alias brand does not.
- [ ] Apply tests on the real database: with the corrections ticked, the brand
  and model are the record's and the item is linked; with none ticked, both
  keep the diver's text, and the item is linked and
  `catalogueIdAfterRename` keeps it.
- [ ] Implement, run, pass, commit
  `feat(equipment): pair misspelled gear with its catalogue model`.

### Task 5: Editor suggestions

**Files:** modify `catalogue_name_field.dart`; test
`catalogue_name_field_test.dart`.

- [ ] Test: "Shearwatr" and "Shearwt" suggest Shearwater; "Shea" suggests it
  alone beside a SEABOB record; brand "Shearwatr" with model "Per" suggests its
  models, and with "Perdx 2" suggests Perdix 2; typing a name in full suggests
  nothing. Nearest first, then by name.
- [ ] Implement: when the current lists are empty and the text does not name a
  listed entry, rank by `catalogueTypedEdits`. Diver brands count too.
- [ ] Run, pass, commit `feat(equipment): suggest catalogue names through a typo`.

### Task 6: Browser and review page

**Files:** modify `catalogue_browse.dart`, `catalogue_browser_page.dart`,
`gear_catalogue_review_page.dart`, the 12 `.arb` files and the generated
localisations; tests `catalogue_browse_test.dart`,
`catalogue_browser_page_test.dart`, `gear_catalogue_review_page_test.dart`.

**Produces:** `List<EquipmentCatalogueRecord> closestInCatalogue(
EquipmentCatalogue catalogue, CatalogueBrowseQuery query)`.

Strings: `equipment_catalogueBrowser_closest` = "No exact match. Closest
models:" and `equipment_catalogueReview_corrects` = "Corrects: {fields}".

- [ ] Test `closestInCatalogue`: fewest edits first, then the sort in use;
  keeps type and maker; empty for blank words.
- [ ] Widget tests: "hydr" shows no heading; a typo shows the heading, the row
  and the suggest tile, and no count; gibberish shows today's empty message;
  at 320 px wide with text scale 2 nothing overflows. The review row shows
  "Corrects: Brand Shearwater, Model Perdix 2" and "Adds:" without them.
- [ ] Implement, run, pass, `dart format .`, `flutter analyze`, commit
  `feat(equipment): list the closest catalogue models and show corrections`.

### Task 7: Screenshots

Before (taken before Task 1) and after, as headless widget goldens in an
uncommitted `test/_pr_shots/`: the editor's brand field with "Shearwatr", the
browser with "perdx", the review page with a misspelled computer. Phone width,
light; the browser also at desktop width. Delete the folder before pushing.
