# Expanded Certification Agencies Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans
> to implement this plan task-by-task (inline, never subagents). Steps use
> checkbox (`- [ ]`) syntax for tracking.

**Goal:** Grow the built-in certification agencies from 15 to about 80, give
each one or more groups, replace the agency dropdown with a searchable sheet,
and let a diver merge a custom agency into the built-in that now matches it.

**Architecture:** New `CertificationAgency` enum values; their full name,
groups and colour live in a directory file read through extension getters.
Ladders, colours and logos fall back by group through default `switch` cases.
A pure filter class drives one picker sheet used in single-select mode by the
certification and course editors and in multi-select mode by the currency
rule editor. The merge is a repository service that rewrites references in
one transaction and records every write for sync.

**Tech Stack:** Flutter, Riverpod, Drift, flutter_test, gen-l10n.

**Spec:** `docs/design/specs/2026-12-05-expanded-certification-agencies-design.md`

## Global Constraints

- Ids are `lowerCamel` enum names stored as text; existing values keep their
  names and order; new values go before `other`. No schema rung.
- `displayName` is the acronym as the agency writes it and is never
  translated; full names stay in their original language.
- Group labels: Recreational, Technical, CMAS, Other agencies, Legacy.
- Ladder borrowing: CMAS group gives `_cmasLadder`; Technical without
  Recreational gives `_techLadder`; anything else gives `_genericLadder`.
  Agencies with an explicit case keep it.
- New agencies have no logo (`logoAsset`/`logoSize` null).
- No file over 800 lines; `certification_enums.dart` stays under it.
- UI values come from `docs/developer/ui-conventions.md` APIs, never literals.
- Every new string goes in `app_en.arb` and is translated in all 11 other
  `app_*.arb` files; regenerate with `flutter gen-l10n` and commit the output.
- Every merge write calls `SyncRepository.markRecordPending` or `logDeletion`,
  then `SyncEventBus.notifyLocalChange()`.
- No em-dashes anywhere, code or prose.
- Run only the test files a task touches, by path; never a folder.

## Review Focus

1. A diver with a custom agency named in a different case ("idda", " Idda ")
   expects the merge banner too. Pinned in Task 8.
2. A custom agency named like a new built-in must still save a colour change
   or a share toggle (the name-taken check would now refuse it). Pinned in
   Task 8.
3. A certification whose *additional* credential uses the custom agency must
   move with the merge, not only the row's own `agency`. Pinned in Task 8.
4. Searching with accents or without them ("hohlentaucher", "TSVO") must
   still find VDHT and TSVÖ. Pinned in Task 4.
5. A currency rule that already includes an agency the diver does not hold
   must keep showing it as a selected chip when reopened. Pinned in Task 6.

---

### Task 1: Agency list, groups and directory

**Files:**
- Modify: `lib/core/constants/certification_enums.dart` (new values; default
  cases in `logoSize`, `primaryColor`, `secondaryColor`; `logoAsset` null
  when the agency has no bundled file)
- Create: `lib/core/constants/certification_agency_directory.dart`
- Modify: `lib/features/certifications/presentation/certification_agency_display.dart`
  (default case returns `displayName`; only `other` stays localised; fix the
  doc comment)
- Modify: `lib/l10n/arb/app_*.arb` (group labels)
- Test: `test/core/constants/certification_agency_directory_test.dart`
- Test: `test/features/certification_agencies/data/certification_import_resolver_test.dart`

**Interfaces:**
- Produces: `enum AgencyGroup { recreational, technical, cmas, otherAgencies, legacy }`;
  `extension CertificationAgencyDirectory on CertificationAgency { String get fullName; Set<AgencyGroup> get groups; bool get hasLogo; }`;
  `extension AgencyGroupDisplay on AgencyGroup { String localizedName(AppLocalizations l10n); }`
  (in the presentation display file).

- [ ] **Step 1: Check the list.** For each agency in issue #1648's tables,
  confirm from its own site or a reliable reference that it issues, or once
  issued, diving certifications. Look hardest at ADS (Japan), SCD (Swiss Cave
  Diving) and ACDC. Record dropped entries with a reason in
  `docs/design/findings/2026-12-05-agency-list-check.md` (the PR description
  quotes it). Duplicates across tables become one agency with several groups.
- [ ] **Step 2: Write the failing tests**

```dart
test('every agency but other has a full name and a group', () {
  for (final a in CertificationAgency.values.where((a) => a != CertificationAgency.other)) {
    expect(a.fullName, isNotEmpty, reason: a.name);
    expect(a.groups, isNotEmpty, reason: a.name);
  }
});
test('existing ids keep their names and order', () {
  expect(CertificationAgency.values.take(15).map((a) => a.name), [
    'padi','ssi','naui','sdi','tdi','gue','raid','bsac','cmas','iantd',
    'psai','ffessm','acuc','dan','iart',
  ]);
  expect(CertificationAgency.values.last, CertificationAgency.other);
});
test('issue examples carry their groups', () {
  expect(CertificationAgency.iantd.groups, {AgencyGroup.recreational, AgencyGroup.technical});
  expect(CertificationAgency.cmas.groups, {AgencyGroup.recreational, AgencyGroup.cmas});
  expect(CertificationAgency.ffessm.groups, {AgencyGroup.cmas});
  expect(CertificationAgency.dsat.groups, {AgencyGroup.legacy});
  expect(CertificationAgency.dan.groups, {AgencyGroup.otherAgencies});
});
test('ids are unique lowerCamel slugs and display names are unique', () {
  final names = CertificationAgency.values.map((a) => a.displayName.toLowerCase());
  expect(names.toSet().length, CertificationAgency.values.length);
  for (final a in CertificationAgency.values) {
    expect(a.name, matches(RegExp(r'^[a-z][A-Za-z0-9]*\$')));
  }
});
test('agencies without a bundled file have no logo', () {
  expect(CertificationAgency.vdst.logoAsset, isNull);
  expect(CertificationAgency.vdst.logoSize, isNull);
  expect(CertificationAgency.padi.hasLogo, isTrue);
});
```

  Import resolver test: `agencyId('VDST')` and `agencyId('nss-cds')` return
  `'vdst'` and `'nssCds'` without creating a custom agency.
- [ ] **Step 3: Run** `flutter test test/core/constants/certification_agency_directory_test.dart test/features/certification_agencies/data/certification_import_resolver_test.dart`.
  Expected: FAIL (undefined `AgencyGroup`, missing values).
- [ ] **Step 4: Implement.** Directory is a `const Map<CertificationAgency, _AgencyInfo>`
  (`fullName`, `groups`); `hasLogo` is true for the 15 with files.
  New-agency colours: one primary/secondary pair per first group, read from
  the directory; existing agencies keep their cases.
- [ ] **Step 5: Run** the two test files plus
  `test/features/certification_agencies/presentation/agency_logo_attribution_test.dart`
  and the existing logo-size test (find it with `grep -rl logoSize test`).
  Expected: PASS. `flutter analyze` clean.
- [ ] **Step 6: Commit** `feat(certifications): add the expanded agency list with groups`.

### Task 2: Borrowed certification lists

**Files:**
- Modify: `lib/core/constants/certification_levels.dart` (`ladderFor`,
  `specialtiesFor` default cases by group)
- Test: `test/core/constants/certification_levels_test.dart` (create if absent)

**Interfaces:**
- Consumes: `CertificationAgency.groups` (Task 1).

- [ ] **Step 1: Failing test**

```dart
expect(CertificationLevelCatalog.ladderFor(CertificationAgency.vdst),
    CertificationLevelCatalog.ladderFor(CertificationAgency.cmas));
expect(CertificationLevelCatalog.ladderFor(CertificationAgency.utd),
    CertificationLevelCatalog.ladderFor(CertificationAgency.iantd));
expect(CertificationLevelCatalog.ladderFor(CertificationAgency.nase),
    CertificationLevelCatalog.ladderFor(CertificationAgency.padi));
expect(CertificationLevelCatalog.ladderFor(CertificationAgency.ffessm),
    contains(CertificationLevel.ffessmN1));
```
- [ ] **Step 2: Run** the file; Expected: FAIL.
- [ ] **Step 3: Implement** a private `_borrowedLadder(CertificationAgency)`
  used by the default case; `specialtiesFor` default mirrors `other`.
- [ ] **Step 4: Run** the file; Expected: PASS.
- [ ] **Step 5: Commit** `feat(certifications): new agencies borrow their group's certifications`.

### Task 3: Refresher currency rule for new agencies

**Files:**
- Modify: `lib/core/database/tables/certification_currency_tables.dart`
  (new `UNION ALL SELECT 'more_agencies_refresher', 'Refresher', 'activity', ...`
  row; agencies are every value with no other refresher, levels are exactly
  the union of their borrowed ladders, advisory key
  `currencyRule_generic_refresher_advisory`; update the doc comment)
- Test: `test/features/certifications/domain/currency_seed_catalog_test.dart`

- [ ] **Step 1:** add `'more_agencies_refresher'` to the "covers every ladder
  rung" id list and to the "every agency with a diver ladder has a refresher"
  list. Run the file; Expected: FAIL (rule missing, new agencies uncovered).
- [ ] **Step 2:** add the seed row. Generate its JSON from a short scratch
  script over `CertificationAgency.values` so the lists match the catalog.
- [ ] **Step 3:** run the file; Expected: PASS.
- [ ] **Step 4: Commit** `feat(certifications): refresher rule for the new agencies`.

### Task 4: Agency picker filter

**Files:**
- Create: `lib/features/certification_agencies/domain/agency_picker_filter.dart`
- Test: `test/features/certification_agencies/domain/agency_picker_filter_test.dart`

**Interfaces:**
- Consumes: `CertificationCatalog.agencies`, `AgencyEntry`, `AgencyGroup`.
- Produces:
  `class AgencyPickerSections { final List<AgencyEntry> yours; final List<AgencyEntry> builtIn; final AgencyEntry? other; }`
  `AgencyPickerSections filterAgencies(List<AgencyEntry> agencies, {String query = '', AgencyGroup? group})`

- [ ] **Step 1: Failing tests**
  - `query: 'hohlentaucher'` finds `vdht`; `'TSVO'` finds `tsvo`; `'nss'` finds `nssCds`.
  - `group: AgencyGroup.technical` contains `iantd` and `utd`, not `naui`.
  - `group` set hides custom agencies and `other`; `group: null` keeps them.
  - `builtIn` is sorted by `displayName` using `compareTextForSort`.
  - empty query and null group returns every built-in once.
- [ ] **Step 2: Run**; Expected: FAIL.
- [ ] **Step 3: Implement**; match on `textSortKey` of acronym and full name
  (substring).
- [ ] **Step 4: Run**; Expected: PASS.
- [ ] **Step 5: Commit** `feat(certification-agencies): filter agencies by search and group`.

### Task 5: Picker sheet, single select

**Files:**
- Create: `lib/features/certification_agencies/presentation/widgets/agency_picker_sheet.dart`
- Modify: `lib/features/certification_agencies/presentation/widgets/certification_agency_dropdown.dart`
  (becomes a read-only form field that opens the sheet; same constructor)
- Modify: `lib/l10n/arb/app_*.arb` (search hint, no-match line, "All" chip;
  reuse `certificationAgencies_section_yours` and
  `certificationAgencies_addCustomAgency`)
- Test: `test/features/certification_agencies/presentation/widgets/agency_picker_sheet_test.dart`
- Test: existing `certification_agency_dropdown` and course picker pin tests
  (find with `grep -rl CertificationAgencyDropdown test`)

**Interfaces:**
- Produces:
  `Future<String?> showAgencyPicker(BuildContext context, {required String selectedId})`
  returning an agency id or a newly created custom id;
  `Future<Set<CertificationAgency>?> showAgencyMultiPicker(BuildContext context, {required Set<CertificationAgency> selected})` (body in Task 6).
  Sheet is a modal bottom sheet below the app's compact breakpoint, a dialog
  above it (use the breakpoint helper `ui-conventions.md` names).

- [ ] **Step 1: Failing widget tests:** tapping the field opens the sheet;
  typing "vdst" leaves one built-in row; tapping the Technical chip shows
  ANDI and hides NAUI; tapping a row returns its id and closes; "Add custom
  agency" still opens `showCustomAgencyDialog`; a stored unknown id renders
  as the field value; a query with no match shows the no-match line and the
  add action. Run at 375x812 and 1280x800.
- [ ] **Step 2: Run**; Expected: FAIL.
- [ ] **Step 3: Implement** with `filterAgencies`; rows show acronym, full
  name beneath, a check on the selected row; leading `AgencyLogoTile` or
  monogram plate.
- [ ] **Step 4: Run** the new test and the existing dropdown pin tests;
  Expected: PASS.
- [ ] **Step 5: Commit** `feat(certification-agencies): searchable agency picker sheet`.

### Task 6: Multi-select and the currency rule editor

**Files:**
- Modify: `agency_picker_sheet.dart` (multi-select: checkboxes, Done button,
  built-ins only since rules hold enum agencies)
- Modify: `lib/features/certifications/presentation/widgets/currency_rule_edit_dialog.dart`
  (chips: agencies the diver holds a certification with, plus those in
  `_agencies`, then an "Add agency" `ActionChip` opening `showAgencyMultiPicker`)
- Modify: `lib/l10n/arb/app_*.arb` ("Add agency" if no key exists)
- Test: `test/features/certifications/presentation/widgets/currency_rule_edit_dialog_test.dart`
  (create or extend)

**Interfaces:**
- Consumes: `showAgencyMultiPicker` (Task 5); the diver's certifications
  provider (find the one the certifications list reads).

- [ ] **Step 1: Failing tests:** with certifications under PADI and VDST only
  PADI and VDST chips plus "Add agency" show; a rule that already includes
  UTD shows a selected UTD chip; adding NOB through the sheet adds a selected
  NOB chip; saving writes `{padi, nob}` when those are selected; an empty
  selection still means any agency.
- [ ] **Step 2: Run**; Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run**; Expected: PASS.
- [ ] **Step 5: Commit** `feat(certifications): pick currency rule agencies from the agency sheet`.

### Task 7: Settings agencies page search and groups

**Files:**
- Modify: `lib/features/certification_agencies/presentation/pages/certification_agencies_page.dart`
- Test: `test/features/certification_agencies/presentation/pages/certification_agencies_page_test.dart`
  (extend, or create)

- [ ] **Step 1: Failing tests:** a search field and the group chips sit above
  the list; typing "vdst" leaves the VDST row in the built-in section; the
  CMAS chip hides PADI; custom agencies keep their section when the query
  matches them.
- [ ] **Step 2: Run**; Expected: FAIL.
- [ ] **Step 3: Implement** with `filterAgencies`; extract the search field
  and chip row from Task 5 into a shared widget
  `AgencyFilterBar({query, group, onQuery, onGroup})` in
  `widgets/agency_filter_bar.dart` and use it in both.
- [ ] **Step 4: Run** this test and Task 5's; Expected: PASS.
- [ ] **Step 5: Commit** `feat(certification-agencies): search and group the agencies page`.

### Task 8: Merge service

**Files:**
- Create: `lib/features/certification_agencies/data/services/custom_agency_merger.dart`
- Modify: `lib/features/certification_agencies/data/repositories/custom_certification_repository.dart`
  (`updateAgency` name check passes `exceptId`, so an unchanged clashing
  name saves)
- Create: `lib/features/certification_agencies/domain/built_in_match.dart`
- Test: `test/features/certification_agencies/data/custom_agency_merger_test.dart`
- Test: `test/features/certification_agencies/domain/built_in_match_test.dart`
- Test: `test/features/certification_agencies/data/custom_certification_repository_test.dart`

**Interfaces:**
- Produces:
  `CertificationAgency? builtInMatching(String customName)` (trimmed,
  case-insensitive on `displayName` or `name`);
  `class AgencyMergePreview { final int certifications; final int courses; final List<String> otherDiverIds; }`;
  `class CustomAgencyMerger { Future<AgencyMergePreview> preview(String customId); Future<void> merge(String customId, CertificationAgency target, {required String actingDiverId}); }`

- [ ] **Step 1: Failing tests** (in-memory database, as the repository test
  builds it):
  - `builtInMatching(' idda ')` and `('IDDA')` return `idda`; `('Dive Club')` null.
  - merge moves `certifications.agency`, `courses.agency` and the `agency`
    inside `additional_credentials` JSON from the custom id to `'idda'`, for
    every diver's rows.
  - the agency's custom levels now have `agencyId == 'idda'`.
  - the custom agency row is gone and a deletion is logged for it.
  - every changed certification, course and level row is marked pending.
  - a non-owner gets `CertificationNotOwnerException` and nothing changes.
  - `preview` counts certifications and courses and lists other divers with
    references.
  - repository: updating only the colour of a custom agency named "IDDA"
    succeeds.
- [ ] **Step 2: Run**; Expected: FAIL.
- [ ] **Step 3: Implement** in one `_db.transaction`; read rows, rewrite
  in Dart (JSON decode and encode for credentials), write, mark pending; then
  `notifyLocalChange`. Find any other agency-id column with
  `grep -rn "agency" lib/core/database/tables` and cover it.
- [ ] **Step 4: Run** the three test files; Expected: PASS.
- [ ] **Step 5: Commit** `feat(certification-agencies): merge a custom agency into a built-in`.

### Task 9: Merge banner and confirmation

**Files:**
- Modify: `lib/features/certification_agencies/presentation/pages/certification_agency_edit_page.dart`
  (banner above the content when `builtInMatching` hits; action for the
  owner only; move banner and dialog into
  `widgets/agency_merge_banner.dart` to keep the page small)
- Modify: `lib/l10n/arb/app_*.arb` (banner, action, dialog title and body
  with counts and other divers' names, confirm button)
- Test: `test/features/certification_agencies/presentation/widgets/agency_merge_banner_test.dart`

- [ ] **Step 1: Failing tests:** owner sees "Switch to IDDA"; a non-owner
  sees the banner without the action; the dialog shows the counts and the
  other diver's name; confirming calls `merge` and pops back to the agencies
  list; cancelling changes nothing; no banner for a non-matching name.
- [ ] **Step 2: Run**; Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run**; Expected: PASS.
- [ ] **Step 5: Commit** `feat(certification-agencies): offer the merge on a matching custom agency`.

### Task 10: Finish

- [ ] `dart format .`, `flutter analyze`, the test files touched above by
  path, and the architecture tests only through the pre-push hook.
- [ ] After screenshots (picker sheet phone and desktop, light and dark;
  agencies page; currency rule dialog; merge banner) per the build-feature
  Screenshots section.
