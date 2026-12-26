# Original quality for server videos: playback and species scans

Design for issue #6158.

## Intent

Some videos in Submersion live on a server that keeps two versions: the
original, and a smaller copy made for smooth playback. Today the app takes the
smaller copy nearly everywhere. That is right on a phone away from home. It is
wrong on a large screen at home, and for a species scan in which a small or
distant animal loses the detail that would identify it.

The diver gets the original where they ask for it, separately for watching and
for scanning. Nobody who does not ask sees any change in what is downloaded.

## Goals

- Switch a video between the smaller copy and the original while watching.
- Scan a video's original whatever the player is showing.
- A default for each, per device.
- Show what an original costs in bytes before it is fetched.

## Non-goals

- Media Sync's compressed copies. The store already tries the original first.
- Lightroom videos, which are only a poster here.
- Photos.
- Browsers. An Immich video does not play in one, and a scan does not run in
  one. The controls and settings are not shown there.
- Share and export. An Immich video is already shared as the original. A
  Synology video is shared, exported and colour-picked from the version the
  player has open, as today; none of them fetches an original because of a
  default.
- Making Find species runs download Immich videos. They do not today: a run
  reads such a video only from a copy already kept or stored through Media
  Sync.

## What would make this a failure

- An original downloaded that the diver did not ask for.
- A scan that says or implies it read the original when it did not.
- A video that played before and no longer plays.

## Sources

| Source | Smaller copy | Original | How it plays |
| --- | --- | --- | --- |
| Immich | `/assets/<id>/video/playback` | `/assets/<id>/original`, needs `asset.download` | streamed with the key |
| Synology shared album | the row's stream URL | `SynologyShareLink.originalFor` | downloaded to `NetworkVideoCache`, then a file |

A video has a choice when both versions exist and are not known to be the same
file. Immich answers `/video/playback` with the original when it has made no
copy, and a Synology share may refuse downloads (`dl=0`). Neither has a choice.

## Approaches considered

1. **Separate choices for playing and scanning (chosen).** Each has its own
   control and its own default. One more setting and one more menu item than
   the alternative, and it does what the issue asks.
2. **The scan follows the player.** Fewer controls, but the diver has to switch
   the player to scan an original, and an Immich original is then fetched
   twice: streamed, then downloaded.
3. **Each source keeps logic of its own.** Rejected: the Wi-Fi rule, the size
   and the fallback would exist twice and drift apart.

The diver-facing choice in 1 was made by the maintainer, as was covering both
Immich and Synology, leaving an original's results alone, and letting its
download go on. Everything marked "call" below was proposed by the author.

## Shared step: which version

One place answers, for a video and a purpose (playing, or scanning): is there a
choice, what is the size of each version, and which version applies now. The
player, the labels menu and the scan all ask it. No source-specific rule about
quality lives outside it.

**Sizes.** A one-byte range request to each version gives its full length (from
`Content-Range`) and shows whether the server allows it. It is sent when the
video comes on screen in the viewer, and a length is remembered for the session.

- Lengths equal: no choice is offered.
- Original refused: no choice is offered.
- Length not given, or no answer yet: the choice is offered with no size, and
  goes away if the lengths then turn out to be equal or the original is
  refused. Nothing waits on the request.

Immich serves both files with range support (checked in its server source).
Synology honours ranges on its stream and is expected to on its original. This
has not been checked against a real NAS, and the "no size" case covers it.

## Watching

**Control.** A button over the video, where "Play original" is today, shows
the version playing: "Auto" or "Original". It opens a menu with both, and the
original's size. It replaces the one-way "Play original" button. It hides with
the other controls and in people tag mode, as that button does.

- "Auto" is the smaller copy.
- A choice lasts for this viewing of this video, as today (call).
- Switching keeps the position, the play state and the sound (call). Today's
  button starts the video over. A video that was playing stays paused at its
  place when people tag mode was opened, or the app went to the background,
  while the other version loaded.

**Default.** "Play originals": Never (default), On Wi-Fi, Always.

- Read when the video opens. A network change while it plays switches nothing.
- "On Wi-Fi" follows `NetworkStatusService`: Wi-Fi, ethernet and VPN count. A
  check that fails counts as not on Wi-Fi.
- A choice made in the player wins over the default.

**When the original does not play** (refused, not decoded, failed again after a
reopen): the smaller copy plays from the same position, and the button reads
"Auto". If the diver chose Original by hand, a brief message says it could not
be played. If the default chose it, nothing is said (call). An original that
opens but stutters is not detected. The menu is the way back.

For Immich this is the opener's candidate list, original then smaller copy. For
Synology it is new: a failed original download or a file that will not open has
to lead back to the conversion, which today it does not.

**Synology waits for a whole download.** While an original downloads, the
loading state shows how far it has got and offers "Play smaller copy", which
cancels the download (call). Leaving the viewer lets it finish, as now.

An Immich original streams, so it has no progress to show. One that has not
started after two seconds gets the same way out under the spinner.

## Scanning

**Menu.** The labels menu has its Analyse item, which reads the default
version, and under it one for the other version where there is a choice:

| Default | First item | Second item |
| --- | --- | --- |
| Smaller copy | Analyse | Analyse original, with its size |
| Original | Analyse, with the original's size | Analyse smaller copy |

"Analyse again" replaces "Analyse" as today. An item that names a version reads
that version. An original already on this device shows no size, as it costs
nothing.

While a scan is running or its video is downloading, the first item is
disabled, as today. "Analyse original" stays available unless the scan under
way is already of the original: identifying on opening is on by default, so a
diver would otherwise wait for a scan they did not ask for. Picking it stops
that scan and its download and starts on the original.

**Default.** "Scan videos at": Smaller copy (default), or Original. It applies
to Analyse in the labels menu and to nothing else.

**Mobile data.** When Analyse would read an original only because of the
default, and the device is not on Wi-Fi, a dialog gives the size and offers
the original, the smaller copy, or cancel. "Analyse original" picked by name
does not ask, as its size is on the item (call). A scan of the smaller copy
never asks, as decided on PR #5618.

**Scans nobody tapped for** never fetch an original, whatever the default:
identifying on opening (which already downloads an Immich video's smaller copy)
and Find species runs over a dive or the logbook (call). The setting's
description says that it covers Analyse only.

**One scan, one version.** A scan never mixes the two. The app records on this
device which videos were scanned from the original, and keeps that record after
the scan finishes. What is recorded is the version really read.

- Asking for the other version of a video already scanned, wholly or partly,
  starts over, exactly as Analyse again does. A video never scanned starts
  as an ordinary Analyse.
- A scan of an original left part way carries on only from the original, and
  only if that file is still here. One cut short by the app going to the
  background does so by itself when the video is next on screen. A scan
  download does not outlive the app's run (what a killed app left is cleared at
  the next start, unless another copy of the app is running), so after a
  restart the video reads as partly analysed until the diver taps Analyse.
- Earlier versions of the app could scan a Synology original without noting it.
  A part scan of a shared album's video that is not in the record therefore
  waits for the diver to tap Analyse, which starts over.
- A Find species run leaves a video scanned from the original alone, finished
  or not, and does not count it as work to do.
- No automatic scan replaces the results of an original with the smaller
  copy's (maintainer's decision). When newer models or a missing crop call for
  a rescan, the video shows as outdated and waits for the diver to tap
  Analyse. Naming what was found again, which reads no video, still happens.

The record is per device. Another device sees the results and not the version,
and treats them as it treats any other device's scan today.

**Where the file comes from.**

- Immich: downloaded for the scan, either version.
- Synology, Analyse at the default "Smaller copy" and scans nobody tapped for:
  the file the player holds, as today, with no download. When that is the
  original, the scan counts as one of the original.
- Synology, "Analyse smaller copy" picked by name: the conversion, downloaded
  if it is not here.
- Synology, original: the original in `NetworkVideoCache` when it is there,
  else downloaded for the scan.

Scan downloads are kept by video and version, so an original is never answered
with a smaller copy fetched earlier. Two smaller copies stay, as today, and one
original (call), since an original can be several GB. Progress shows in the
toolbar ring for both sources.

**Leaving while an original downloads** (maintainer's decision). The download
goes on while the app is open, and the scan then runs in the background, as a
scan left part way does today.

- It does not hold up other photos, videos or runs, which are analysed
  meanwhile. Today a scan's download blocks the queue.
- The labels menu of that video has a Stop item while the original downloads.
  Stopping removes the partial file and leaves earlier results as they were.
- Originals download one at a time, in the order asked for. A file still
  waiting for its scan is never removed to make room.
- A change of network does not stop it: the diver asked for it (call).
- The screen stays on while the original of the video on screen downloads, for
  playing or for a scan: a phone that locks suspends the app, and the download
  is lost.
- Closing the app ends it. Nothing is downloaded again until asked for.

**When the original cannot be downloaded** (refused, dropped, no space), nothing
is scanned and the notice says that the original could not be downloaded. It
offers "Analyse smaller copy". The app never swaps versions by itself here.
Earlier results stay as they were: the original is downloaded before a scan
clears anything. A smaller copy scanned again is too, where before this a scan
that started over cleared first. How a scan taken up from the notice ended is
said as for one from the menu.

**When this device cannot decode the original**, nothing is scanned either, and
the notice says that the original could not be analysed. One sample of it is
read before anything is cleared, so earlier results stay here too. The same is
said when plain Analyse read an original the player holds.

**When the scan is refused before it began**, earlier results stay as well. An
original whose turn came while the app was in the background is scanned once the
app is back. On a device too warm to scan, the diver asks again.

## Settings

Both are kept on the device, not synced, like the cellular setting (call).

- "Play originals": Photos & videos, under where photos come from.
- "Scan videos at": the marine life identification page, where scans run on
  videos.

Each shows only where this device can use an Immich account or the logbook has a
Synology shared album, subscribed to or not, or videos left from one whose
subscription was deleted, so other divers do not meet a setting that does
nothing for them (call).

## Constraints

- Keys and share cookies go in request headers, never in a log or a message.
- Sizes use the app's own `formatBytes`, and every new string is translated in
  all locales.
- The control has to stay usable at phone width with the longest translation.
- The labels menu, the opener and the caches keep their behaviour for every
  other kind of video.

## Testing

- The shared step: each default by each network, choice over default, equal
  sizes, refused, no size, not a server video, browser.
- The opener: original fails to open, fails after starting, position kept.
- Synology: a failed original leads to the conversion, and cancelling removes
  the partial file.
- Scans: version in the download key, starting over when the version changes,
  resuming only from the original, a failed download leaving earlier results in
  place, a download going on after leaving without blocking the queue, Stop
  removing the partial file, "Analyse original" replacing an automatic scan under way, and
  automatic scans and Find species runs fetching no original with the default
  set to Original.
- Widgets: the player menu, the labels menu in both defaults, the mobile data
  dialog, and the settings shown and hidden, at phone and desktop width.

## Left to the builder

Names and file layout, how the shared step is split into providers, exact
wording of strings, and the time limits of the size request.
