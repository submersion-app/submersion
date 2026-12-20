# DiveMate import: equipment weight, sets, deco mark, diver profile, site and gear pictures

Issue: #5944. Builds on #5942 and #5943 (PR #5956).

## Goal

A DiveMate database (`.ddb`) should arrive in Submersion with as little left
behind as possible. After #5942 and #5943, a comparison of a real DiveMate
logbook with the imported data showed these gaps:

- `Logbook.EquipWeight`, the weight of the gear worn, filled on most dives.
- DiveMate equipment sets (`Equipment` rows in category `---SET`), which were
  expanded into their members on each dive but not kept as sets.
- `Logbook.Deco`, DiveMate's mark that a dive was a decompression dive.
- The `Personal` row, the logbook's own diver.
- `Pictures` rows attached to a `Place` or an `Equipment` row rather than a
  dive. For gear these are often PDFs (manuals, receipts).

## Design

- **Reader.** `DiveMateExtrasReader` reads `Personal` and the site and gear
  rows of `Pictures`, only for a DiveMate file. `EquipWeight` and `Deco` join
  the optional `Logbook` columns and ride in `DiveMateDiveExtras`.
- **Payload.** `DiveMatePayloadExtras` maps the diver into
  `ImportPayload.metadata[diverProfileKey]` and the pictures into media
  entries that name their owner by `_siteRef` or `_equipmentRef` (the owner's
  `uddfId`) where a dive photo names its dive by `_diveIndex`.
  `DivingLogEquipmentMapper.sets` emits `equipmentSets`.
- **Merger.** `PayloadMerger` namespaces and folds `_siteRef`,
  `_equipmentRef` and `includedSetRefs` like every other reference, and keeps
  the diver profile in the merged metadata.
- **Import.** `UddfEntityImportResult` now returns `siteIdByUddfId` and
  `equipmentIdByUddfId`. After the dive photos, `attachResolvedOwnerMedia`
  links the resolved site and gear files in place through
  `LocalFileLinkService.linkFileForOwner`. Once the whole import, photos
  included, has run without a cancel, `DiverProfileFill.valuesOf` reads the
  diver profile and `ImportedDiverProfileWriter.fillEmptyFields` writes each
  value with its own UPDATE that matches only while that column is still
  empty, so emptiness is judged at write time.

## Decisions

1. **Equipment weight goes into the dive notes.** Question: where should a
   per-dive gear weight live when no dive field holds it? Chosen: a line
   `Equipment weight: 38.3 kg` in the notes, the way DiveMate values without
   a field are already kept. Rejected: a new dive column (migration, display,
   export) for a value no other source provides.
2. **The deco mark becomes a tag, `Deco`.** Question: event, field or tag?
   Chosen: a tag, findable and filterable. Rejected: a `decompressionDive`
   profile event: the file importer does not accept that type, and an
   imported event hides the computed events on the dive's chart by default
   (#1523), which would change the chart of every marked dive. Rejected: a
   dive field, as above.
3. **The diver profile fills only empty fields.** Question: overwrite, ask, or
   fill? Chosen: fill only what the active profile has empty when the value
   is written, so an import can never overwrite what the diver entered or
   what sync brought in while the import ran, and only once the import has
   completed: a cancelled run leaves the profile alone. No review step: the
   values are few and none is destructive. Only for an import into the
   active profile alone; a split import has no single diver to fill. The
   postal address and web page are left out, a profile has no field for
   them. The emergency message joins the comments in the profile notes.
   The emergency contact is one person, so its name and phone are filled
   together and only into a profile with no contact at all (name, phone and
   relation all empty): a logbook name must never sit beside a number the
   diver entered for someone else.
7. **The dive insurance goes into the profile notes.** Question: fill the
   profile's insurance? Submersion keeps insurance as a document of its own
   (`documents`, type `insurance`, since v277); `updateDiver` no longer
   writes the old profile column, as the end-to-end test showed. DiveMate
   also keeps insurer and policy number in one free-text field. Chosen: a
   line `Dive insurance: <text>` in the profile notes. Rejected: creating an
   insurance document, which would need splitting the free text into issuer
   and number and deciding which document is primary; a follow-up if wanted.
4. **Site and gear pictures are linked in place, like dive photos.** Question:
   copy into app storage like `DocumentImportService`, or link? Chosen: link
   in place through the Photos step's folder, so one folder choice covers dive,
   site and gear files and nothing is duplicated on disk. A file is a photo or
   video only when its mime type or a known photo or video extension says so;
   anything else, the document picker's formats (`DocumentImportService
   .allowedExtensions`) included, is linked as `MediaType.document`, which the
   app opens externally rather than drawing a broken thumbnail.
   Rejected: a separate document step.
5. **A picture whose owner is not imported is left out.** It would have
   nothing to attach to, and a site-less picture row would only clutter the
   media library.
6. **Sets keep their members on the dives.** A dive that used a set still
   lists the set's gear (unchanged); the set itself is additionally created,
   so it can be picked for a new dive. A set inside a set becomes an included
   set (`includedSetRefs`). Importing the same logbook again reuses a set the
   diver already has only when it repeats the imported one in full: the same
   name (case and outer spaces aside), the same gear and the same included
   sets. A same-name set holding other gear, as a backup's "Travel" set may,
   is imported as a set of its own, in every file format. The app holds one
   level of nesting, so a set is handled after the sets it includes, and an
   include of a set that itself includes others is dropped before linking.
   The stored includes are then the same whatever order the file lists its
   sets in, and a re-import of a set nested three deep still finds them.

## Tests

Unit tests for each part: reader (through a SQLite fixture in
`divinglog_sqlite_parser_divemate_test.dart`), payload extras, equipment sets,
merger, owner media attacher, `linkFileForOwner`, `DiverProfileFill`,
`ImportedDiverProfileWriter` (against a database), the adapter's fill after
a completed run and not after a cancel in the Photos phase, and the
equipment weight and deco tag in the dive fields and mapper tests. End to end:
import of a real DiveMate logbook on Windows and a field-by-field comparison of
the stored data with the `.ddb`.
