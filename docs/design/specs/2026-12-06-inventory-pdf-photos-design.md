# Gear photos in the equipment inventory PDF

Issues: #2024 (Adding pictures to equipment), #2148 (Add photos to Equipment
pages, "useful for insurance purposes").

## Intent

Gear already has photos and a cover image (#3355, PR #4381, v1.8.5): the
Photos card on a gear page holds identification shots (the item, its serial
label, its markings), and one of them can stand for the item. What both issues
still lack is the reason #2148 gives: insurance. The equipment inventory PDF
(Transfer > Inventory) is the document a diver hands an insurer, and it prints
no photos. An insurer asks for a picture of each item and of its serial label.

This change prints the gear's photos in the inventory PDF.

## Goals

- Each table row shows the item's cover photo as a small thumbnail.
- A Photos section after the tables shows each item's identification photos
  large enough to read a serial label.
- The diver can leave photos out (a customs list, a quick packing list).
- The export never fails because a photo cannot be read.

## Non-goals

- No change to how gear photos are added, stored or chosen as cover.
- No photos in the service report or the maintenance log.
- Check-in photos (condition evidence on an observation) are not printed.

## Anti-goals

- A PDF too large to email: photos are scaled to a size budget, never
  embedded at full size.
- A frozen app on a large inventory: decoding runs off the UI thread, one
  photo at a time.
- Copying photos into app storage: photos stay links (owner rule); the PDF is
  the only place the scaled copies land.

## Approaches

1. **A photo loader in the export step; the PDF service only draws
   (picked).** After the report loads, a loader resolves each printed item's
   identification photos through the media resolver registry (local files,
   bookmarks, the platform gallery) with the media store as the cross-device
   fallback, and scales each to a small JPEG with the existing
   `resizeToJpegFileNative` (HEIC-safe on Apple platforms, decodes while
   scaling, off the UI isolate). The report is handed to the PDF service with
   the photos attached, so the service stays bytes in, PDF out.
2. **`mediaBytesProvider` plus `package:image`.** Least new code, but holds
   every full-size original in memory and cannot decode HEIC, which most
   iPhone gear photos are. Rejected.
3. **The media store's cached 512 px thumbnails.** Cheapest, but only uploaded
   photos have one, and 512 px is too small to read a serial label. Rejected.

Layout: the diver chose **both** a cover thumbnail in the table and a Photos
section after it (over table-only or section-only).

## Design

### Options sheet

`InventoryReportSheet` gains an **Include photos** switch below Show prices,
**on** by default, with a one-line help text. `InventoryReportOptions` gains
`includePhotos` (default true), part of its `props`. In the browser
(`deviceCapabilities.mediaAttach` false), which links no media, the switch is
hidden and photos are off (my call).

### Which photos

An item's identification photos (`GearPhotoRepository.identificationPhotos`):
gear photos backing no check-in. That list holds videos too (`isGearPhoto` is
"a photo or video"), so the loader keeps only `MediaType.photo`. The cover, when set
and still valid (`coverFor`), comes first; the rest follow newest first. At
most **4** photos per item are printed (the cover plus the three newest); the
Photos section notes "+N more" under an item that has more. Parts printed
under an assembly get their photos too.

### Loading

A new `InventoryPhotoLoader` (data layer, equipment feature), behind
`inventoryPhotoLoaderProvider` so widget tests can stand it in:

- Input: the item ids the report prints, in print order.
- First pass: for each item, reads its identification photos and cover and
  picks up to four. This gives the total photo count `n` before any bytes
  are read.
- **Size budget (the diver's choice):** about 20 MB of photos in all. At
  1000 px and quality 80 a photo is about 150 KB, so up to about 133 photos
  print at 1000 px. Past that the long edge shrinks with the square root of
  the count, so the total stays near the budget:
  `edge = clamp(1000 * sqrt(133 / n), 600, 1000)`. A very large inventory
  goes past 20 MB once it hits the 600 px floor, which keeps a serial label
  readable. The constants are named and may be tuned against real output.
- **Downloads (the diver's choice):** a photo whose original is not on this
  device is downloaded for the export, and the progress message covers the
  wait. Resolution per source type:
  - Platform gallery: the gallery resolver's `resolveThumbnail` at
    `edge x edge`. It honours the target and decodes HEIC natively, and it
    may pull an iCloud-only asset (#4727). The builder confirms that
    photo_manager's network access is allowed on this path, and turns it on
    for this read if it isn't.
  - Local files and bookmarks: `resolve()` for the original.
    `resolveThumbnail` ignores its target and serves the shared 512 px cache
    (`local_file_resolver.dart`), which is too small.
  - Photos linked by URL (and manifest entries): the resolver answers with
    the URL, and `fetchInventoryPhoto` downloads it through the app's
    `NetworkUrlResolver`, which follows redirects itself and looks the
    credentials up for each host, with a 30 s timeout and a 50 MB cap (the
    body is dropped as soon as it passes the cap). Its log lines name only
    the host. When the
    fetch fails, the media store is tried as below. (Added after review: the
    gear photo picker's URL tab makes such photos.)
  - When the native answer is unavailable (another device's photo), the media
    store runtime's `tryResolveRemote(item, thumbnail: false)` downloads the
    original.
- Scales every answer to a JPEG of at most `edge` px on the long edge, quality
  **80**, through `resizeToJpegFileNative` (from the path when there is one,
  else from the bytes). Gallery thumbnails are re-encoded as well, because
  photo_manager's default quality is higher than 80. The output goes to a
  temporary staging file, which is read back and then deleted. The original
  is never kept.
- Never throws. A photo that cannot be read at all (deleted, store not set
  up, offline) becomes an "unavailable" entry.
- Runs photos one at a time and reports progress (n of total) so the export's
  progress message can say "Adding photos (12 of 40)".
- Output: `Map<String, InventoryItemPhotos>` keyed by item id, where
  `InventoryItemPhotos` holds the ordered list of `InventoryPhoto` (a scaled
  JPEG, or unavailable), whether the first is the cover, and the count left
  out. A downloaded body that is not an image counts as no download, so the
  media store is tried next. A photo whose bytes the PDF cannot read prints
  as a frame and counts in the footnote, so one bad photo never fails the
  export.

`InventoryReport` gets a `photos` field (empty by default) and a
`withPhotos(map)` copy. `EquipmentReportExports.exportEquipmentInventory`
loads the photos when `options.includePhotos` is true and hands
`report.withPhotos(...)` to the PDF service, so `generateBytes`'s signature is
unchanged.

### PDF

- **Table:** when photos are included, a narrow first column (about 14 mm)
  shows the cover thumbnail, square-cropped, or an empty outlined frame when
  the item has no cover or it is unavailable. Without photos the table is as
  today.
- **Photos section:** after the last group and before the footnote, a
  "Photos" heading, then the same groups as the tables (type or location
  heading). Under each, every item that has at least one photo: a line with
  its name, make (brand and model) and serial number, then its photos two per
  row, each about 85 mm wide, aspect ratio kept, and a "+N more" note when
  some were left out. An unavailable photo prints as an outlined frame reading
  "Not on this device". Items with no photos are skipped; the section is left
  out when no item has a photo. An item block is kept together on one page
  where it fits.
- The cover's `pw.MemoryImage` is built once and shared by the table cell and
  the Photos section, so its JPEG is embedded once.
- **Footnote:** when any photo was unavailable, "N photos are not on this
  device and print as empty frames." joins the existing footnote line.

### Strings

New strings (all locales): the switch title and help, the Photos heading, the
"Not on this device" frame label, the "+N more" note, the unavailable-photos
footnote, and the photo progress message.

## Range of divers

- 5 items, no photos: switch on, nothing changes but an empty thumbnail column;
  no Photos section.
- 300 items with photos: up to 1200 photos, loaded one at a time and printed
  at the 600 px floor (about 55 KB each, about 65 MB in all). Progress is
  shown, and the PDF stays under the page cap (1000).
- Photos taken on another device: downloaded from the media store. Photos
  never uploaded, or unreachable offline, print as frames plus the footnote,
  and the export never fails.

## Calls made without the diver (check these)

- The switch is hidden in the browser.
- At most four photos per item (cover plus the three newest), with "+N more".
- Parts printed under an assembly get their own photos.
- Quality 80 and the 133-photo knee, derived from about 150 KB per 1000 px
  photo.

## Left to the builder

- Exact column widths, frame styling and spacing, from the existing report
  parts (`equipment_report_pdf_parts.dart`).
- File split: the loader, the photo PDF parts and the section builder each in
  their own file to keep the service under the size guide.
