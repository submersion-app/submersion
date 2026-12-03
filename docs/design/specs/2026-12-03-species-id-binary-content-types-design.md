# Species ID: read network photos served as any binary type

Issue: #5302

## Problem

Species ID fetches a network photo (URL import, manifest entry, Synology
share) through `fetchIdentificationBytes`
(`lib/features/species_id/data/services/network_identification_image.dart`).
It accepts the answer only when the content type is missing, starts with
`image/`, or is `application/octet-stream` and the bytes begin as an image.

A Synology Photos share serves `SYNO.Foto.Download` as
`application/force-download`. Every photo from such a share is therefore
counted as unreadable, gets no identification run, and is offered as
unchecked on every device. Videos are unaffected: they are read through
playback, which does not look at the content type.

## Change

The content type only decides which answers are trusted without looking at
the bytes:

- missing, or `image/*`: read as before;
- textual (`text/*`, or any type naming JSON, XML or HTML): never read. Such
  an answer is an error page or an API error envelope, and a short text that
  happens to begin with `BM` must not pass as a bitmap;
- any other type (`application/octet-stream`, `application/force-download`,
  `application/x-download`, `binary/octet-stream`, ...): read only when the
  bytes begin as an image (`looksLikeImage`).

## Decisions

1. **Allow-list of binary types or any non-textual type?** Chosen: any
   non-textual type, gated by `looksLikeImage`. Rejected: adding
   `application/force-download` to a list, because servers use many names
   for "a file to download" and each new one would break species ID the
   same silent way. The byte check, not the label, is what keeps error
   bodies out, and it already guarded the octet-stream case.
2. **Why exclude textual types although the byte check would reject most
   of them?** `looksLikeImage` accepts a body starting with `BM` (bitmap).
   A text answer is never a photo, so it is refused on its label alone.
3. **Log the reason for an unreadable photo?** Not in this change. The
   outcome already shows in the run summary ("could not be opened"); a log
   line is a separate improvement and would touch the service, not only the
   fetch.
4. **Videos?** Out of scope: they do not go through this function.

## Tests

`test/features/species_id/data/network_identification_image_test.dart`:

- a Synology answer (`application/force-download`, JPEG bytes) is read;
- other generic binary types are read when they begin as an image, and not
  when they do not;
- textual types are not read even when the body begins like an image.
