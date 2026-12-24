# Only mark a local photo missing when it really is (issue #5589)

## Intent

A photo or video linked from a file can be marked missing because one read
failed. On a network share reached over a poor connection that happens to files
that are still there. The mark is stored on the row and syncs, so every other
device is told the photo is gone too, and the marked photo stops showing the
thumbnail this device already has.

After this change a file is marked missing only on real evidence. Any other
failure says what it is, writes nothing, and leaves the cached thumbnail up.

## Goals

- One function decides what a failed look at a local file means. The tile, the
  viewer, `verify`, `probe`, the video stand-in and the once-a-session origin
  check all use it, so they cannot disagree about one file.
- macOS, iOS and Android report the actual error, not only a sentence.
- A photo or video already marked missing shows its cached thumbnail unless
  the file is confirmed gone.
- Checking a row already marked missing never reads the whole file for a tile.

## Non-goals

- The other parts of #5589: shared limits for connectors and the photo
  library, and splitting `media_repository.dart`. The PR says `Refs #5589`
  unless the maintainer decides this scope closes it.
- Clearing existing false marks in bulk. They clear as today: when a tile, the
  viewer or "Check all media" finds the file.
- Any schema, sync or settings change.

## What would make this a failure

- A file that is there gets marked missing.
- A file deleted from the computer's own disk is no longer noticed.
- Tiles on a slow share wait longer than they do now.

## What was found

- `File.exists()` answers false for any error, not only a missing file. A file
  in an unreadable folder: `exists()` false, `open()` errno 13.
- A macOS bookmark to a file on an ejected volume fails with exactly the error
  a deleted file gives (`NSCocoaErrorDomain` 4). The bookmark still holds the
  original path and volume, readable without the volume.
- On Windows, `PathNotFoundException` also covers an unreachable network path
  (errors 53 and 67), so the exception type is not evidence. The code is.
- An unmounted share can leave its mount folder behind, empty. That is normal
  on Linux (`/mnt/nas`), and the volume probe then reads the share as mounted.
- In the macOS sandbox a deleted file still opens with errno 2, and a present
  one without a grant with errno 1, so the two are distinguishable. Tried with
  an equivalent sandbox profile, not the shipped app.
- The tile and `verify` disagree today about a file that is present but will
  not open: the tile marks it missing, `verify` does not.

## Approaches

1. **Error code only.** Smallest. A share that wrongly answers "no such file"
   still marks photos missing.
2. **Error code plus a folder check.** Chosen by the maintainer. A few quick
   checks, only for files that look missing, and no stored state.
3. **Two sightings some time apart.** Safest on a flaky share, but it needs
   stored state, delays real findings, and one "Check all media" run could not
   give a final answer.

## Design

### What a failure means

| Finding | Tile says | Marks missing |
| --- | --- | --- |
| No such file, confirmed | File not found | Yes |
| No such file, not confirmed | Couldn't connect | No |
| Volume not mounted | Volume not mounted | No |
| Permission denied | No access to this file (new text) | No |
| Any other error (broken pipe, timeout, I/O) | Couldn't connect | No |

"No such file" is errno 2 or 20 on macOS, iOS and Linux, error 2 or 3 on
Windows, and Cocoa 4 or 260. An underlying POSIX error, when there is one, wins
over the Cocoa code.

The path is opened rather than asked whether it exists. When it fails, the
bookmark is tried, as today. A row is confirmed missing only when every pointer
that was tried says so: a path that timed out and a bookmark that says "no such
file" is a connection problem, not a missing file.

### Confirming "no such file"

- **On the system drive:** the error code is enough, as today.
- **On a share or external drive:** all three must hold.
  1. The nearest folder above the file that still exists answers. If that is
     the volume's own root, the volume must also be known to be mounted: the
     root has something in it, or macOS lists the volume as mounted. That
     rules out an empty leftover mount folder. (A sandboxed Mac app may look a
     folder up but not list it, so there the system's own answer is needed.)
  2. The volume probe says the volume is mounted.
  3. Opening the file a second time gives "no such file" again.

Photos waiting on the same folder at once share one look at it. Its answer is
not kept for the next photo: a drive taken out in between would then prove
photos missing that are only out of reach. All of it runs inside the existing
gates, so a share that stops answering here gives "Still loading", never
"missing".

### What the native side reports

Native code reports facts and Dart decides.

- **macOS and iOS:** a failed bookmark read adds the error's domain and code,
  the underlying POSIX code, and the path, volume path and whether the volume
  is internal and local, taken from the bookmark's stored values. macOS also
  says whether that volume is mounted now. The message
  and `refreshedBookmark` stay as they are.
- **Android:** `FileNotFoundException` gets a code of its own. It counts as
  "no such file" only from the device's own storage (the media library,
  downloads, and primary external storage). A cloud provider throws the same
  exception when it is offline, and so does a removed SD card, so those are
  "couldn't check". The media library says it of a card's photos too, and its
  links do not name the card, so it is not believed while a card seen lately is
  out. Android remembers a card for about a week; before Android 11 it does not
  list one that was taken out, so there the media library is never believed. The
  photo library search still runs first.
- **All three:** a new light check that opens the bookmark or content URI and
  closes it without reading. On Apple platforms it never mounts a share. On
  Android it skips cloud providers, where opening a file downloads it.

If the volume facts are absent, the file is treated as being on a share.

### Photos and videos already marked missing

With a cached thumbnail, the tile runs the light check instead of a full read:

- **File is there:** the thumbnail shows and the mark clears.
- **Confirmed gone:** the "File not found" tile, as today. The existing full
  path still runs at this point, so Android's library search and picker-copy
  recovery keep working.
- **Couldn't tell** (offline, no access, connection problem): the cached
  thumbnail shows and the mark is left alone.
- **No answer within 2 seconds:** the cached thumbnail shows. The check carries
  on, and its answer updates the mark when it arrives.

Videos with a cached poster follow the same rules.

### Interface

One new string, "No access to this file", in every language. Today a file that
was refused would say "No photo library access", which is about a different
permission. The photo library's own tiles keep that text.

### Rows linked on another device

They keep today's answer. Any failure that is not "offline" or "still loading"
reads "From another device", which is also what lets the tile ask the media
store for the photo.

## Limits, stated plainly

- **iOS shares:** iOS does not let the app look at the folder above a linked
  file, so a file deleted from a share linked through Files stays "Couldn't
  connect" and is never marked missing by itself. Files on the device are
  unaffected. This follows from the sandbox rules and has not been tried on a
  real iPhone with a share.
- **Shares mounted in unusual places** (Linux `fstab` mounts under a home
  folder, for example) are not recognised as shares by `VolumeStatus`, so there
  the error code alone decides, as today.
- A share that recovers between the folder check and the second try can still
  mislead it.

## Left to the builder (calls made here, open to correction)

- A bookmark whose stored data is gone from the keychain keeps today's
  verdict: missing when there is no usable path. Only relinking fixes such a
  row, and the Missing view is where relinking is offered.
- `verify` keeps answering `transientError` for a file that is present but will
  not open. Like `accessDenied`, it writes nothing.
- The classifier is a pure function in a file of its own, and the folder check
  a small class beside `VolumeStatus` with injectable file calls.
  `local_file_resolver.dart` is at 765 of 800 lines, so it only calls them.

## Testing

- Table test of the classifier: every code above, per platform, including
  Windows 53 and 67 as connection problems.
- Folder check: folder answers, folder gone but its parent answers, empty
  volume root, second try succeeds, volume unmounted between the two tries.
- Resolver: tile, viewer, `verify`, `probe` and origin check give matching
  verdicts for each finding. Path and bookmark evidence that disagree never
  mark a row missing.
- Rows already marked missing: each of the four outcomes above, for photos and
  videos, asserting no full read is made.
- Native: macOS unit tests for the error facts (deleted file, unreadable file)
  and the light check. iOS and Android are compiled, and their channel replies
  covered from the Dart side.
- Changed on purpose: the test expecting an unexplained Android read failure
  to be `notFound` will expect a connection problem.
- By hand on macOS: a disk image ejected, and a file deleted from it.
