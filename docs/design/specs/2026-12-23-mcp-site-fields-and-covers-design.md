# MCP writes for site fields and cover photos

Issue: #5778. Approved 2026-12-23.

## Why

An agent filling in a logbook should set a site's details on the site, where
dives read them from, instead of dive by dive. The site editor can set five
things the MCP server refuses: entry methods, exit methods, altitude, the
site's own dive types and the cover photo. Dives, trips and gear have a cover
photo too, and none of them can be written either.

## Goals

- Every field the site editor sets can be written through the MCP server.
- A cover photo can be chosen or cleared on sites, dives, trips and gear.
- An agent writes the same names it reads.

## Non-goals

- The catalogue link and answers, which no ordinary edit writes.
- Species covers, and adding photos through the MCP server.
- Aliases such as a singular `entry_method` on sites.

## Approaches

1. **Chosen: a `cover_media_id` field on each of the four records**, checked
   and written by one small shared file that calls the app's existing cover
   writers.
2. A "make this a cover" change on the photo. It needs a separate way to clear
   a cover, and gear already reads `cover_media_id` on the item.
3. Adding the cover to each record's normal save. Those saves leave the cover
   out on purpose, and it would skip the check that the photo qualifies.

## Site fields

| Field | Accepts |
| --- | --- |
| `entry_methods`, `exit_methods` | A list of entry methods; `[]` clears it. Stored in enum order |
| `altitude_m` | 0 to 6000, or null. The editor allows none below sea level |
| `dive_type_ids` | A list of dive type ids, `[]` for none, null to follow the site's types |

A dive type that does not exist, or belongs to another profile, is refused. An
id already on the site may stay even when this profile cannot see it (another
library member's custom type), as the editor keeps it.

## Cover photos

- **What qualifies** is the app's rule, never a copy of it:
  `CoverPhotoRepository.coverFor` for sites, dives and trips, and
  `GearPhotoRepository.coverFor` for gear.
- A photo that does not qualify is refused in the preview, with the reason.
  The agent must also be able to see it, as for any reference.
- Null clears the cover.
- Updates only: a new record has no photos yet.
- The check reads stored rows, so a photo attached to the record earlier in
  the same set does not qualify yet. The refusal says to use a set of its own.
- A cover-only change never runs the record's normal save, which would
  re-stamp every field for sync.
- On a shared library site the cover is the reader's own and stays on the
  device, so any profile may set it. The other new site fields keep the
  existing rule: only a profile that may edit the library.

## Reads

A plan compares a new value with the record's document, so a field it cannot
read would be dropped as unchanged when cleared. `altitude_m` and
`cover_media_id` join the site document; `cover_media_id` joins the dive and
trip documents. Gear has it already.

## The confirm dialog

A diver allows a change from a dialog that lists each field's old and new
value. An empty list there reads as none, a dive type or photo by its name
rather than its id, and an altitude in the diver's altitude unit.

## Left to the builder

- `dive_writes.dart` is at 799 of 800 lines, so part of it moves to a file of
  its own.
- Tests cover each field and cover rule, library sites, and undo through the
  change log.
