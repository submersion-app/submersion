# Equipment type picker: grouped, searchable

Issue: #5248

## Problem

Every place a diver picks an equipment type shows the 51 types as one flat
list, sorted by localized name. Related types (camera, housing, port, lens,
strobe) end up far apart, the diver has to know the app's exact wording
("Cylinder Band", not "cam band"), and on a phone it takes a lot of scrolling.

## Goal

One picker, used in all three places, that shows the types grouped by topic
and finds a type by its localized name, its English name or a synonym.

## Domain

### Groups

`lib/features/equipment/domain/constants/equipment_type_groups.dart`

- `enum EquipmentTypeGroup { lifeSupport, buoyancyTrim, exposureProtection,
  visionPropulsion, instruments, accessories, transport, consumables }`,
  declared in the order the picker shows them.
- `extension EquipmentTypeGrouping on EquipmentType { EquipmentTypeGroup get
  group }` as an exhaustive `switch`: a new type is a compile error until it
  has a group, so "every type in exactly one group" holds by construction.
- Test: walking `kCanonicalTypeOrder` gives each group as one contiguous run,
  in enum order. That keeps the comment-only groups of the canonical order and
  the new data from drifting apart. Every group is non-empty.

### Synonyms

`lib/features/equipment/domain/constants/equipment_type_synonyms.dart`

- `const Map<EquipmentType, List<String>> kEquipmentTypeSynonyms`: extra
  search terms, matched in every locale. Mostly diver jargon and common terms
  from the supported languages that differ from the localized label
  ("SPG", "pressure gauge", "Finimeter", "cam band", "scooter", "Blitz",
  "torch", "lamp", "tank", "Flasche", "BC", "jacket", "octopus", "computer"...).
- Language-independent on purpose: a German diver using the English UI still
  finds "Flasche", and synonyms need no ARB plumbing in 12 files.
- Tests: no folded synonym belongs to more than one type; no synonym folds to
  the English name of a different type; no synonym is empty.

### Search

`lib/features/equipment/domain/services/equipment_type_search.dart`, pure Dart:

- `List<EquipmentType> searchEquipmentTypes(String query, {required String
  Function(EquipmentType) label, required String Function(EquipmentType)
  englishLabel})`.
- Folds the query and every candidate with `textSortKey` (the folding behind
  `foldedTextComparator`), collapses runs of whitespace.
- A type matches when the folded query is a substring of its localized label,
  or starts a word of its English label or one of its synonyms (see
  decision 4).
- Order: types where some candidate has a word starting with the query first,
  then the remaining substring matches; within each tier alphabetical by
  localized label (`equipmentTypeLabelComparator`). So "light" lists Light
  and Video Light (a word starts with it) before "Flashlight"-style terms that
  only contain it.
- Blank query returns an empty list; the caller shows the grouped browse view
  instead.

English labels come from `lookupAppLocalizations(const Locale('en'))`, the
generated synchronous lookup, so they always match the English UI rather than
the enum's `displayName` (which says "Tank" where the UI says "Cylinder").

## Presentation

`lib/features/equipment/presentation/widgets/equipment_type_picker.dart`

### Opening

- `showEquipmentTypePicker(context, {title, selected, noneLabel, onSuggest})`
  returns `Future<EquipmentTypeChoice?>` (null when dismissed; a choice with a
  null type when the None entry was picked).
- `showEquipmentTypesPicker(context, {title, selected})` returns
  `Future<Set<EquipmentType>?>` for multi-select (Done/Cancel).
- Width below `ResponsiveBreakpoints.desktop`: modal bottom sheet,
  scroll-controlled, about 85 % of the screen height, with a drag handle.
  Otherwise: dialog, 480 wide, height `min(70 % of screen, 600)`, as the
  currency picker.
- Search field on top. Autofocus only on desktop, so on a phone the keyboard
  does not cover the groups.
- The sheet pads itself by the keyboard inset and caps its height to what is
  left, so the search field and the first results stay visible while typing.

### Content

- Browse (blank search): optional None entry, then one heading per group,
  types alphabetical within each group. The selected type is a filled row
  (`secondaryContainer`) with a check icon, and is scrolled into view when the
  picker opens. The list is a plain `Column` in a scroll view (about 60 rows),
  so the selected row exists and can be revealed with `Scrollable.ensureVisible`.
- Search: only the matches, each with its group as subtitle. Enter on the
  search field picks the first match (single-select only).
- No match: a short message and, where `onSuggest` is given, the existing
  "Can't find a fit? Suggest a category" link. Tapping it closes the picker
  and runs `onSuggest`.
- Multi-select: rows carry a checkbox instead of the check icon; the sheet or
  dialog has Cancel and Done. The working selection survives searching.

### Fields

- `EquipmentTypeField`: an `InputDecorator` (label, category icon, helper
  text, drop-down arrow) showing the localized type, opening the single picker
  on tap. Disabled state: no tap, decorator greyed, helper text kept.
- `EquipmentTypesField`: shows the selected types as deletable chips under an
  "Applies to" decorator, "Any type" when the set is empty, and opens the
  multi picker on tap.

## Call sites

| Place | Today | After |
|---|---|---|
| Gear editor header (`gear_item_header_editor.dart`) | `DropdownButtonFormField` | `EquipmentTypeField`, `onSuggest` opens the suggestion flow as the link below it does |
| Suggest a category dialog (`equipment_suggestion_dialog.dart`) | nullable dropdown, "None" only for a category | `EquipmentTypeField` with `noneLabel` when suggesting a category, no `onSuggest` (it would reopen the dialog it lives in) |
| Service type editor (`service_kind_list_page.dart`) | 51 `FilterChip`s | `EquipmentTypesField` |

Locked type (an item belonging to a dive computer) and the `hostUnchecked`
wait stay exactly as today, mapped onto the field's `enabled`.

## Localization

New keys in all 12 ARB files: eight group names
(`equipment_typeGroup_<group>`), `equipment_typePicker_searchHint`,
`equipment_typePicker_noMatches`, `equipment_typePicker_anyType`. Done and
Cancel reuse `common_action_done` / `common_action_cancel`.

## Docs

`docs/user/equipment.md`: the Type row explains groups and search (including
English names and synonyms); the service type section says how Applies to is
picked.

## Out of scope

Grouping the gear list itself, new types, recently used types. Other type
lists (the search query editor, rental gear) keep their current form; the
issue names the three places above.

## Decisions

1. **Group mapping as an exhaustive switch, not a map.** A map would need a
   runtime test for completeness; a switch makes a missing type a compile
   error. Rejected: a `Map<EquipmentType, EquipmentTypeGroup>` constant. A
   test still ties the groups to `kCanonicalTypeOrder` (contiguous runs, enum
   order), so the two cannot drift.
2. **Synonyms are one language-independent list, not localized.** Localized
   synonyms would need a key per type in 12 ARB files and translators who
   know diver jargon; a shared list lets "Flasche" or "SPG" work in any UI
   language, and the cost of a stray cross-language hit is one extra row.
   Rejected: per-locale synonym keys.
3. **English name from the English localizations, not `displayName`.**
   `displayName` is the export value and says "Tank"; the English UI says
   "Cylinder". `lookupAppLocalizations(const Locale('en'))` is already used
   for the same purpose in `connection_labels.dart`.
4. **Substring match on the localized name, word-start match on the English
   name and synonyms, no fuzzy matching.** About 50 types plus synonyms is
   small enough that substring search finds what a diver types; fuzzy (Dice)
   matching would surface noise on two or three letters. Testing in the
   browser showed that substring matching on the other-language terms is
   noisy too: a German "lamp" found "Arm / Klemme" through "Clamp". Those
   terms therefore only match where a word starts. The localized label keeps
   inner matches for compounds ("Videolampe"), also in English, where it is
   the English name: one rule for every locale, and inner matches rank last.
   Rejected: `diceCoefficient` ranking; substring matching on every term.
13. **Suggest a category starts from the search text and keeps ticks.** The
    picker hands the search the diver gave up on to the suggestion, which
    fills its name field. In the multi picker the link applies the ticks
    made so far, as Done would, instead of discarding them like Cancel.
14. **The single field reads its callback after the pick.** A lock or an
    unchecked host that arrives while the picker is open disables the field;
    the pick is then ignored, as the old dropdown did by reading its current
    callback.
5. **Sheet on phones, dialog on desktop, switched at
   `ResponsiveBreakpoints.desktop`.** Matches the issue and the app's 800 px
   desktop breakpoint. Rejected: one dialog everywhere (cramped on phones).
6. **Browse list is built eagerly.** About 60 rows; an eager list lets the
   selected row be scrolled into view on open, which a lazy builder cannot
   guarantee for an unbuilt row.
7. **Group shown as subtitle in search results**, not as "Strobe
   (Accessories)" in the title: the type name stays the scannable part and
   long localized names do not get longer. Same information as the issue asks.
8. **Service types get a multi-select mode of the same picker**, with the
   chosen types as deletable chips under the field. Rejected: keeping 51
   inline chips with headings and a filter field inside an already scrolling
   dialog, which would still be long on a phone. Empty means "any type", as
   the data already does, so the field says "Any type".
9. **No suggest link inside the Suggest a category dialog's own picker:** it
   would open the dialog the diver is already in. The gear editor and the
   service type editor show it on no match.
10. **Enter picks the first search result** (single-select only): quick on
    desktop, harmless on phones.
11. **Locked and host-unchecked states unchanged**, both mapped onto the
    field's `enabled`; the helper text keeps explaining the lock.
12. **Widget tests set the window size per test and reset it with
    `addTearDown(tester.view.reset)`**, per the global-state rule.
