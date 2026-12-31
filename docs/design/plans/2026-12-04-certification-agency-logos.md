# Certification Agency Logos Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show the real logo of each of the 15 built-in certification agencies on the e-card, the exported card image, the certification list and detail header, the course thumbnail and the agencies list (issue #5349).

**Architecture:** One PNG per agency ships in `assets/certification_agencies/`, looked up by a getter on `CertificationAgency`. A shared `AgencyLogoTile` widget draws the logo on a white tile, or today's four-letter badge when the agency has no logo; the e-card draws the logo on a white plate, and the canvas renderer loads the same PNG.

**Tech Stack:** Flutter, `Image.asset`, `dart:ui` canvas, flutter_test.

**Spec:** `docs/design/specs/2026-12-04-certification-agency-logos-design.md`

## Global Constraints

- Every logo sits on white in both themes; a logo is never drawn straight on a theme surface or the agency gradient.
- Logos are fitted inside their box (`BoxFit.contain`), never cropped.
- Custom agencies and `CertificationAgency.other` keep today's four-letter badge and white name text.
- Spacing and radii from `Spacing` / `Radii` (`lib/core/theme/spacing.dart`); off-scale values are named constants with a doc comment. No colour literals in widgets: the fixed white goes in `AppColors.logoPlate` with a doc comment saying why it ignores the theme.
- The logo is decorative where the agency name is already in the same row or card (`excludeFromSemantics: true`); where it replaces the only visible name (e-card header), it carries the agency name as its semantic label.

## Review Focus

- A certification whose stored agency id is unknown or a deleted custom agency: the catalog's fallback entry shows the badge, not a broken image.
- A wide wordmark (DAN, GUE) in the 48 px square tile: fitted, not clipped; asserted by the tile test checking `BoxFit.contain`.
- Dark mode: the tile and plate stay white; asserted by pumping the tile under `submersionDark` and reading the decoration colour.
- The exported card image for a custom agency still draws the name text and no plate.
- A missing asset file for a built-in agency: caught by the asset existence test, never at run time.

---

### Task 1: Logo assets, lookup and trademark notice

**Files:**
- Create: `assets/certification_agencies/<enum name>.png` (15 files, already prepared)
- Create: `assets/licenses/certification_agency_logos.txt`
- Create: `lib/features/certification_agencies/presentation/agency_logo_attribution.dart`
- Modify: `lib/core/constants/certification_enums.dart` (getter on `CertificationAgency`)
- Modify: `lib/core/bootstrap/bootstrap_shared.dart` (register the notice)
- Modify: `pubspec.yaml` (asset folder)
- Test: `test/core/constants/certification_agency_logo_test.dart`

**Interfaces:**
- Produces: `String? get logoAsset` on `CertificationAgency`: `'assets/certification_agencies/${name}.png'` for every value except `other`, which returns null.
- Produces: `AgencyLogoAttribution.registerLicense()`, a static void that adds the notice under the package name `Certification agency logos`.

- [ ] **Step 1: Write the failing tests**: `every built-in agency except other has a logo file` (for each `CertificationAgency.values` except `other`, `logoAsset` is non-null and `File(logoAsset!).existsSync()` is true), and `other has no logo` (`CertificationAgency.other.logoAsset` is null).
- [ ] **Step 2: Run** `flutter test test/core/constants/certification_agency_logo_test.dart`; expect a compile failure on `logoAsset`.
- [ ] **Step 3: Implement** the getter, add `- assets/certification_agencies/` under `flutter: assets:` in `pubspec.yaml`, write the notice (the logos are trademarks of their owners, used only to identify the agency that issued a certification; one line per agency naming its source from the spec's Sources table), and `AgencyLogoAttribution.registerLicense()` modelled on `BrandTypography.registerLicense()`, called beside it in `bootstrap_shared.dart`.
- [ ] **Step 4: Run** the test; expect PASS.
- [ ] **Step 5: Commit** `feat(certifications): ship certification agency logo assets`.

### Task 2: AgencyLogoTile widget

**Files:**
- Create: `lib/features/certification_agencies/presentation/widgets/agency_logo_tile.dart`
- Modify: `lib/core/theme/app_colors.dart` (`logoPlate`)
- Test: `test/features/certification_agencies/presentation/widgets/agency_logo_tile_test.dart`

**Interfaces:**
- Consumes: `CertificationAgency.logoAsset` (Task 1), `AgencyEntry` (`builtIn`, `localizedName(l10n)`).
- Produces: `AgencyLogoTile({required AgencyEntry agency, required double width, required double height, required double radius, required double badgeFontSize})`. With a logo: a white (`AppColors.logoPlate`) box with a hairline `colorScheme.outlineVariant` border, `radius` corners, inner padding `Spacing.s4`, and `Image.asset(logoAsset, fit: BoxFit.contain, excludeFromSemantics: true)`. Without one: today's badge (`primaryContainer` fill, the first four characters of the localized name in bold `onPrimaryContainer` at `badgeFontSize`).
- Produces: `static String abbreviate(String name)`, the four-character rule, used by every badge.

- [ ] **Step 1: Write the failing tests**: `built-in agency shows its logo` (PADI entry: finds one `Image` whose `image` is `AssetImage('assets/certification_agencies/padi.png')` and whose `fit` is `BoxFit.contain`); `custom agency shows the badge` (custom entry named "Blue Reef Academy": finds text `Blue`, no `Image`); `other shows the badge`; `the tile stays white in dark mode` (pumped under `submersionDark`, the tile's `BoxDecoration.color` equals `AppColors.logoPlate`).
- [ ] **Step 2: Run** the test file; expect a compile failure.
- [ ] **Step 3: Implement** the widget and `AppColors.logoPlate`.
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(certifications): add the agency logo tile`.

### Task 3: Logo tiles in the list, detail header, course thumbnail and agencies list

**Files:**
- Modify: `lib/features/certifications/presentation/widgets/certification_list_content.dart` (`_buildLeadingIcon`, drop `_agencyBadge`)
- Modify: `lib/features/certifications/presentation/pages/certification_detail_page.dart` (`_buildHeader`, drop `_agencyBadge` and the unused `_abbreviateAgency`)
- Modify: `lib/features/courses/presentation/widgets/course_certification_thumbnail.dart` (`_buildBadge`, drop `_abbreviate`)
- Modify: `lib/features/certification_agencies/presentation/pages/certification_agencies_page.dart` (leading of the built-in rows)
- Test: `test/features/certifications/presentation/widgets/certification_list_agency_logo_test.dart`, `test/features/courses/presentation/widgets/course_certification_thumbnail_test.dart` (add cases)

**Interfaces:**
- Consumes: `AgencyLogoTile` (Task 2), `context.certificationCatalog.agency(id)`.

Sizes, matching today's boxes: list tile 48x48, radius `Radii.r8`, badge 12; detail header 80x80, `Radii.r16`, badge 20; course thumbnail `CourseCertificationThumbnail.width` x `.height`, its `radius`, badge 11; agencies list 40x40, `Radii.r8`, with the custom rows keeping `AgencySwatch`.

- [ ] **Step 1: Write the failing tests**: list tile for a PADI certification finds the PADI `AssetImage`; list tile for a custom agency finds the badge text; course thumbnail with no photo and agency `ssi` finds the SSI `AssetImage`; course thumbnail with a front photo still shows the photo and no logo.
- [ ] **Step 2: Run** both files; expect FAIL.
- [ ] **Step 3: Replace** each hand-built badge with `AgencyLogoTile`, and the agencies list's built-in leading swatch with a 40 px tile.
- [ ] **Step 4: Run** both files and the existing tests of the changed files (`certification_list_content_test.dart`, `certification_list_tile_chevron_test.dart`, `certification_list_tile_date_format_test.dart`, `course_card_test.dart`, `course_list_content_test.dart`, and any `test/features/certification_agencies/presentation/pages/certification_agencies_page_test.dart`); expect PASS.
- [ ] **Step 5: Commit** `feat(certifications): show agency logos in lists and headers`.

### Task 4: Logo plate on the e-card front

**Files:**
- Modify: `lib/features/certifications/presentation/widgets/certification_ecard_front.dart` (`_buildHeader`)
- Test: `test/features/certifications/presentation/widgets/certification_ecard_test.dart` (add cases)

**Interfaces:**
- Consumes: `CertificationAgency.logoAsset`, `AppColors.logoPlate`.

The plate: `AppColors.logoPlate` fill, `Radii.r6` corners, padding `Spacing.s4` x `Spacing.s8`, image height a named constant `_logoHeight = 22` (doc: sized to the white name text it replaces), `BoxFit.contain`, width capped at half the card. `Semantics(label: agency name)` around it, image excluded.

- [ ] **Step 1: Write the failing tests**: `generated front shows the agency logo on a plate` (PADI: finds the PADI `AssetImage`, and no `Text('PADI')` in the header); `custom agency front keeps the name text`; `the plate is labelled with the agency name for screen readers` (`find.bySemanticsLabel('PADI')`).
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement** the plate in `_buildHeader`.
- [ ] **Step 4: Run** the ecard test file and `certification_ecard_grid_test.dart`; expect PASS.
- [ ] **Step 5: Commit** `feat(certifications): put the agency logo on the e-card`.

### Task 5: Logo in the exported card image

**Files:**
- Modify: `lib/features/certifications/presentation/services/certification_card_renderer.dart`
- Test: `test/features/certifications/presentation/services/certification_card_renderer_test.dart` (add cases)

**Interfaces:**
- Produces: `static Future<ui.Image?> _loadLogo(String asset)` (via `rootBundle.load` and `ui.instantiateImageCodec`, null on any error so the card still renders with the name text).

The plate at the card's top left (x 32, y 32), height 44 (the 22 px plate at the 800 px card's 2x scale), white rounded rect radius 8, image fitted inside with 8 px padding; when the logo is null, draw the name text as today.

- [ ] **Step 1: Write the failing tests**: `PADI card draws a white plate top left` (decode the PNG bytes, read pixel (36, 36), expect opaque white); `custom agency card has no plate` (same pixel is not white).
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement**.
- [ ] **Step 4: Run** the renderer test file; expect PASS.
- [ ] **Step 5: Commit** `feat(certifications): draw the agency logo on the shared card image`.

### Task 6: Format, analyze, after screenshots

- [ ] `dart format .`, `flutter analyze` (no issues), and the changed test files by path.
- [ ] After screenshots via the throwaway goldens (`--dart-define=STAGE=after`), light and dark.
