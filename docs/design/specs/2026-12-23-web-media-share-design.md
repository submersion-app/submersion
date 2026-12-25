# Sharing media from a browser

Issue #4169. Follow-up from #4121 (the web app, PR #4142).

## Why

In a browser, Share on a photo or video ends in "Failed to share" or "Cannot
share this photo". Documents and certifications already share there as a
download. A diver using the web app at a computer should be able to get their
photos and videos out the same way.

Two things stop it today:

- The share flow writes temp files with `dart:io`, which a page cannot do.
- A gallery photo's bytes are looked up only in the device's own photo library
  (`resolvedFullResolutionProvider`), never in the media store, which is where
  a browser's photos live.

## Goals

- Share in the full-screen viewer, the site media viewer and the library's
  selection bar downloads the chosen items in Chromium, Firefox and Safari.
- Every file arrives under its own name (`GOPR0012.MP4`), not the content hash
  the store keeps it under.
- A video of any length downloads without the page holding it in memory.

## Non-goals

- The browser's own share sheet (`navigator.share`), or a public link.
- Zipping several items into one file.
- Sharing what a browser cannot read from the media store, such as a file that
  exists only on another device. The existing "Cannot share" message stays.
- Any change to sharing in the installed apps.

## Approaches

S3 can name a file through its signed link (`response-content-disposition`).
The question was how the other three stores deliver a video.

1. **Browser disk (chosen by the maintainer, 2026-12-23).** S3 downloads from a
   signed link. For Dropbox, Google Drive and WebDAV the page reads the video in
   pieces into the browser's private storage (OPFS), then saves the finished
   file. Names are right and there is progress with Cancel. It briefly needs
   twice the disk space, and the tab must stay open.
2. **Stream worker.** A Dropbox link, and the media stream worker for Drive and
   WebDAV. Everything shows in the browser's download list, but Dropbox files
   would probably carry the hash as their name, and WebKit has a history of
   failed or interrupted downloads served by a worker.
3. **Browser disk for every store.** One path to build, but S3 would lose its
   instant, browser-managed download.

## Behaviour

Approved by the maintainer on 2026-12-23.

| Item | What downloads |
| --- | --- |
| Photo, no colour correction | The original as it was uploaded (a HEIC stays a HEIC). If the store has only the smaller copy, that, named `.jpg` |
| Photo with a colour correction | A corrected JPEG, as the installed apps share (#3520). If it cannot be made, the original |
| Video | The original, or the compressed copy, named `.mp4`, if that is all the store has |
| Video with a colour correction | A browser cannot re-encode video, so the existing "Couldn't apply the color correction" question offers the original, as on Linux. It is asked before anything downloads |
| Document | The original |

- **Several items** download one by one, as separate files. The browser may ask
  once whether to allow several downloads. If some items could not be had, the
  existing "Exported: N. Skipped: M." message says so.
- **Progress.** A video from Dropbox, Drive or WebDAV shows the existing
  "Preparing video" dialog with a percentage and Cancel. An S3 video starts at
  once in the browser's own download list. Photos show the existing spinner.
- **Private windows and full disks.** Where the browser refuses the private
  storage, or it has too little room for the video, a message says so and
  nothing is loaded into memory instead. S3 videos and all photos still work.
- **The button** keeps its Share label and icon, as documents do.

## Structure

1. **A browser share path** beside `prepareShareFiles`, chosen in
   `shareMediaItems` through `deviceCapabilitiesProvider.isBrowser`. It must not
   reach `colorEncoderProvider`, because `Platform.isIOS` throws in a browser.
2. **Named S3 links.** `SigV4Signer.presign` and `S3ApiClient.presignGet` take
   the response file name as a signed query parameter. It is encoded for names
   with spaces, quotes and non-ASCII letters. The page reads one byte of
   the link first, so a refused link gives a message instead of replacing the
   app's page, and links are followed about two seconds apart: a probe showed
   Firefox and WebKit dropping all but the last of several followed at once.
3. **Ranged reads.** Drive and WebDAV already implement `RangeReadStore`.
   Dropbox gains it over its existing `downloadRange`. Dropbox playback keeps
   using temporary links.
4. **Browser disk.** The compute worker's existing OPFS files, which sync
   already writes in all three browsers, including Safari versions that allow
   such writes only from a worker. Downloads get a directory of their own,
   because opening a second tab sweeps the sync directory. Their files never use
   the in-memory fallback.
5. **Saving.** `FileSaver` gains a way to save a finished private file and a way
   to follow a signed link, next to `saveBytes`.
6. **Cleanup.** A cancelled or failed download deletes its file at once. A page
   cannot tell when the browser has finished copying a saved one, so that goes
   ten minutes later, or at a later app start once it is a day old. "Forget this
   device" removes the directory too.

## Testing

- VM tests: presigning with a file name, Dropbox ranged reads, the choice of
  copy and file name for each kind of item, Cancel, a failed read part-way, too
  little room, no private storage, and cleanup.
- Widget tests: the three Share entry points in a browser, the colour question
  before a download, and the skipped message.
- Browser tests in Chromium, Firefox and WebKit: a file written to private
  storage saves with the right name and bytes, and a signed MinIO link downloads
  under the site's isolation headers without leaving the page.
- Real Dropbox, Drive and WebDAV stores are checked by the maintainer, as in
  #4142.

## Left to the builder

- Names of new types and files, and the size of each piece read.
- How the corrected JPEG is made in a browser, provided a large photo does not
  freeze the tab for long.
- The wording of the two new messages, translated into every app language.
