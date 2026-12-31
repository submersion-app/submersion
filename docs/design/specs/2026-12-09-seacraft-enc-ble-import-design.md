# Seacraft ENC: Bluetooth download and binary route files

Issue #5586. Extends the underwater route module described in
[2026-09-10-underwater-nav-track-design.md](2026-09-10-underwater-nav-track-design.md).

## Overview

Submersion reads Seacraft ENC routes only from the Seacraft app's CSV export
(`NNN.DAT.csv`). Getting there takes five steps outside Submersion, and the CSV
carries no coordinates, so every route is anchored by hand or by its site pin.

The console's Bluetooth protocol was reconstructed from captures of the
official app and verified with a standalone client: the files it delivers are
byte-identical to the official app's download and to the `.dat` export of the
Seacraft PC software. Per route the console holds up to three files, one of
which carries absolute GPS fixes. This design adds:

1. Reading the console's binary files (`.DAT`, `.LOC`, `.T`), from a picked
   file or from a download.
2. A Bluetooth download straight from the console in the Tracks area.
3. A raw bundle that keeps every downloaded file byte for byte with the route,
   so a later app version can derive the route again from the original data.
4. A default anchor from the console's own GPS fixes.

Showing the console's dive plan next to the recorded route is out of scope.

## The console protocol

Transport: a Microchip RN487x "Transparent UART" module.

| Item | Value |
|---|---|
| Advertised name | `SEACRAFT-<serial>` |
| Service | `49535343-fe7d-4ae5-8fa9-9fafd205e455` |
| Characteristic | `49535343-1e4d-4bd9-ba61-23c647249616` (write + notify) |

Commands go out as write requests, responses arrive as notifications on the
same characteristic. A response line can span several notifications (at MTU 23
it always does), so the reader buffers until `\r\n`. Verified with MTU 23 and
MTU 158.

Commands (ASCII). Every command this app sends is read-only:

| Command | Answer |
|---|---|
| `@BRK#\r\n` | none; ends whatever the console was doing |
| `@LST DATA #\r\n` | `LST:`, then one `<name> <size>` line per file, then `.END` |
| `@RD <nnn>#\r\n` | the file `DATA/<nnn>.DAT` |
| `@RBF DATA/<file>#\r\n` | any file, e.g. `DATA/013.LOC`, `DATA/013.T` |
| `@DP#` | the next block of the file being read |

The official app also sends a lone `$\r\n` after the first `@BRK#`. The console
does not answer it and nothing depends on it; this app does not send it.

A file transfer:

```text
-> @RD 013#\r\n
<- !FB\r\n
<- :<base64>\n@<crc>\r\n        first block, unrequested
-> @DP#
<- :<base64>\n@<crc>\r\n
...
-> @DP#
<- \r\n.END\r\n
```

- Base64 is standard, with padding.
- `<crc>` is four hex digits: CRC-16/CCITT-FALSE (polynomial `0x1021`, init
  `0xFFFF`, no reflection, no final XOR) over the decoded bytes of the block.
  It matched on every block of two independent captures (well over a thousand
  blocks).
- Only `\n` separates the Base64 from `@<crc>`; the line ends in `\r\n`. A
  reader that splits on `\r\n` alone and decodes the whole line takes the
  checksum for Base64 and corrupts three bytes per block.
- Blocks hold 72 bytes of `.DAT` (two records) or 48 bytes of `.LOC` (three
  records); the last block may be shorter.

The console stores at most 50 routes, `001` to `050`.

## The console's files

### `NNN.DAT`: the recording

36-byte little-endian records, as in the manufacturer's format description:

| Offset | Type | Field | CSV column |
|---|---|---|---|
| 0 | uint32 | Unix time, **real UTC** | `Date`, `Time` (local wall clock) |
| 4, 8, 12 | float32 | X (north), Y (east), Z (depth), metres | `Pos3Dx/y/z` |
| 16 | int16 | course x 10 | `Course` |
| 18 | int16 | pitch x 10 | `Pitch` |
| 20 | int16 | roll x 10 | `Roll` |
| 22 | int16 | reserved | |
| 24 | float32 | distance, m | `Distance` |
| 28 | int16 | speed x 10, m/min | `Speed` |
| 30 | int16 | temperature x 100, deg C | `Temp` |
| 32 | int16 | battery, volts x 100; negative = marker | `BattV` |
| 34 | int16 | reserved | |

Compared field by field with the official app's CSV of the same recordings:

- Every value matches the CSV after the scaling above. A negative battery
  value is written to the CSV as the raw integer (`-1`, `-2`), which the CSV
  parser already reads as a marker; the binary parser keeps that meaning.
- The CSV time is the `.DAT` time shifted by the phone's time zone at the
  recording (+1 h and +2 h in the samples, winter and summer).
- **The official CSV export is incomplete.** In one recording it stopped 345
  records (17 minutes at the surface) before the end of the file and repeated
  an earlier row as its last line; in another it dropped the final record. The
  binary file is the complete record.

### `NNN.LOC`: GPS fixes

16-byte little-endian records: uint32 Unix time (real UTC), float32 latitude,
float32 longitude, then two uint16 whose meaning is unknown (one varies around
four thousand, the other slowly between about 25 and 95). A route has this file
only when the console had a fix.

The fixes start well before the recording (up to 40 minutes in a sample, while
the diver waits on the surface) and continue after it. Checked against the
`.DAT` of the same route:

- A fix taken while the recording runs lies within a few decimetres of the
  console's own position at that second (after its surface re-calibration).
- The X/Y frame of the recording is centred on the `$` point of the dive plan
  in `NNN.T` (within half a metre), which confirms the parser comment about a
  plan's first point being the origin (issue #4231).

### `NNN.T`: settings and plan

Plain text, not downloaded by the official app:

```text
@@@<unix time> - MODE:M-P
CALIB:  15d, 94.7%, 45.9uT
DECL=+0.0
DEV=+0.0
LOG:  EXT, 1550 pp100m
INST.ANGLE=-29.7
Target:
SEL 1
PLAN:
@<plan name>
#1
$<latitude> <longitude> 0
-309 175 0
##END
```

Probable meanings: plan upload time; mode (`D-P` on the oldest recordings, `M-P`
on all later ones, meaning unknown); compass calibration age, quality and field
strength; declination; deviation; distance sensor (external, pulses per 100 m);
mounting angle; selected target; the plan (`@` name, `$` absolute start point,
then waypoints in metres relative to it).

A listed route can have a `.DAT` of 0 bytes and still a `.LOC`: GPS only, no
recording.

## Decisions

D1. **Scope.** Binary parsing, the raw bundle, the GPS anchor and the
Bluetooth download ship together; the download is the reason for the rest.
Showing the plan is left out. *Alternative:* two PRs; rejected because phase 1
alone has almost no source of binary files (the PC software exports `.dat`
only) and would be reviewed without its use.

D2. **Raw bundle format: a ZIP in the existing `source_file` column.** The
bundle holds the console's files under their own names (`013.DAT`, `013.LOC`,
`013.T`), unchanged, plus `submersion-enc.json` (format version, the time zone
offset used, the route number). The column keeps its gzip envelope
(`encodeNavTrackSourceFile`), so sync, the size cap and the codec stay as they
are; a stored blob is told apart from a CSV by the ZIP signature. Export hands
the ZIP back. *Alternatives:* a new table or column (schema migration plus a
sync change for no gain), or `source_metadata` (text, not bytes).

D3. **Time.** `.DAT` and `.LOC` carry real UTC; every route in the app uses the
wall-clock-as-UTC convention of `dives.entryTime`. The offset is resolved the
way the GPS logger resolves it for real-UTC tracks: the stored dives constrain
it (`resolveOffsetFromDives`), otherwise the device zone at the recording time.
The offset used is written into the bundle's manifest, so every later read of
the bundle (markers, update from file, a future re-derive) gives the same
points. *Alternative:* always the device zone; rejected because a route
imported abroad would match no dive.

D4. **Anchor from the console.** In order:
1. GPS fixes taken during the recording (within 2 s of a sample): each gives
   the anchor as the fix minus that sample's offset; the median wins. Exact,
   because the console has re-calibrated onto GPS by then. The longitude
   median is taken around the first fix, so fixes on both sides of the
   antimeridian give a longitude next to them rather than one near 0.
2. The plan's `$` point, the origin of the X/Y frame, moved by the offset the
   parser removes to put the dive's start at 0/0 (`rebaseOnActiveStart`).
3. Otherwise as today: site pin, the dive's entry fix, or none.

The anchor is passed as the explicit anchor that `insertImportedRoute` already
accepts (Suunto routes use the same path). Fixes before the recording are not
used for the anchor: the diver moves while waiting, and the samples show
metres of spread.

The plan rule rests on recordings in `M-P` mode; whether every firmware and
mode centres the frame on the plan is not proven. So tier 2 is checked against
the last fix before the recording when there is one (taken at most 30 minutes
before it): if the plan-based anchor lies more than 150 m from that fix, the
plan is not trusted and tier 3 applies. Without any fix, the plan is used
unchecked; the diver can still move the route on the alignment page.

D5. **Settings as source metadata.** The key-value lines of `NNN.T` (`MODE`,
`CALIB`, `DECL`, `DEV`, `LOG`, `INST.ANGLE`, `SEL`) go into `source_metadata`
under their own names, as issue #3047 intended for exported fields. The plan
stays only in the bundle.

D6. **One route, whichever way it came.** The duplicate check compares a key
instead of the raw `sourceRef`: a name ending in `<nnn>.DAT`, `<nnn>.DAT.csv`
or `<nnn>.zip` (any case, any prefix such as the PC software's
`Route_SEACRAFT <serial> `) becomes `enc:<nnn>`. A route imported from a CSV is
therefore offered for update when the same recording arrives over Bluetooth.
A bundle saved under a name without its route number (`logs.zip`) is kept as
`<nnn>.zip`, after the recording it holds, so it keys the same way; a dialog
that names the file still shows the name the diver picked. *(That renaming is
superseded by D15 of
[2026-12-19-seacraft-enc-plan-and-source-names-design.md](2026-12-19-seacraft-enc-plan-and-source-names-design.md):
the bundle keeps its name, and matching reads the route from the bundle.)*

D7. **Update keeps the anchor.** Updating a stored route from a bundle keeps
every setting, as for a CSV (issue #4231). The only addition: a route with no
anchor at all takes the console's anchor. An anchor the diver set or inherited
is never overwritten.

D8. **Entry point.** A Bluetooth action on the Tracks page next to Import,
opening its own page. Its scan filters on the name prefix `SEACRAFT-`; the dive
computer scan (libdivecomputer) is untouched and never shows the console. Not
offered on the web build (no Bluetooth there).

D9. **Which routes are preselected.** After the listing, a route is "already
imported" when a stored ENC route has its key (D6) and `pointCount x 36` equals
the listed `.DAT` size. Everything else with a non-empty `.DAT` is preselected.
A GPS-only route is shown but cannot be selected. A route imported from a CSV
is preselected (its CSV lacks records, see above), and its review proposes the
update. The size is only a pre-selection hint; the review page's time overlap
check remains the authority (route numbers are reused once 50 are full).

D10. **Several routes: review while the rest downloads.** The console sends
one block per request, about four blocks a second (measured from the official
app: 1 332 blocks in 332 s, about 290 bytes/s). A large route takes over ten
minutes and a full console over two hours, so "download everything, then
review" would keep the diver waiting for the whole batch. Instead the selected
routes download one after another in a controller that belongs to the
download page, and each row shows its state: waiting, downloading with
progress, ready, saved, failed. A ready row has a Review button that opens the
existing review page on top; downloads continue underneath. The list shows an
estimated duration per route from its size. The review page gets a third exit
mode: after saving it closes itself and reports back, instead of opening the
route. *Alternatives:* reviewing in a fixed chain after the whole batch (too
slow, see above), or saving without review (loses the dive link and duplicate
choices the review exists for).

D11. **Protocol robustness.** 10 s timeout per line; a CRC mismatch, an
unexpected line or a size other than the listed one fails that file with an
error and the session sends `@BRK#`. Every listing and every file read also
starts with `@BRK#` and the settle pause, as the official app does, so a read
never runs into a listing the console is still in. No retry inside a file (no resend command
is known); the diver retries the route. A block without `\n@<crc>` is accepted
unchecked: every block seen so far carries one, but other ENC models or
firmware may not, and `@` and `\n` never occur in Base64, so the split is
unambiguous either way.

D14. **Screen stays on while downloading** (`ScreenAwake.hold`), as for a dive
computer download: a phone that locks during a ten-minute transfer suspends
the app and drops the link (issue #1646). Leaving the download page while
routes are still downloading or unreviewed asks first, then sends `@BRK#` and
disconnects.

D15. **Untrusted ZIPs.** A picked ZIP is read only for the expected names
(`NNN.DAT`, `NNN.LOC`, `NNN.T`, the manifest), each capped (DAT 1 MB, others
64 KB) before it is inflated; anything else in the archive is ignored.

D16. **Older app versions.** A route stored with a bundle syncs to a device
running an older version. There the markers reader fails to parse the ZIP as
CSV and shows no markers (it logs and carries on), and the export hands out
the ZIP under the route's name. Nothing breaks; that version simply cannot use
the extra data.

D17. **Names and export.** A downloaded route's `sourceRef` is `<nnn>.DAT`,
the console's own name. Exporting a route that keeps a bundle writes
`<sourceRef without extension>.zip` as `application/zip`, and the menu item
reads "Export original files" instead of "Export as CSV".

D12. **Files picked by hand.** The Tracks import accepts a `.dat` (the PC
software's export) and a `.zip` holding `NNN.DAT` and optionally `NNN.LOC` and
`NNN.T` (a bundle exported from this app, or files zipped by hand). Both become
a bundle before storing. A ZIP without the manifest gets its offset resolved
on import. A `.dat` must keep its `NNN.DAT` name (any prefix is fine): its
records carry no signature and other apps write `.dat` files, so any other
name is turned away as not a console log rather than imported as route `000`.
The dive import wizard hands both on to the route review, as it does the CSV:
it keeps a ZIP of only one route's files (its CSV export may be among them)
whole instead of unpacking it, and
any other ZIP, even one holding a recording, is unpacked as dive logs.

D13. **The CSV path is unchanged.** CSV import, markers and export behave as
before.

Decisions taken while building it:

D18. **A route downloads whole or not at all.** If the `.LOC` or `.T` of a
route fails after its `.DAT` arrived, the route is marked failed rather than
offered without them: the bundle is meant to be the console's complete record.
*Alternative:* keep the `.DAT` alone; rejected because a later retry would then
meet an "already imported" route with its GPS missing.

D19. **The download carries no time zone.** The page bundles the files without
an offset, and the review goes through the same `readFile` as a ZIP picked by
hand: the offset is resolved against the dives there and written into the
stored bundle's manifest. One path for both, and the download page needs no
access to the dives.

D20. **Where the action shows.** The download is offered where the device can
download a dive computer (`DeviceCapabilities.diveComputerDownload`, false in
the browser), and the demo seal for dive computer downloads guards it. It has
two ways in: a "Seacraft ENC" card in Transfer's own Navigation consoles
section, listed after Dive Computers (where divers look to download from a
device; the section names the kind of device, so another console can join
it as a card of its own, and a browser leaves it out with Dive Computers),
and a "Download from a navigation console" item in
the Tracks page's Import menu (where routes live), which opens that section
rather than one console's page. It has no app bar button of its own, so
divers without a console see no Bluetooth icon on Tracks.

D21. **Leaving pops at once.** After the diver confirms leaving, the page closes
immediately; disposing its controller cancels the transfer, waits for it to
stop (the transfer sends its own `@BRK#` on the way out), sends one more
`@BRK#` and disconnects in the background, one write at a time, so a slow or dead link never holds the diver on
the page.

D22. **The menu label follows the stored name.** "Export original files" shows
for a route whose `sourceRef` does not end in `.csv`; reading the stored blob to
decide would inflate it each time the menu opens. The export itself checks the
bytes, so a mislabelled route still exports correctly.

D23. **Update from file reads the console's files too.** The route page's
"Update from file" accepts `.csv`, `.dat` and `.zip`, and its name check
compares route keys (D6), so `013.DAT` and `... 013.DAT.csv` are no mismatch.

Decisions taken after the code review:

D24. **Another console starts with a clean slate.** Route numbers repeat on
every console, so connecting a different console after a dropped link clears
the downloads of the previous one, unsaved ones included. *Alternative:* key
the downloads by console; rejected because the old console's routes are no
longer listed, so its unsaved downloads could neither be reviewed nor
discarded, only warned about on leaving.

D25. *(Superseded by D10 of
[2026-12-19-seacraft-enc-plan-and-source-names-design.md](2026-12-19-seacraft-enc-plan-and-source-names-design.md):
every update now takes the new source's name.)* **A bundle replacing a CSV renames the route's source.** When the
console's files replace a route imported from the official CSV and the caller
gives no name (the review page's update, the dive edit page's staged update),
the stored name drops its `.csv` (`... 013.DAT.csv` to `... 013.DAT`). The
route key stays (D6), the menu label (D22) and the export name follow the
stored file. The export name drops only known endings (`.DAT`, `.csv`, `.zip`),
so dots inside a name stay.

D26. **A ZIP is stored as the bundle it was read as.** A picked ZIP is
re-encoded from the files the reader took, so unrelated members (photos, a
whole folder) never reach the database or the sync. The console's files stay
byte for byte; the ZIP container itself is not kept.

D27. **A recording needs two samples.** A `.DAT` under two 36-byte records
counts as no recording: it is neither preselected nor selectable, since the
import rejects it anyway.

D28. **A dropped link is detected on any failure.** A drop often surfaces as a
failed write before the closed notification stream, so after any failed route
the page checks whether the link is closed and, if so, shows the "search
again" banner. A scan that fails offers a new search instead of searching
forever.

D29. **The same recording on two clocks.** The official CSV carries the
phone's time zone at the recording, while the console's files are put on the
dives' wall clock (D3). Where the two differ, the CSV route and the download
do not overlap in time, and the overlap check alone offered a second route
instead of the update D9 promises (found with a real console: a summer
recording two hours apart). Two Seacraft ENC routes of the same key therefore
also count as the same recording when they start a whole number of quarter
hours apart, at most 14 hours, give or take a minute, and their samples agree:
over the stretch both recordings cover, at least nine in ten of the first 120
samples of one find a sample of the other at the same moment, moved by the
zone (the start shift rounded to the nearest quarter hour, so a copy that
starts a record later still lines up), with the same depth and distance,
within the CSV's rounding. The start alone
accepts about one shift in seven, and a match proposes replacing the stored
route's data, so the samples guard against a reused route number. This applies
to the import review and to "Update from file". *Alternative:* compare
durations or sample counts; rejected because the CSV drops records and can
stop minutes early (see above).

Decisions taken after the maintainer's review:

D30. **The download can be stopped.** While routes download, the bottom button
becomes Stop: the route in flight and those waiting go back to the selection,
routes already downloaded stay, and the console stays connected.

D31. **A full console is one tap.** Select all / Select none in the list's
header, since a console holds up to 50 routes and a first connection preselects
all of them.

D32. **Dates once known.** The listing has no dates; a downloaded route shows
when it was recorded (its first record, in the device's time zone).

D33. **A failed route says why.** Damaged data, a console that stopped
answering and a lost connection each have their own line; anything else shows
only "Failed".

D34. **Downloads follow the list.** Routes download in the order they are
listed (newest first), so the row in progress is the one the eye starts at.

D35. **Another console asks first.** Route numbers repeat on every console, so
downloads cannot follow the diver from one console to another. Reconnecting
the same console keeps every route downloaded and not yet reviewed (and
does not select it again); connecting a different one while such routes are
held asks before dropping them, naming the first console, where they still
are. *Alternative:* keep them under the new console's rows; rejected because
a row would then review another console's recording under its number.

## Architecture

```text
lib/features/nav_track/
  data/services/parsers/
    seacraft_enc_dat_parser.dart        .DAT -> records (real UTC)
    seacraft_enc_loc_parser.dart        .LOC -> GPS fixes
    seacraft_enc_settings_parser.dart   .T   -> settings + plan origin
    seacraft_enc_bundle.dart            ZIP bundle read/write + manifest
    seacraft_enc_route_reader.dart      bundle -> ParsedNavTrack (+anchor, metadata)
  domain/seacraft_enc_anchor.dart       D4, pure
  data/services/nav_track_import_service.dart   dispatches CSV / bundle / .dat
lib/features/seacraft_enc/              Bluetooth download
  domain/enc_protocol.dart              line framer, CRC, listing, block decode
  domain/enc_session.dart               list + read over an EncTransport
  domain/enc_route_listing.dart         listing -> routes, preselection (D9)
  data/enc_ble_transport.dart           universal_ble
  presentation/...                      download page, providers
```

`EncTransport` is an interface (`notifications`, `write`), so the session is
tested against a scripted fake console, and the protocol code never imports
`universal_ble`.

## Testing

- Parsers and anchor: synthetic binary fixtures built in the tests (no real
  coordinates or device data in the repository).
- Protocol: framer split at every byte, CRC vectors, a fake console that plays
  a listing and a multi-block file, a CRC error, a timeout and a short file.
- Import service: bundle, `.dat` and CSV dispatch; time offset from a dive;
  anchor tiers; key normalisation.
- Review page: the close-after-save exit mode.
- Download page: widget tests with a fake session (listing, preselection,
  progress, ready/review, error, leaving mid-download).
- On a device: Windows build against a real console (listing, a small route
  with GPS, a route without, a reconnect after the console was switched off).

## Open questions

- Meaning of `MODE:D-P` / `M-P`, the two `.LOC` uint16 fields, and the
  reserved `.DAT` fields.
- Whether a GPS-only listing entry should ever become a GPS track.
- Whether the segmenter should use `.LOC` instead of detecting the surface
  re-calibration from the position jump.
