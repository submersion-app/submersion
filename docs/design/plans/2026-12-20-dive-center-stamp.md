# Dive Center Stamp Implementation Plan

**Goal:** A dive center holds one stamp, taken from a photo and stored as a one-colour SVG, shown on the center's detail page and printed in the detailed PDF logbook's Official Stamp box (#6013).

**Architecture:** A nullable `dive_centers.stamp_svg` TEXT column (v460) carries the SVG through the entity, repositories, sync and conflicts. A pure Dart `StampVectorizer` turns a cropped photo into the SVG off the UI isolate; `StampSvg.parse` validates every document before it is saved or drawn. The photo comes through the shared `pickProfilePhoto` flow with a larger encode spec.

**Tech Stack:** Flutter, Riverpod, Drift (SQLite), `image`, `jovial_svg`, `pdf`.

**Spec:** `docs/design/specs/2026-12-20-dive-center-stamp-design.md`

## Global Constraints

- Tests first in every task; run only the test files a task names, by path.
- Every new ARB key goes into all 12 locales (ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh) next to its sibling keys, then `flutter gen-l10n`.
- No colour, spacing or radius literals in widgets (`docs/developer/ui-conventions.md`).
- Files stay under 800 lines; the vectorizer is split by step if it grows.
- No em-dashes or en-dashes as punctuation, no emoji.
- `dart format .` and `flutter analyze` clean before each commit.

## Delivery

Three PRs, each linked to the issue (`Refs #6013`, the last one `Closes #6013`):

1. **Storage and vectorizer** (Tasks 1 to 4): no visible change.
2. **Screens** (Tasks 5 to 7): screenshots before and after, light and dark, phone and desktop.
3. **PDF** (Task 8).

## Review Focus

1. An SVG that arrives by sync or restore with a `<script>`, an `href` or a foreign element is never drawn, in the app or in the PDF (Task 2, Task 7, Task 8).
2. A faint stamp in uneven light still traces; a photo of blank paper gives "no stamp found", not an empty SVG (Task 3).
3. Letters with holes (o, a, e, 8) keep their holes (Task 3, even-odd ring test).
4. A very detailed stamp stays under 64 KB or is refused with a message (Task 3).
5. Logo callers of `pickProfilePhoto` get byte-identical output after the `encodeSpec` parameter is added (Task 5).

---

### Task 1: Column, entity and repositories

**Files:**
- Modify: `lib/core/database/tables/site_tables.dart` (`TextColumn get stampSvg`, with a column comment)
- Create: `lib/core/database/migrations/helpers/dive_center_stamp_migrations.dart`
- Modify: `lib/core/database/migrations/app_database_migrations.dart` (part directive), `ladder/rungs_v454_onward.dart` (rung 460), `before_open_child_columns.dart`, `lib/core/database/database.dart` (`currentSchemaVersion`, `migrationVersions`)
- Modify: `lib/features/dive_centers/domain/entities/dive_center.dart`, `data/repositories/dive_center_repository.dart`, `lib/features/dive_log/data/repositories/dive_repository_impl.dart`, `lib/features/table_editor/entities/center_table_editor_entity.dart`, `presentation/editing/dive_center_edit_fields.dart`
- Modify: `lib/features/agent_access/data/writes/families/center_writes.dart` (keep the stamp); regenerate `sql_column_notes.generated.dart`
- Modify: `lib/features/settings/presentation/conflicts/catalogue/site_trip_fields.dart` (`stamp_svg`, opaque) and the ARB label `settings_conflict_field_stampSvg`
- Run: `dart run build_runner build --delete-conflicting-outputs`

- [ ] Write failing tests: migration from v459 adds the column; `before_open` re-adds a missing column; repository insert, update and read round trip; `copyWith` sets, keeps and clears; sync row mapping; agent edit keeps the stamp.
- [ ] Implement until green.
- [ ] Commit `feat(dive-centers): store a stamp SVG with each dive center`.

### Task 2: `StampSvg` validation

**Files:**
- Create: `lib/features/dive_centers/domain/value_objects/stamp_svg.dart`
- Test: `test/features/dive_centers/domain/value_objects/stamp_svg_test.dart`

- [ ] Tests: accepts a vectorizer-shaped document; rejects `<script>`, `href`/`xlink:href`, `style`, `<!ENTITY`, elements other than `svg`/`path`, a fill that is not `#rrggbb`, a non-numeric `viewBox`, more than 64 KB.
- [ ] Implement `StampSvg.parse(String) -> StampSvg?` and `StampSvg.maxBytes`.
- [ ] Commit `feat(dive-centers): validate a stamp SVG before it is used`.

### Task 3: `StampVectorizer`

**Files:**
- Create: `lib/features/dive_centers/domain/services/stamp_vectorizer.dart` (pipeline and result types)
- Create: `.../stamp_threshold.dart` (luminance, lighting flatten, Otsu, despeckle, ink colour)
- Create: `.../stamp_tracer.dart` (marching squares to closed rings, RDP simplification, path emission)
- Test: one test file per source file, with synthetic images built in the test

- [ ] Tests: a ring traces to two rings (outer and hole); "O8a" keeps holes; a stamp on a dark-to-light gradient traces with the same ring count as on flat paper; specks below the area limit vanish; blank paper returns `noInk`; a nearly black photo returns `noInk` or one bounded shape, never a full-frame path; a dense pattern returns `tooComplex` or fits under 64 KB; the ink colour of a blue stamp is blue within a tolerance; the `viewBox` hugs the ink; output passes `StampSvg.parse`; a threshold adjustment adds or removes ink monotonically.
- [ ] Implement; expose `Future<StampVectorOutcome> vectorizeStamp(Uint8List jpeg, {double inkAdjust, Color? ink})` running in `compute`.
- [ ] Commit `feat(dive-centers): turn a stamp photo into a one-colour SVG`.

### Task 4: Open PR 1

- [ ] `dart format .`, `flutter analyze`, the task test files, `python3 scripts/checks/check_docs_links.py`.
- [ ] PR description: Summary, `Refs #6013`, Screenshots section deleted (no UI paths touched), Browser: no device-only part.

### Task 5: Picker encode spec

**Files:**
- Modify: `lib/core/services/images/profile_photo_codec.dart` (`ImageEncodeSpec.stampSource`: square, 1600 px, quality 92)
- Modify: `lib/shared/widgets/profile_photo/profile_photo_picker.dart` (`encodeSpec` parameter, default `ImageEncodeSpec.avatar`)
- Test: existing picker and codec tests plus one for the new spec

- [ ] Test that the default output is unchanged for the logo and buddy callers, and that `stampSource` yields up to 1600 px.
- [ ] Implement; commit `feat(profile-photo): let a caller choose the encode size`.

### Task 6: Stamp editor sheet

**Files:**
- Create: `lib/features/dive_centers/presentation/widgets/stamp_editor_sheet.dart`
- Create: `lib/features/dive_centers/presentation/providers/stamp_vectorizer_providers.dart` (debounced re-trace)
- Modify: `lib/core/theme/app_colors.dart` (stamp paper and preset inks, with the reason they ignore the theme)
- Modify: the 12 ARB files

- [ ] Widget tests: shows photo and vector; slider re-traces after the debounce; colour choice changes the fill; Save returns the SVG; `noInk` and `tooComplex` show their messages and disable Save; side by side at desktop width, stacked at phone width; light and dark.
- [ ] Implement; commit `feat(dive-centers): a sheet to tune a stamp before saving it`.

### Task 7: Stamp section on the detail page

**Files:**
- Create: `lib/features/dive_centers/presentation/widgets/dive_center_stamp_section.dart` and `stamp_view.dart` (draws a validated `StampSvg` with `jovial_svg` on the paper surface)
- Modify: `presentation/pages/dive_center_detail_page_body.dart` and the editing flow, so Add, Replace and Remove go through the edit session like the logo
- Modify: `docs/user/buddies-and-dive-centers.md`

- [ ] Widget tests: empty state with Add stamp; filled state draws the stamp; an invalid stored SVG draws the empty state; Remove clears it; long locale labels do not overflow at phone width.
- [ ] Implement; capture screenshots (light, dark, phone, desktop, empty and filled) for the PR gist.
- [ ] Commit `feat(dive-centers): add, show and remove a dive center's stamp`; open PR 2 with `Refs #6013`.

### Task 8: Stamp in the detailed PDF

**Files:**
- Modify: `lib/core/services/pdf_templates/pdf_shared_components.dart` (`buildStampArea({String? svg})`, `pw.SvgImage` fitted in the box)
- Modify: `lib/core/services/pdf_templates/pdf_template_detailed.dart` (pass `dive.diveCenter?.stampSvg`, parsed once per center per export)
- Test: the PDF template tests

- [ ] Tests: a dive with a stamped center puts an `SvgImage` in the box; no center and no stamp keep the empty box; an invalid SVG keeps the empty box; an export of many dives sharing a center parses its stamp once.
- [ ] Implement; commit `feat(pdf): print the dive center's stamp in the Official Stamp box`; open PR 3 with `Closes #6013` and a screenshot of the exported page.
