# Manifest entries that change their key (issue #5205)

## Problem

A subscription row is matched to its manifest entry by `entryKey`. Synology
Photos shares key an item on capture time and file size (`t<time>-s<size>`),
on purpose, so a photo moved through File Station or SMB and re-indexed
under a new item id keeps its row.

Correcting a photo's capture time (for example with ExifTool) therefore
gives it a new key: the time changes, and rewriting the metadata changes the
file size. The poller used to mark the old row missing and import the item
again as a new row, without the species, people, tags, caption, favourite
and pinned time the user had recorded on the old one.

Checked on a real album: after `exiftool -overwrite_original` shifted the
capture time and Synology Photos re-indexed the files, every item kept its
`id`, while `time`, `filesize` and the part of `cache_key` after the id
changed.

## Design

### Recognising the same item

`manifestItemIdentity(url)` names the item a manifest URL shows,
independent of the entry key: for a Synology share API URL, the NAS (origin)
plus item id (`SynologyShareLink.itemIdOf`). The URL's `cache_key` changes
whenever the file is rewritten; the id does not. The share code is left out
since #5983: a row can show its photo through another album's URL.

Any other feed's URL names no item. A JSON or CSV feed without an `id` keys
an entry on a hash of URL and capture time, so a new key at the same URL is
a corrected time as often as another photo published under a reused URL (a
numbered file name that wrapped around), and those feeds send nothing (no
file name, often no size) that tells the two apart. Taking it for the same
item would hand the old photo's annotations and dive to a different photo;
a duplicate is visible and can be removed, so such entries keep the old
behaviour.

### Re-keying in the poller

Before new entries go to adoption and import, `planManifestRekeys` pairs
stale rows (rows of the subscription whose key the manifest no longer
lists, missing or not) with new entries showing the same item. Only
one-to-one pairs are taken; where two rows or two entries share an item,
nothing tells which belongs to which, and the entries take the normal path
as before. A pair whose known file names or pixel sizes disagree (a turned
photo swaps the sides) is not taken either.

A key can also pass from one item to another. Synology appends the item id
to a key two items share, the lowest id keeping the plain key, so a
corrected time that joins a group hands the plain key to the item that
joined. A row found under its key while its own item is still listed under
another key (`keyPassedToAnotherItem`) is therefore no match: the row counts
as stale and the entry as new, and the pairing above gives each row its own
item. A row whose old id is listed nowhere keeps the key, which is the
File Station move below.

Such a row gives its key up (`releasedEntryKey`, unique per row and listed
by no manifest) before anything is written under it. Databases upgraded
through v95 carry a unique index on `(subscription_id, entry_key)`, which
would refuse the row taking the key in a swap, or the entry imported under
it when the row cannot be paired, while the old holder still had it. A poll
cut short after the release finds the row stale and pairs it by item again.

A paired row is patched like any existing row (URL, time, size, ...) and
takes the new key. The patch writes only the feed's columns, and only those
the feed changed (`updateManifestFields`), never the whole row: the rows are
read before the poll's dive lookups, and a whole-row write would roll back a
move or an edit the user made in between. It is not marked missing, and a row an earlier poll had
marked missing is cleared, guarded on its verification stamp as before. An
item Synology drops from the list for a moment while the file is rewritten
is marked missing by a poll that falls in that moment, and re-keyed and
cleared by the next.

| Change                          | Key      | Item id  | Matched by            |
|---------------------------------|----------|----------|-----------------------|
| Moved via File Station / SMB    | same     | new      | entry key (unchanged) |
| Capture time corrected          | new      | same     | item identity (new)   |
| Corrected time joins a group    | passes   | same     | item identity (new)   |

`entriesNotYetIn`, used by the manifest panel when a subscribed feed is
pasted again, applies the same matching (`matchManifestEntries`, shared
with the poll), so the panel does not import such an item a second time;
the next poll re-keys its row. An entry under a key a row still holds is
left to the poll as well, since only the poll releases the key.

### Following the new time to another dive

Open question in the issue: re-link automatically, or only when
unambiguous? Decision: only when unambiguous. When a row's capture time
changes (re-keyed or not, compared in milliseconds, which is what the row
stores), the poller matches the old and the new time with
`DiveLinkMatcher` and moves the row with `reassignMediaToDive` when

- the row sits on a dive,
- the row has no pinned time (`manualElapsedSeconds`): a pin means the user
  placed it on that dive by hand,
- the old time confidently matches the dive the row sits on: otherwise the
  user moved it there by hand, and that choice stays,
- the new time confidently matches a different dive,
- that dive belongs to the same diver as the dive the row leaves (two dives
  without a diver, in a logbook kept before divers were added, count as the
  same diver).

Both matches are scoped to the diver the row's dive belongs to (falling
back to the active diver). A missing, ambiguous or failed match never takes
a photo off its dive.

The moves are decided from the rows read at the start of the poll, so each
is a compare-and-set (`reassignMediaToDiveIfStillOn`): the row moves only
while it is still on the dive that read saw, checked in the same
transaction as the move, and only while it carries no pinned time. A row
whose dive changed meanwhile, or that the user pinned meanwhile, is left
alone.

The moves of one poll are filed as one automatic operation in the change
log (`ChangeLogScope.automatic`, label "move media"), not as one manual
"move media" per photo.

The position on the profile needs no step of its own:
`reassignMediaToDive` drops the enrichment of the dive left, and
`DiveMediaEnricher` recomputes enrichment that is missing or disagrees with
the capture time the next time the dive's media renders.

### Other manifest sources

Atom, RSS and JSON/CSV with an `id` keep their key when the time changes;
the existing patch path updates the time and now also follows it to another
dive, under the same rules. JSON/CSV without an `id` change their key and
are imported as a new entry, as before (see above).

## Not covered

- Pairs already duplicated by earlier polls (a missing row next to a new row
  of the same item) are not merged. Merging means moving species, people,
  tags and gear links between rows and deleting one, which needs its own
  sync and undo handling; the issue lists it as optional.
- Feeds without an `id` (see above).
