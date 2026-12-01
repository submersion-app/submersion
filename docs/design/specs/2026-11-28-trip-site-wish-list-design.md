# Trip site wish list

Date: 2026-11-28. Status: implemented, awaiting review.

## Intent

A diver planning a trip often knows which sites they want to dive long before
they know which day, or whether, they will dive them. Today the only way to
record that is a planned dive, which needs a date and fills the log with
placeholders. The trip should hold a wish list of sites. Any of them can be
turned into a planned dive on the trip, and each is ticked off once a dive
there is logged.

## Goals

- A "Sites to dive" list on the trip, at the head of its Dives tab, shown
  whether or not the trip has dives yet.
- Add a site from the site picker, including the built-in catalogue (picking
  a catalogue site creates the diver's own site, as everywhere else).
- Each wish shows where it stands, as an icon and a word:
  - **Not planned yet**: no dive at the site on the trip.
  - **Planned for <date>**: an undived plan at the site on the trip.
  - **Dived on <date>** or **Dived N times**: a logged dive there.
  - **Checked off**: ticked by hand with no logged dive there.
- **Plan a dive here** opens a new planned dive with the trip and the site
  filled in, on today during the trip and on its first day otherwise.
- A logged dive at the site ticks the wish off by itself. A diver can also
  tick one off by hand, for example when they dived the site before the trip
  started or logged the dive somewhere else.
- The list syncs between devices like the rest of the trip.

## Non-goals

- No reordering, priorities or per-wish notes. They can be added later
  without a schema change to what exists.
- No wish list on the site page or across trips.

## Design

### Data

`trip_site_wishes` (v409): `id`, `trip_id` and `site_id` (both cascade),
`checked_off_at` (nullable epoch ms), `created_at`, `updated_at`, `hlc`, and
a unique (`trip_id`, `site_id`) key, which holds a site to one wish per
trip and serves reads by trip. A full synced entity
(`tripSiteWishes`) with its own clock and `updated_at`, tracked by the change
log under its trip, and tombstoned by diver deletion. It is additive, so the
compatibility floor does not move.

Two devices that wish for the same site on a trip while apart mint two ids
for one pair. Sync settles them into one wish: the lowest id survives, as for
the other junctions with a unique pair (`_reconcileJunctionIds`), and it
carries the tick of whichever copy changed last, by clock, so a tick or
untick made on either device outlives the copy it was made on. When the
incoming copy survives, the local one's pending sync mark moves to it, so a
tick made here and not yet published still goes out. Both devices apply the
same rule to the same two copies and converge without republishing.

Planned and dived are not stored. They are read from the trip's dives at the
site (its side trips' included), using the same "undived plan" query as the
day picker (`TripUndivedPlanQueries`), so a mirrored buddy dive counts as
dived (issue #3924). That keeps the list right whichever way a dive arrives:
logged by hand, downloaded, imported, synced or reassigned to the trip.

### Agent access

`trip_site_wishes` is a read entity under its trip and a write family: an
agent adds a site, ticks it off or takes the tick back, and removes it,
through the same `applyChanges` the trip page saves with.

### Editing

The trip page is locked by default and every change goes through its sitting
(issue #4527). The wish list is a `SittingList` under the new card id
`siteWishes`, on the Dives tab. Add site, a tick and Remove unlock a locked
page and wait for Save. Plan a dive makes a record of its own, so like the
locked page's other "make another record" actions it needs no unlock.

At Save the repository writes the difference. A wish for a site the trip
already has a stored wish for (another device's, synced in meanwhile) is not
added a second time.

## Testing

- Status and ordering rules, and the plan date, as pure functions.
- The sitting list helpers.
- The repository: add, tick, untick, remove with a tombstone, the duplicate
  guard, and the cascades from trip and site.
- The v409 migration and its unique pair, the sync round trip and the
  settling of two devices' copies of one pair, and the agent read and write
  family.
- The section widget: empty state, every state's icon and word, done wishes
  after open ones, read-only outside a trip page, and a long list of a site
  dived many times at phone width.
