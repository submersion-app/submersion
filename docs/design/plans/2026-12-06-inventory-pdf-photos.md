# Gear Photos in the Inventory PDF Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The equipment inventory PDF prints each item's cover photo in its
table row and a Photos section of every item's identification photos after the
tables, scaled to a size budget.

**Architecture:** Pure domain helpers pick an item's photos and the print size.
An `InventoryPhotoLoader` in the equipment data layer resolves and scales them
(downloading when needed) and never throws. The export step attaches the result
to the `InventoryReport`, and the PDF service only draws it.

**Tech Stack:** Flutter, Riverpod, Drift, `pdf` 3.13, the media resolver
registry, `resizeToJpegFileNative` (media_store).

**Spec:** `docs/design/specs/2026-12-06-inventory-pdf-photos-design.md`

## Global Constraints

- Up to 4 photos per item: the valid cover first, then the newest. "+N more"
  notes the rest.
- Stills only (`MediaType.photo`), from `GearPhotoRepository.identificationPhotos`.
- Long edge: `clamp(1000 * sqrt(133 / n), 600, 1000)` px, where `n` is the total
  photo count. JPEG quality 80.
- Gallery reads go through `resolveThumbnail(edge x edge)`; photo_manager
  already allows network access on that path (`PMManager.m:519`). Local
  files and bookmarks go through `resolve()` (their `resolveThumbnail` is
  capped at 512 px). When the native answer is unavailable, fall back to the
  store's `tryResolveRemote(item, thumbnail: false)`.
- The loader never throws. A photo it can't read becomes an unavailable entry,
  and its staging file is deleted either way.
- `includePhotos` defaults to true. The switch is hidden, and photos are off,
  when `deviceCapabilities.mediaAttach` is false.
- One `pw.MemoryImage` per photo (no dpi), shared by the table cell and the
  section, so a cover is embedded once.
- All copy lives in l10n in every locale (ar de en es fr he hu it ja nl pt zh).
  No em-dashes or en-dash punctuation anywhere.
- Run only the test files this plan names, by path. Never a folder.

## Review Focus

1. A cover id that no longer qualifies (deleted, now a check-in photo, a
   video): no cover; the photos print newest first and the table cell shows an
   empty frame. Test: Task 1 `pickInventoryPhotos` "stale cover".
2. An undecodable source (an HEIC on a platform that can't read it, a truncated
   file): an unavailable entry, the export goes on, and the staging file is
   deleted. Test: Task 2 "undecodable source".
3. A resolver that throws, or a registry with no resolver for a type: an
   unavailable entry, never a failed export. Test: Task 2 "resolver throws".
4. Photos on with no item having any photo: an empty-frame column, no Photos
   heading, and no unavailable footnote. Test: Task 3 "no photos anywhere".
5. A part under an assembly: its photos print under its own name in the same
   group. Test: Task 3 "part photos".

---

## File Structure

- Create `lib/features/equipment/domain/reports/inventory_photos.dart`: the
  `InventoryPhoto` and `InventoryItemPhotos` values, `pickInventoryPhotos`, and
  `inventoryPhotoEdge`.
- Modify `lib/features/equipment/domain/reports/inventory_report.dart`:
  `InventoryReportOptions.includePhotos`, `InventoryReport.photos`, and
  `withPhotos`.
- Create `lib/features/equipment/data/services/inventory_photo_loader.dart`:
  the loader.
- Modify `lib/features/equipment/presentation/providers/equipment_report_providers.dart`:
  `inventoryPhotoLoaderProvider`.
- Create `lib/core/services/export/pdf/inventory_photo_pdf_parts.dart`: the
  thumbnail cell, the Photos section, and the image cache.
- Modify `lib/core/services/export/pdf/equipment_inventory_pdf_export_service.dart`:
  the column, the section, and the footnote.
- Modify `lib/features/settings/presentation/providers/equipment_report_exports.dart`:
  load and attach photos, with progress.
- Modify `lib/features/transfer/presentation/widgets/inventory_report_sheet.dart`:
  the switch.
- Modify `lib/l10n/arb/app_*.arb` (12 files) and regenerate.

---

### Task 1: Domain values, photo pick and print size

**Files:**
- Create: `lib/features/equipment/domain/reports/inventory_photos.dart`
- Modify: `lib/features/equipment/domain/reports/inventory_report.dart`
- Test: `test/features/equipment/domain/reports/inventory_photos_test.dart`,
  `test/features/equipment/domain/reports/inventory_report_test.dart`

**Interfaces:**
- Produces:
  - `class InventoryPhoto { final Uint8List? jpeg; bool get isAvailable; }`,
    where `const InventoryPhoto.unavailable()` has a null `jpeg`.
  - `class InventoryItemPhotos { final List<InventoryPhoto> photos; final bool firstIsCover; final int leftOut; InventoryPhoto? get cover; }`.
    `cover` is the first photo when `firstIsCover`.
  - `({List<MediaItem> picked, bool firstIsCover, int leftOut}) pickInventoryPhotos(List<MediaItem> identification, MediaItem? cover)`
  - `const inventoryPhotosPerItem = 4; const inventoryPhotoMaxEdge = 1000; const inventoryPhotoMinEdge = 600; const inventoryPhotoBudgetCount = 133; const inventoryPhotoJpegQuality = 80;`
  - `int inventoryPhotoEdge(int photoCount)`
  - `InventoryReportOptions.includePhotos` (bool, default true, in `props`)
  - `InventoryReport.photos` (`Map<String, InventoryItemPhotos>`, default
    `const {}`) and `InventoryReport withPhotos(Map<String, InventoryItemPhotos> photos)`

- [ ] **Step 1: Write the failing tests** in `inventory_photos_test.dart`:
  - `pickInventoryPhotos` "cover first, then newest": identification
    `[p3, p2, p1]` (newest first) with cover `p1` gives picked `[p1, p3, p2]`,
    `firstIsCover` true, and `leftOut` 0.
  - "caps at four": 6 photos with no cover gives the first 4, `firstIsCover`
    false, and `leftOut` 2.
  - "stale cover": a cover not in the list gives the newest-first list and
    `firstIsCover` false.
  - "drops videos": a `MediaType.video` row is never picked and doesn't count
    toward `leftOut`.
  - `inventoryPhotoEdge`: 0 to 1000, 133 to 1000, 266 to 707
    (`(1000*sqrt(0.5)).round()`), 10000 to 600.
- [ ] **Step 2: Add to `inventory_report_test.dart`:** `withPhotos` returns a
  report with the same groups and totals and the given `photos`. The default
  options have `includePhotos` true, and two options that differ only in
  `includePhotos` are not equal.
- [ ] **Step 3: Run** `flutter test test/features/equipment/domain/reports/inventory_photos_test.dart test/features/equipment/domain/reports/inventory_report_test.dart`.
  Expected: FAIL (undefined names).
- [ ] **Step 4: Implement** the file and the report fields. `inventoryPhotoEdge`
  rounds, and treats a count of 0 as 1000.
- [ ] **Step 5: Run the same command.** Expected: PASS.
- [ ] **Step 6: Commit:** `feat(equipment): pick and size gear photos for the inventory`

### Task 2: Photo loader

**Files:**
- Create: `lib/features/equipment/data/services/inventory_photo_loader.dart`
- Modify: `lib/features/equipment/presentation/providers/equipment_report_providers.dart`
- Test: `test/features/equipment/data/services/inventory_photo_loader_test.dart`

**Interfaces:**
- Consumes: Task 1.
- Produces:
  ```dart
  class InventoryPhotoLoader {
    InventoryPhotoLoader({
      required Future<List<MediaItem>> Function(String equipmentId) identificationPhotos,
      required Future<MediaItem?> Function(String equipmentId, String coverId) coverFor,
      required MediaSourceResolverRegistry registry,
      required Future<MediaSourceData?> Function(MediaItem item) remote,
      required Future<File> Function() stagingFile,
      Future<ImageResizeResult> Function(ImageResizeRequest request) resize = resizeToJpegFileNative,
    });
    /// Items in print order. Never throws.
    Future<Map<String, InventoryItemPhotos>> load(
      List<EquipmentItem> items, {
      void Function(int done, int total)? onProgress,
    });
  }
  final inventoryPhotoLoaderProvider = Provider<InventoryPhotoLoader>(...);
  ```
  The provider wires `gearPhotoRepositoryProvider`,
  `mediaSourceResolverRegistryProvider`, and `mediaStoreRuntimeProvider`
  (remote is `runtime?.resolver.tryResolveRemote(item, thumbnail: false)`,
  null when there is no runtime). `stagingFile` creates a uniquely named
  `.jpg` in `Directory.systemTemp` with `p.join`.

- [ ] **Step 1: Write the failing tests.** Fake resolvers, a fake `resize` that
  writes known bytes to `destinationPath` and returns `written`, and a staging
  dir from `Directory.systemTemp.createTemp`, cleaned up in `addTearDown`:
  - "gallery photo reads a sized thumbnail": the platformGallery resolver's
    `resolveThumbnail` gets `Size(1000, 1000)` for a 1-photo load. Its bytes
    go through `resize` (`fromBytes`, `maxDimension` 1000, `jpegQuality` 80),
    and the entry holds the resized bytes.
  - "local file reads the original": the localFile resolver's `resolve` (not
    `resolveThumbnail`) is called, and `resize` gets `fromFile` with that
    path.
  - "falls back to the store": a native `UnavailableData` makes `remote` run,
    and its `FileData` is resized.
  - "edge follows the count": 200 photos across items give `maxDimension`
    `inventoryPhotoEdge(200)` on every resize call.
  - "undecodable source": `resize` returns `undecodable`, so the entry is
    unavailable, and the staging dir is empty afterwards.
  - "resolver throws": the entry is unavailable and the other photos still
    load.
  - "progress": `onProgress` is called `(1,3)`, `(2,3)`, `(3,3)` for three
    photos.
  - "items without photos are absent from the map", and "cover order and
    leftOut carry through" (via `pickInventoryPhotos`).
- [ ] **Step 2: Run** `flutter test test/features/equipment/data/services/inventory_photo_loader_test.dart`.
  Expected: FAIL.
- [ ] **Step 3: Implement.** First pass: pick every item's photos (the cover is
  looked up only when `item.coverMediaId != null`) and total them. Second pass:
  load one photo at a time with `inventoryPhotoEdge(total)`. Every read and
  resize is wrapped in try/catch, and the staging file is deleted in
  `finally`.
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit:** `feat(equipment): load gear photos for the inventory PDF`

### Task 3: PDF rendering

**Files:**
- Create: `lib/core/services/export/pdf/inventory_photo_pdf_parts.dart`
- Modify: `lib/core/services/export/pdf/equipment_inventory_pdf_export_service.dart`
- Modify: the l10n ARB files (the PDF strings), then regenerate
- Test: `test/core/services/export/pdf/equipment_inventory_pdf_export_service_test.dart`

**Interfaces:**
- Consumes: Task 1 (`report.photos`, `options.includePhotos`).
- Produces:
  - l10n `equipmentReport_pdf_photosHeading` "Photos",
    `equipmentReport_pdf_photoUnavailable` "Not on this device",
    `equipmentReport_pdf_morePhotos(int count)` "+{count} more", and
    `equipmentReport_pdf_photosUnavailableNote(int count)`, plural:
    "1 photo is not on this device and prints as an empty frame." /
    "{count} photos are not on this device and print as empty frames."
  - The parts: `class InventoryPdfImages { pw.MemoryImage? of(InventoryPhoto photo); }`
    (one instance per photo, kept in an identity map),
    `pw.Widget inventoryCoverCell(InventoryItemPhotos? photos, InventoryPdfImages images)`,
    and
    `List<pw.Widget> inventoryPhotoSection({required AppLocalizations l10n, required InventoryReport report, required String Function(InventoryGroup) groupTitle, required InventoryPdfImages images})`.

- [ ] **Step 1: Write the failing tests.** A real 8x8 JPEG made with
  `package:image`. Count embedded images by counting `/Subtype /Image` in the
  PDF bytes, decoded latin1.
  - "photos off prints as before": no "Photos" text, and 0 images.
  - "cover in table and section, embedded once": an item with one cover photo
    and `includePhotos` gives the text "Photos" and 1 image.
  - "+N more": `leftOut` 2 prints "+2 more".
  - "unavailable photo": the text has "Not on this device" and the footnote
    "1 photo is not on this device and prints as an empty frame.".
  - "no photos anywhere": photos on with empty `photos` gives no "Photos"
    heading, no note, and 0 images.
  - "part photos": a part with photos is listed under its own name in the
    section.
  - "item heading carries make and serial": the section text holds
    "Apeks XTX50" and the serial "SN-4471".
- [ ] **Step 2: Run** `flutter test test/core/services/export/pdf/equipment_inventory_pdf_export_service_test.dart`.
  Expected: the new tests FAIL.
- [ ] **Step 3: Implement.**
  - The cover column, about 14 mm, is only there when `includePhotos`. It
    shows a square `pw.Image` with `BoxFit.cover` in a 10 mm box, or an
    outlined frame.
  - The section follows the last group: the heading, then the group headings
    (re-using `groupHeading`) for groups with at least one photographed row.
    Each item block is a name line (indented by depth), then a make and serial
    line, then a two-column `pw.Wrap` of photos at about 85 mm wide with
    `BoxFit.contain`, plus the "+N more" note. Wrap each block in a
    `pw.Column` that won't split mid-row.
  - The unavailable note joins the footnote (and the footnote prints when
    prices are hidden but photos are unavailable).
  - Add the strings to all 12 ARB files and run `flutter gen-l10n`.
- [ ] **Step 4: Run the same command.** Expected: PASS (old and new tests).
- [ ] **Step 5: Commit:** `feat(equipment): print gear photos in the inventory PDF`

### Task 4: Export wiring and the options switch

**Files:**
- Modify: `lib/features/settings/presentation/providers/equipment_report_exports.dart`
- Modify: `lib/features/transfer/presentation/widgets/inventory_report_sheet.dart`
- Modify: the l10n ARB files, then regenerate
- Test: `test/features/settings/presentation/providers/export_equipment_reports_test.dart`,
  `test/features/transfer/presentation/widgets/inventory_report_sheet_test.dart`

**Interfaces:**
- Consumes: Task 1 (`withPhotos`, `includePhotos`), Task 2
  (`inventoryPhotoLoaderProvider`, `load`).
- Produces: the l10n strings
  `settings_export_progress_inventoryPhotos(int done, int total)`
  "Adding photos ({done} of {total})",
  `equipmentReport_sheet_includePhotos` "Include photos", and
  `equipmentReport_sheet_includePhotosHelp` "Each item's cover in the list and
  its photos after it", plus `InventoryReportSheet.photosKey`.

- [ ] **Step 1: Write the failing tests.**
  - Exports: override `inventoryPhotoLoaderProvider` with a fake that records
    calls and returns `{'a': ...}`.
    - "attaches photos when included": `_FakeExport` captures the report, and
      `report.photos` has `'a'`.
    - "skips loading when photos are off": with
      `InventoryReportOptions(includePhotos: false)` the loader is never
      called.
    - "progress message counts photos": the fake calls
      `onProgress(1, 2)`, and a listener sees the message
      "Adding photos (1 of 2)".
    - "empty inventory never loads photos".
  - Sheet:
    - "photos switch defaults on and is returned": toggle it, and the popped
      options have `includePhotos` false.
    - "hidden without media access": override `deviceCapabilitiesProvider`
      with `mediaAttach` false. There is no `photosKey`, and the popped
      options have `includePhotos` false.
- [ ] **Step 2: Run** `flutter test test/features/settings/presentation/providers/export_equipment_reports_test.dart test/features/transfer/presentation/widgets/inventory_report_sheet_test.dart`.
  Expected: the new tests FAIL.
- [ ] **Step 3: Implement.** Give `_runReportExport` an optional
  `Future<R> Function(R report)? prepare` that runs after the empty check.
  Inventory passes one that, when `options.includePhotos`, calls
  `loader.load` with the report's printed items (the groups' rows in order)
  and an `onProgress` that sets the state message, then returns
  `report.withPhotos(...)`. The sheet adds a `SwitchListTile` under the
  prices switch. Add the strings to all 12 ARB files and regenerate.
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit:** `feat(equipment): include photos switch for the inventory export`

### Task 5: Checks and screenshots

- [ ] `dart format .`, `flutter analyze` (no issues), and the six test files
  above by path. Run the architecture guard only through the pre-push hook.
- [ ] Screenshots (after), all headless, with no app window and no dev
  build (a dev build can pull the owner's synced log): the options sheet with
  the switch, light and dark, as a throwaway widget golden under plain
  `flutter test`, deleted after capture; and pages of a sample PDF (table
  with thumbnails, the Photos section) written by a scratch test from
  `generateBytes` with stand-in photos and rasterized per page with a scratch PDFKit Swift script (this Mac has no pdftoppm). Take
  the before shots of the sheet and the table the same way, before Task 3
  begins.
