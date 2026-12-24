# Automatic cover photo for trips

Issue: #6062. Release: v1.8.9. Follows
[cover photos](2026-12-06-cover-photos-design.md) (#2023) and the
[trip overview card](2026-12-18-trip-overview-cover-card-design.md) (#5909).

## Intent

A trip with photos should look nice without the diver doing anything. Today
its page shows a cover only after the diver unlocks the header and chooses
one. With this change the app picks one itself until the diver does.

This replaces decision 3 of the cover photos design ("Only a chosen cover")
for the trip page. Sites and dives keep that decision.

## Goals

- A trip with no chosen cover shows an automatic one in its page header.
- A setting turns this off. It is on by default, for existing divers too.
- A cover the diver chose always wins.
- Home's Recent outings card and the trip page show the same photo.

## Non-goals

- No automatic photo on trip list cards: they keep their small map (#5886).
- No automatic cover for sites or dives.
- No "No photo" control for a single trip. The diver chooses another photo,
  or turns the setting off.
- No image analysis (sharpness, faces, colour) in the ranking.

## Anti-goals

- The header must never show the "unavailable" placeholder for a photo the
  app picked itself.
- Showing an automatic photo must never write to the trip or cause a sync, so
  the header does not record that a photo's original is missing. Nor does
  the media resolver behind it: it leaves the look at a cached thumbnail's
  original to the next ordinary tile.

## Decisions

Made with the maintainer:

1. **Placement:** the trip page header only.
2. **No photo on one trip:** no per-trip control.

Proposed here, for approval:

3. **Ranking:** the one Home already uses (`chooseOutingCover`): favourites,
   then photos and videos with a confirmed species tag, then the rest. In each
   group photos come before videos, then the earliest first, then by id. The
   pick changes only when the trip's photos, favourites or tags do.
4. **Which photos count:** those the diver could choose by hand today
   (`CoverPhotoRepository`): on the trip, its dives or its side trips, and
   visible to the current profile. Photos known to be missing are left out,
   unless cloud storage holds a copy the header can draw: a photo's original
   or smaller upload, or a video's poster.
5. **A photo this device cannot draw** is passed over for the next in rank.
   After three failures the header shows no photo, as today, even if other
   photos have joined the shortlist since. The header
   keeps its own record of failed photos, which lasts until the app restarts:
   a dive card may still have the thumbnail of a photo whose original failed.
   A cover chosen by hand keeps today's behaviour.
   A photo held only in cloud storage loads its original, as a chosen cover
   does, so it is sharp; the stored thumbnail is only 512 px wide. While a
   slow download runs the header keeps its loading tile, for up to about three
   minutes, and then the photo counts as one this device cannot draw.
6. **The unlocked header** shows the automatic photo with the caption "Picked
   automatically" and the Choose button, without Remove. Removing a chosen
   cover brings the automatic one back while the setting is on.
7. **The setting:** "Automatic trip photo", in Settings > Appearance > Trips,
   under a new "Trip Details" heading. Stored per profile in `diver_settings`
   and synced, like the switches beside it.
8. **Home:** for a trip, Recent outings shows the chosen cover, else the same
   automatic pick. It does so whatever the setting says, because Home already
   picks a photo today. Outings without a trip are unchanged.
   A slow download is waited out there too, behind the map or skyline.

## Approaches

1. **Work the pick out when the page is shown (recommended).** Nothing is
   stored, so nothing syncs or goes stale, and turning the setting off is
   instant. Cost: one more query when a trip page opens.
2. **Save the pick as the trip's cover.** Simplest to draw. But a pick could
   not be told from a choice, every trip would sync a change, and turning the
   setting off would leave the photos behind.
3. **Save the pick in a column of its own.** The photo would stay the same as
   better ones are added. But it needs a second synced column, and two devices
   can disagree over it.

## What changes

- `CoverPhotoRepository`: a read of the ranked automatic covers for given
  trips, using the existing qualification rule. The ranking function moves out
  of the dashboard feature so both callers share it.
- One provider answers "which cover does this trip show, and was it chosen?".
  `TripHeaderRows`, the story's Trip page and the cover editor all read it, so
  the card and the totals placed in it cannot disagree.
- `CoverBand` gains a failure callback, used only for automatic picks.
- `homeRecentOutingsProvider` uses the shared read for trip outings.
- `diver_settings.auto_trip_cover`, boolean, default true, with a migration
  rung and backstop. Open PRs hold schema versions 463 to 465, so this takes
  466, checked again before merge.
- Strings in all 11 languages, the settings conflict label, and the generated
  column notes.

## Testing

- Ranking: every tier, videos, undated items, ties.
- Repository: trip, dive and side trip photos; another profile's hidden
  photos; missing photos; no write to the trip.
- Page: automatic photo shown, chosen cover wins, setting off, no photos, a
  failed photo moves to the next, three failures show no band, unlocked
  header, phone and desktop widths.
- Setting: migration, default on, round trip through sync, older peer.
- Home: a chosen cover wins, and the pick matches the trip page.
