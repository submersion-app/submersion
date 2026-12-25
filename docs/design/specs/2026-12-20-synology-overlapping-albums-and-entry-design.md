# Synology Photos: overlapping albums and an entry of its own

Issues #5983 (a photo in two subscribed albums is imported twice) and #5984
(Synology Photos gets its own entry under Media sources). One PR. Builds on
`2026-11-21-synology-photos-shared-album-design.md`.

## 1. Overlapping albums (#5983)

### Problem

Rows of a manifest subscription are matched only within that subscription:
the unique index covers `(subscriptionId, entryKey)`, the #5404 merge runs
per subscription, and `planManifestAdoption` matches by URL. A Synology
entry URL carries the album's share code, so the same photo has a different
URL, key owner and subscription in every album. Two overlapping albums
import it twice.

### Identity across albums

Synology gives every item an id that is the same in every album of one NAS
(observed: a regular album fully inside a tag album lists the same ids,
capture times and file sizes). `synologyNasItemIdentity(url)` reduces an
entry or row URL to `origin|itemId`, without the share code.
`SynologyShareLink.nasKey` gives the `origin` part. The `/photo` prefix is
left out: the web client adds it depending on where the link was copied from,
and both forms reach the same albums. An id alone is not enough when the file
name or the pixel size disagree (`manifestFilesDisagree`): a rebuilt Synology
database gives its ids out again, and such a row is another photo. The same id
with the same capture time and file size (the entry key, `synologyFileKeyOf`)
is one file whatever its name: a row keeps the name it was imported with, so
after a rename on the NAS the names differ although the photo is the same.

The rows of one album are matched with its entries by the same identity
(`manifestItemIdentity`), also without the share code: a row can show its
photo through another album's URL (see "Several divers in one logbook"), and
its own album listing the photo again under a new key must find that row.

### Rule: a photo belongs to one album

During a poll of subscription S (and during the first import from the
manifest panel), every entry S does not hold yet, after the existing URL
adoption, is checked against the rows of the same NAS outside S
(`SynologyNasRows.otherAlbumsOf`):

| Row found for the same NAS item | What S does |
|---|---|
| active row of a live subscription | nothing: the photo is already in the library |
| the same, but the row shows a preview (its album allows no downloads) and S offers the original | takes it over |
| row of a live subscription this device cannot read: never, or not for two days past its interval | takes it over: passwords stay on the device, so the row does not load here |
| row of a paused subscription | takes it over: nobody polls it |
| row of a subscription this device has not received yet (no row, no tombstone, and no sync finished since the row was written) | nothing, as `getDetachedManifestEntriesByUrl` treats it: taking it would move it away on the device that owns it |
| missing (orphaned) row of a live subscription | takes it over |
| row of a deleted subscription or with no subscription | takes it over |
| none | imports the entry as before |

A row can show its photo through another album's share (see "Several divers
in one logbook"). The table then goes by that share: a row of a live album
whose lender cannot be read here holds nothing, although its own album still
polls well, and one whose lender is read stays put although its own album
cannot be read. The merge below judges a row by the share in its URL too.

Taking over moves the row under S with S's entry key and S's URL (the old
URL may point at a share that no longer exists), clears the missing mark
(guarded on the verification stamp, as adoption does) and keeps the dive
link, tags, species and people. The capture time is then corrected as for any
polled row, with the check of which dive it belongs on. Several candidate
rows: an active one first, then the oldest (`createdAt`, then id), so every
device picks the same.

A deleted subscription is known by its tombstone, which sync clears after a
month. Once a sync has finished after the row was last written, a missing
subscription would have arrived with it, so it counts as deleted. So it does
on a device without a sync provider that never synced: nothing can still
arrive there, and restoring a backup clears the tombstones.

Undo after Add album returns the rows the import took over to their album,
key and URL, and marks those missing again that were
(`returnSynologyRows`). A paused album, or one that cannot be read here, is
not polled, so nothing else would give its photos back. A row that has moved
on, or whose old place was filled since, stays where it is.

A one-off import (Subscribe off) moves no rows: a photo a live or paused
album shows is reported as already in the library, anything else is imported.

### Hand over when the holding album drops the photo

When a poll of S marks Synology rows missing, the other active
subscriptions on the same NAS are polled right away (not cascading further),
so an album that still lists the photo takes the row over in the same cycle
instead of a day later. Without an overlapping album the row stays missing,
as before. A hand-over never joins a poll already under way, which may have
read the rows too early. Where a polled album drops photos itself (two photos
swapped between two albums), the albums before it get one more round.

A feed that suddenly lists nothing is treated as broken and marks nothing
missing. A shared album is taken at its word when its own record also counts
no photos (`item_count`, read in another call than the list): it was emptied,
and its photos are handed over like any others it drops.

### Several divers in one logbook

An album has one row per photo, and another diver's row neither keeps the
photo from the active diver's album nor is merged away. So the album that
could bring a lost row back may already show the photo on another diver's
dive. After its import, a poll of S therefore also looks at the rows other
albums lost, whichever diver they belong to: S takes a row over where it has
none for the photo, else the row keeps its album and gets S's URL
(`planSynologyRestores`). The share code in the URL says who vouches for the
row: the owning album's poll leaves it alone, and S marks it missing when it
drops the photo. When S's share cannot be read here, the next album that
lists the photo brings the row back the same way. While S lists the photo, S's poll also writes a changed URL
or capture time over the row, as over its own, and keeps the row's album and
key (`reviewLentRows`). Where the NAS indexed the file again under a new id,
the row follows it by capture time, size and name; an id that names another
photo now counts as dropped.

Such a row opens with S's password, not with its own album's. "Check now" on
the photo therefore asks for the album whose share code is in the row's URL
(`subscriptionOpening`).

### Merge copies that exist already

Copies made before this change, or by a device on an older app version,
are merged after every Synology poll: rows of live subscriptions on the
same NAS grouped by NAS item, files not disagreeing (`manifestFilesDisagree`).
The keeper is the oldest active row (`createdAt`, then id), the same on every
device, so no two devices delete each other's keeper; every other row of the
group on the same dive is merged into it with the #5404 merger (tags, species,
people, gear, caption, favourite, colours, covers, decisions, and every other
record the copy is on) and removed as Unlink removes it. Which album the keeper
ends up in may differ: where its own cannot be read here, or shows only a
preview, it takes the place of a copy whose album does better. A group without
an active row of an album this device can read is left alone. The merger gets a second entry point with its own "still a pair"
check (different subscriptions, same NAS item, keeper active); the
per-subscription check of #5404 is unchanged.

### Compatibility

- No schema change, no new synced table.
- An older app version keeps working. Polling an album whose copy a newer
  device merged away, it imports the photo again; the next poll on a newer
  device merges it again. This is the cost of not syncing a membership
  table, and it ends once every device runs the new version.
- Non-Synology feeds are untouched: their URLs have no NAS identity.

## 2. An entry of its own (#5984)

- **Media sources** gets a "Synology Photos" card after Immich, with the
  Synology Photos app icon (`assets/connectors/synology_photos.png`, taken
  from the package's own icon, drawn by `SynologyPhotosLogo` like
  `ImmichLogo`). Health markers: the subscription reasons that concern
  Synology subscriptions.
- **Route** `/settings/media-sources/synology` opens `SynologyAlbumsPage`:
  - a short guide: share the album as a link in Synology Photos, optional
    password, and that a tag-filtered album picks up new photos by itself;
  - the Synology subscriptions, as cards like the existing subscription card
    (status, last poll, error, Poll now, edit, pause, delete);
  - "Add album": opens `SynologyAddAlbumPage`, which hosts the existing
    `ManifestModePanel` with share-specific labels. Paste, password if
    needed, preview, subscribe; the panel already handles shares. Only the
    link read last is shown: a slower read of an earlier one is dropped.
    Undo removes an album this import added, and pauses one it switched on
    again;
  - Edit takes only a share link, as Add album does: any other link would
    take the album off this page;
  - an empty state when there are none;
  - demo mode seals the page, as it seals Immich.
- **Network sources** lists only the non-Synology subscriptions. A
  Synology subscription is recognised by its URL
  (`SynologyShareLink.tryParseShareUrl`), so no stored value changes and
  older app versions still show it under Network sources.
- **User documentation**: `docs/user/marine-life-and-photos.md`, section
  "Media sources", gets a "Synology Photos" part.

## Decisions

| Question | Decision | Rejected | Why |
|---|---|---|---|
| How to tell the same photo across albums | NAS origin + Synology item id, with the same entry key or files not disagreeing | capture time + size (the entry key) | the id is the same in every album of a NAS; time and size can collide and change on a time correction |
| Who holds a shared photo | one row, owned by one album; others take it over when it goes missing | membership table (photo in several albums) | no new synced table; older versions keep working |
| When to hand over | poll the sibling albums of the same NAS right after rows went missing | wait for their next due poll | the photo would show as missing for up to a day |
| Keeper of existing copies | oldest active row (createdAt, id) | row of the oldest subscription | needs only the rows; deterministic across devices |
| Where the cross-album step runs | in the poller and in the panel's first import | in the pipeline | the pipeline knows no subscriptions; the panel imports the first batch |
| Add flow | host `ManifestModePanel` on a page of its own | new add dialog | the panel already handles share passwords, previews and dedup |
| Icon | the Synology Photos package icon as PNG | an own drawing | recognisable, as the Immich entry uses Immich's logo |
| Synology subscriptions on Network sources | hidden there | listed on both pages | each album in one place; older versions still show them there |
| Deleting an album | poll the other albums of the NAS right away | wait for their next poll | they take its photos over at once, as when a photo leaves an album |
| Health findings of shared albums | own subject `synology`, marked on the Synology Photos row and on Photo library | keep the `subscriptions` subject | the Network sources row would point at a page that no longer lists the album |
| Where banner and setup items lead | Synology Photos page for a shared album, Network sources for a feed | always Network sources | the album is no longer listed there |
