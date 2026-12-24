# Automatic cover photo for trips Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A trip with photos and no chosen cover shows one of them in its page
header, worked out when shown, with a setting that is on by default.

**Architecture:** `CoverPhotoRepository` gains one read that ranks a trip's
qualifying media and returns the best three. A provider and one helper
(`watchShownTripCover`) turn that, the chosen cover and the setting into the
photo the page shows. Home reads the same shortlist.

**Tech Stack:** Dart, Flutter, Riverpod, Drift.

**Spec:** `docs/design/specs/2026-12-22-automatic-trip-cover-design.md`
(issue #6062)

## Global Constraints

- Nothing writes `trips.cover_media_id` or marks a trip pending for a pick.
- Only the trip page header and Home's Recent outings change. Trip list cards,
  sites and dives look exactly as before.
- Setting default: on. Column `diver_settings.auto_trip_cover`, schema v466 (shipped as v513: main moved past it first)
  (open PRs hold 463 to 465; check again before merge). The sync floor does
  not move.
- At most `CardPhotoTuning.maxPhotoAttempts` (3) photos are tried.
- A cover chosen by hand keeps its behaviour, placeholder included.
- Strings in all 12 ARB files; regenerate and commit nothing gitignored.
- Run only the test files named here, never a folder.

## Review Focus

- A chosen cover that no longer qualifies (its dive left the trip): the
  automatic photo shows, not an empty header. Task 4.
- A chosen cover still being read: no automatic photo flashes first. Task 4.
- A photo attached to two of the trip's dives: one entry, not two of the three
  attempts. Task 1.
- A trip with thousands of photos: three rows are hydrated, not all. Task 1.
- The database read fails: the header shows no photo and the page still works.
  Task 4.

---

### Task 1: Ranked automatic covers for a trip

**Files:**
- Create: `lib/features/media/domain/cover_ranking.dart`
- Modify: `lib/features/dashboard/domain/home_outings.dart` (remove
  `CoverCandidate` and `chooseOutingCover`)
- Modify: `lib/features/media/data/repositories/outing_cover_repository.dart`,
  `lib/features/dashboard/presentation/providers/home_outings_providers.dart`
  (imports, and `rankCovers(c).firstOrNull?.mediaId`)
- Modify: `lib/features/media/data/repositories/cover_photo_repository.dart`
- Create: `test/features/media/domain/cover_ranking_test.dart` (the
  `chooseOutingCover` group moves here from `home_outings_test.dart`)
- Create: `test/features/media/data/repositories/automatic_trip_cover_test.dart`

**Interfaces, produces:**
- `class CoverCandidate` without `diveId` being required (`String? diveId`).
- `List<CoverCandidate> rankCovers(Iterable<CoverCandidate> candidates)`: best
  first, in the order `chooseOutingCover` compares today.
- `Future<List<MediaItem>> CoverPhotoRepository.automaticTripCovers(String
  tripId, {String? viewerId, int limit = CardPhotoTuning.maxPhotoAttempts})`
- `Future<List<MediaItem>> CoverPhotoRepository.tripCovers(String tripId,
  {String? viewerId})`: `[chosen]` when the stored cover qualifies, else
  `automaticTripCovers`.

- [ ] **Step 1: Failing ranking tests.** Move the existing cases, asserting on
  `rankCovers(...).map((c) => c.mediaId)`. Add
  `'the whole order: tier, then photo before video, then time, then id'` over
  seven candidates.
- [ ] **Step 2: Failing repository tests** (`setUpTestDatabase`, setup as in
  `cover_photo_visibility_test.dart`):
  - `'a favourite dive photo leads, then a tagged one, then the earliest'`
  - `'photos on the trip itself and on a side trip count'`
  - `'an unconfirmed species tag does not lift a photo'`
  - `'documents, signatures and missing photos are left out'`
  - `'a photo on two dives of the trip is listed once'`
  - `'at most three are returned, however many qualify'`: 10 photos, length 3
  - `"another profile's dive photo is not picked for this viewer"`
  - `'reading a pick writes nothing'`: the trip's `cover_media_id`,
    `updated_at` and `hlc`, and the `sync_records` count, equal before and after
  - `'tripCovers gives the chosen cover alone'`, and `'... the automatic ones
    when the chosen photo left the trip'`
- [ ] **Step 3: Run both, expect failure** (`rankCovers` undefined):
  `flutter test test/features/media/domain/cover_ranking_test.dart test/features/media/data/repositories/automatic_trip_cover_test.dart`
- [ ] **Step 4: Implement.** The query applies `_qualifies(CoverOwner.trip,
  '?1', viewer: ...)` and `m.is_orphaned = 0`, and narrows first with
  `m.id IN (links on the trip or its side trips UNION links on its dives)` so
  the owner-link indexes are used. Rank in Dart, then hydrate only the first
  `limit` ids, in rank order.
- [ ] **Step 5: Run both plus** `test/features/dashboard/domain/home_outings_test.dart`
  and `test/features/media/data/repositories/outing_cover_repository_test.dart`.
  Expect PASS.
- [ ] **Step 6: Commit** `feat(media): rank a trip's photos as automatic covers`

### Task 2: The setting's storage (schema v466)

**Files:**
- Modify: `lib/core/database/tables/diver_settings_tables.dart`:
  `BoolColumn get autoTripCover => boolean().withDefault(const Constant(true))();`
- Create: `lib/core/database/migrations/helpers/auto_trip_cover_migrations.dart`:
  `_assertAutoTripCoverColumn()`, `INTEGER NOT NULL DEFAULT 1`
- Modify: `app_database_migrations.dart` (part), `ladder/rungs_v454_onward.dart`,
  `before_open_settings_columns.dart`, `database.dart` (version and ladder list)
- Modify: `sync_data_serializer.dart` (`'autoTripCover': true` in the defaults)
- Modify: `diver_settings_repository.dart` (three places, as
  `showTripCountryFlags`), `settings_providers.dart` (field, constructor default
  `true`, `copyWith`, `setAutoTripCover(bool)`, `autoTripCoverProvider`)
- Modify: `diver_settings_fields.dart` (conflict label), and the settings mocks
  that list every setter
- Regenerate: drift code, `sql_column_notes.generated.dart`
- Create: `test/core/database/migration_v466_auto_trip_cover_test.dart` (shape
  of the v458 test), `test/features/settings/data/repositories/diver_settings_repository_auto_trip_cover_test.dart`
- Modify: `every_setter_waits_for_load_test.dart` (one line)

**Interfaces, produces:** `AppSettings.autoTripCover`, `autoTripCoverProvider`
(`Provider<bool>`), `SettingsNotifier.setAutoTripCover(bool)`.

- [ ] **Step 1: Failing tests.** Migration: in the ladder, floor not moved,
  upgrade from 462 reads true, beforeOpen heals, idempotent with a stored 0.
  Repository: a new diver reads true; `false` survives a round trip; a synced
  row from a peer without the key keeps this device's `false`.
- [ ] **Step 2: Implement, run build_runner** (unfiltered) **and**
  `dart run tool/generate_sql_column_notes.dart`.
- [ ] **Step 3: Run the three test files.** Expect PASS.
- [ ] **Step 4: Commit** `feat(settings): store whether trips pick their own cover (schema v466)`

### Task 3: The switch in Settings

**Files:**
- Modify: `lib/features/settings/presentation/pages/section_appearance_page.dart`
  (`hasTripDetails` on the `trips` config; heading, then the switch, after
  Table Mode). The page is over 800 lines, so the tile is its own widget:
- Create: `lib/features/settings/presentation/widgets/auto_trip_cover_tile.dart`
- Modify: `lib/l10n/arb/app_*.arb` (12 files), then `flutter gen-l10n`
- Create: `test/features/settings/presentation/widgets/auto_trip_cover_tile_test.dart`

**Copy (English):**

| Key | Text |
| --- | --- |
| `settings_appearance_header_tripDetails` | Trip Details |
| `settings_appearance_autoTripCover` | Automatic trip photo |
| `settings_appearance_autoTripCover_subtitle` | Show one of the trip's photos at the top of its page until you choose a cover photo |
| `settings_conflict_field_autoTripCover` | Automatic trip photo |
| `media_cover_automatic` | Picked automatically |

- [ ] **Step 1: Failing tests.** `'on by default, and a tap turns it off'`;
  `'the Trips appearance page has the switch, the Dives page does not'`.
- [ ] **Step 2: Implement, translate, regenerate.**
- [ ] **Step 3: Run the new test and** `section_appearance_page_test.dart`.
- [ ] **Step 4: Commit** `feat(settings): Automatic trip photo switch`

### Task 4: The trip page header

**Files:**
- Modify: `lib/features/media/presentation/widgets/cover_band.dart`
  (`final VoidCallback? onImageFailed`, passed to `MediaItemView`)
- Modify: `lib/features/media/presentation/widgets/cover_editor.dart`
  (`final Widget? automaticBand` on `CoverEditor`, drawn with the caption
  `media_cover_automatic` when no held cover is shown)
- Modify: `lib/features/media/presentation/providers/cover_photo_providers.dart`
- Create: `lib/features/trips/presentation/providers/shown_trip_cover.dart`
- Modify: `trip_header_card_editor.dart`, `trip_story_trip_page.dart`
- Test: `cover_photo_providers_test.dart`, `cover_band_test.dart`,
  `trip_header_rows_cover_test.dart`, `trip_header_card_editor_test.dart`,
  `trip_story_trip_page_test.dart`

**Interfaces, consumes:** Task 1's `automaticTripCovers`, Task 2's
`autoTripCoverProvider`. **Produces:**
- `automaticTripCoverProvider`: `Provider.autoDispose.family<MediaItem?,
  String>`: the first of the trip's shortlist not in `failedCardPhotosProvider`,
  or null. The read behind it logs an error and gives an empty list.
- `typedef ShownTripCover = ({MediaItem item, bool isAutomatic});`
- `ShownTripCover? watchShownTripCover(WidgetRef ref, BuildContext context,
  Trip trip)`

Rules of `watchShownTripCover`, in order:
1. The held id (the sitting's, or the stored one) is set and still loading: null.
2. It is set and qualifies: that photo, not automatic.
3. The setting is off: null.
4. Otherwise `automaticTripCoverProvider(trip.id)`, automatic.

- [ ] **Step 1: Failing tests.**
  - `'no chosen cover shows the automatic photo'`
  - `'a chosen cover wins'`
  - `'a chosen cover that no longer qualifies gives way to the automatic one'`
  - `'nothing automatic shows while the chosen cover is read'`
  - `'with the setting off the header is as before'`
  - `'a trip with no photos is as before'`
  - `'a photo that cannot be drawn gives way to the next'`
  - `'after three failures the header has no band and no gap'`
  - `'a failed read leaves the header as before'`
  - `'a chosen cover that cannot be drawn keeps its placeholder'`
  - editor: `'the unlocked header says the photo was picked automatically and
    offers no Remove'`; `'removing a chosen cover brings the automatic one back'`
  - story page: `'the totals join the automatic cover card'`; the same at 390 pt
    wide with twice the text size
- [ ] **Step 2: Implement; run the five files.** Expect PASS.
- [ ] **Step 3: Commit** `feat(trips): pick the trip header photo automatically`

### Task 5: Home shows the same photo

**Files:**
- Modify: `home_outings_providers.dart` (`HomeOuting.nextCovers`,
  `List<MediaItem>`, default empty; trip outings read `tripCovers`), and
  `lib/features/dashboard/presentation/widgets/outing_card.dart` (a cover that
  fails gives way to the next, then the map or skyline)
- Test: `home_outings_providers_test.dart`, `recent_outings_panel_test.dart`

- [ ] **Step 1: Failing tests.** `'a trip shows the cover its diver chose'`;
  `'a trip with none shows the pick its page shows'` (compare with
  `automaticTripCovers(...).first`); `'choosing a cover updates Home'`;
  `'an outing without a trip picks as before'`; card: `'a cover that cannot be
  drawn gives way to the next'`.
- [ ] **Step 2: Implement; run both files.** Expect PASS.
- [ ] **Step 3: Commit** `feat(home): Recent outings shows a trip's own cover`

### Task 6: Finish

- [ ] `dart format .` and `flutter analyze`: no changes, no issues.
- [ ] After screenshots of the before set: trip page (phone and desktop width),
  unlocked header, Settings > Appearance > Trips, Home card.
