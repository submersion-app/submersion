# Manifest entries that change their key (issue #5205)

## Problem

A subscription row is matched to its manifest entry by `entryKey`. Some
sources build that key from facts that can change while the item stays the
same:

- Synology Photos shares key an item on capture time and file size
  (`t<time>-s<size>`), on purpose, so a photo moved through File Station or
  SMB and re-indexed under a new item id keeps its row.
- JSON and CSV feeds without an `id` key an entry on a hash of URL and
  capture time.

Correcting a photo's capture time therefore gives it a new key. The poller
used to mark the old row missing and import the item again as a new row,
without the species, people, tags, caption, favourite and pinned time the
user had recorded on the old one.

## Design

### Recognising the same item

`manifestItemIdentity(url)` names the item a manifest URL shows,
independent of the entry key:

- a Synology share API URL: share (origin, prefix, code) plus item id
  (`SynologyShareLink.itemIdOf`). The URL's `cache_key` changes whenever the
  file is rewritten; the id does not.
- any other URL: the parsed URL, so two spellings agree.

### Re-keying in the poller

Before new entries go to adoption and import, `planManifestRekeys` pairs
stale rows (rows of the subscription whose key the manifest no longer
lists, missing or not) with new entries showing the same item. Only
one-to-one pairs are taken; where two rows or two entries share an item,
nothing tells which belongs to which, and the entries take the normal path
as before. A pair whose known file names or pixel sizes disagree (a turned
photo swaps the sides) is not taken either: that is a feed reusing a URL
for another photo, not a corrected time.

A paired row is patched like any existing row (URL, time, size, ...) and
takes the new key. It is not marked missing, and a row an earlier poll had
marked missing is cleared, guarded on its verification stamp as before.

The two cases from the issue are both covered:

| Change                          | Key      | Item id  | Matched by            |
|---------------------------------|----------|----------|-----------------------|
| Moved via File Station / SMB    | same     | new      | entry key (unchanged) |
| Capture time corrected          | new      | same     | item identity (new)   |

`entriesNotYetIn`, used by the manifest panel when a subscribed feed is
pasted again, applies the same pairing, so the panel does not import such an
item a second time; the next poll re-keys its row.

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
- the new time confidently matches a different dive.

Both matches are scoped to the diver the row's dive belongs to (falling
back to the active diver), so a shifted time never hands a photo to a
buddy's overlapping dive. A missing, ambiguous or failed match never takes a
photo off its dive.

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
dive. JSON/CSV without an `id` change their key, and their URL identifies
the item.

## Not covered

Pairs already duplicated by earlier polls (a missing row next to a new row
of the same item) are not merged. Merging means moving species, people,
tags and gear links between rows and deleting one, which needs its own sync
and undo handling; the issue lists it as optional.
