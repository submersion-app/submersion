# Country flags on dive centers

Release: v1.8.8. Builds on the per-section flag switches of issue #5001
(`2026-11-27-per-list-country-flags-design.md`).

## Intent

Dive center rows should show the small country flag that dive site rows
already show, so a diver can see at a glance where each center is. Sites,
dives, buddies and trips each have a flag and a switch for it; dive centers
have neither.

## Goals

- A flag before the location on every dive center row (detailed, compact,
  dense) and in the detail page header.
- A fifth "Country flags" switch, on the Dive Centers appearance page.
- A diver who hid site flags before this change sees no center flags after
  it, on every device, including one set up fresh.

## Non-goals

- The dive center picker sheet (choosing a center for a dive): unchanged.
- A stored country code on dive centers, country search for centers, or a
  country autocomplete in the center editor.
- Any change to how a country is recognised from text.

## Anti-goals

- A center flag showing for a diver who turned site flags off.
- Rows jumping or misaligning when some centers have a flag and others not.

## Approaches

- **A. Read the flag from the center's country text (chosen).** The
  existing free-text `country` goes through `shownFlagCode`, whose resolver
  (`countryCodeFor`) already reads names in several languages; this is the
  fallback site rows use when a site has no stored code. No change to the
  `dive_centers` table.
- B. Store `dive_centers.country_code` the way buddies do, with a backfill
  rung, reconciliation on every write path and sync support. Draws the same
  flags at about twice the schema and sync work, and adds a code that can
  drift from the text. Rejected for now; it can be added later if country
  search for centers is wanted, without changing what A builds.

For the switch: its own switch copied from the Sites switch on upgrade
(chosen), over one starting on for everyone (would show flags to a diver who
hid them) or following the Sites switch (one switch for two lists, which
#5001 moved away from).

## Decided design

### Drawing

- `FlagSection` gains `diveCenters`, whose `switchProvider` is the new
  setting's selector.
- **Detailed row** (`DiveCenterListTile`): the location line becomes a
  `LocationWithFlag` with the center's `country`; the pin is its
  `fallbackLeading`, so a center with no recognised country keeps the pin.
- **Compact row** (`CompactDiveCenterListTile`, also used by global search):
  `LocationWithFlag` before the location line, no fallback.
- **Dense row** (`DenseDiveCenterListTile`): `LocationWithFlag` before the
  right-aligned location column, aligned as the dense site row does it.
- **Detail header** (`_HeaderSection` in `dive_center_detail_page.dart`): the
  flag replaces the pin at the site header's size (height 14, gap 8), pin as
  fallback.
- Flags stay hidden from screen readers. The detail header shows the city
  when there is one, so when a flag is drawn and the country text is not in
  that line, the line's semantics label adds the country (the #5001 buddy
  badge rule).

### Settings

- Column `diver_settings.show_dive_center_country_flags`, wire key
  `showDiveCenterCountryFlags`, `INTEGER NOT NULL DEFAULT 1 CHECK (... IN
  (0, 1))`.
- Rung v413 (numbered 413 because open PR #5326 claims 412): assert the column; when the rung created it, copy
  `show_country_flags` (the Sites switch) into it. No `updated_at` or HLC
  stamp. `beforeOpen` re-asserts the column and never copies.
- Full settings wiring as #5001: table, `DiverSettingsRepository` (insert,
  update, read), `AppSettings` field, constructor and `copyWith`, a setter
  that waits for load, a selector provider, the serializer defaults (`true`),
  and a conflict catalogue entry.
- Sync from older peers: `withDerivedFlagSwitches` adds the new key, so a
  row new to this device takes the payload's `showCountryFlags` when the
  key is missing. A row this device already holds keeps its own value
  (existing behaviour). The sync floor does not move.
- `SectionCountryFlagsTile` and `flagSectionFor` gain `diveCenters`, with
  the subtitle "Show a small flag beside each dive center's location". All
  new strings in all 11 languages.

## Constraints

- `dive_center_list_content.dart` is 1009 lines, over the 800 guard's
  intent; the change there stays a few lines.
- New rungs and helpers go under `lib/core/database/migrations/`, never in
  `database.dart`.
- Tests that change process-wide state restore it.

## Left to the builder

- Names of the Dart field, provider and setter, and the conflict label
  wording.
- Whether the rung's copy lives in the existing switch helper or its own.
