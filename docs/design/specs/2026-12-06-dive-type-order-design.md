# Dive type order (issue #5418)

## Intent

Dive types have no order a diver can recognise. Built-ins carry `sort_order`
0 to 14 in seed order (Recreational, Technical, Freedive, Training, Wreck, ...)
and every custom type gets `max + 1`, so custom types always trail the
built-ins in creation order. The reporter asked for either alphabetical order
or an order the diver drags into place, mixing built-in and custom types, and
prefers the second.

This design gives each diver their own order of dive types. It starts
alphabetical, the diver can drag types into any order on the Dive types page,
and a reset button puts it back to alphabetical.

## Goals

- One order of dive types per diver, used everywhere dive types are listed:
  the Dive types page, every dive type picker, and the type badges on dives.
- Until the diver reorders anything (and after a reset), the order is
  alphabetical by the name shown on screen, built-in and custom mixed, in the
  current language.
- Dragging on the Dive types page sets a custom order, built-in and custom
  types interleaved freely.
- A reset button on the Dive types page returns to alphabetical.
- The order syncs with the rest of the diver's settings.

## Non-goals

- Starred favourites (#4413) are unchanged: pickers still lift starred types
  to the top, in the diver's order among themselves, then the rest in the
  diver's order.
- A dive's representative type (the first `dive_dive_types` row by
  `created_at`, used where only one type fits, in stats and in exports) is
  unchanged. Only the badge display order follows the diver's order.
- Site types (#1765) are a separate catalogue and are not touched.
- Connections search keeps its own ranking (busiest first, then by label,
  then favourites lifted; `entity_search_field.dart`), since there the most
  used types are what a diver is searching for. (Builder call.)
- The agent-access records keep their current ordering.
- The backup does not carry `diveTypeOrder`, mirroring favourites, which it
  does not carry either. (Builder call.)

## Anti-goals

- One diver's reordering must never change another diver's order on the same
  device. Built-in rows are shared (null `diver_id`), so the order cannot live
  on the rows.
- Alphabetical must follow the displayed (translated) name, never the stored
  English name of a built-in.

## Approaches

1. **JSON list of ids in diver settings (chosen).** A nullable
   `diver_settings.dive_type_order` column holding a JSON list of dive type
   ids in the diver's order. Null means alphabetical. This is the same shape
   as `favourite_dive_type_ids` (v371, #4413) and `preferred_currency_codes`
   (v403, #4997), so it rides the existing settings load, save, sync and
   conflict plumbing. Reset writes null.
2. **A per-diver positions table** (diver, type, position). Works, but needs
   a new sync entity, serializer arms and conflict handling for a value that
   always changes as a whole. Rejected.
3. **Rewrite `dive_types.sort_order`.** Ruled out: built-in rows are shared by
   every diver on the device.

## Decided behaviour

- **Default and reset:** null order means alphabetical by displayed name
  (`DiveTypeDisplay.localizedName`), compared case-insensitively and
  locale-aware where the platform supports it; ties broken by id so the order
  is stable.
- **Setting an order:** the first drag on the Dive types page writes the whole
  list as currently displayed, with the moved item in its new place.
- **New types land at the end.** Any type not in a stored order (a custom type
  created later, one arriving by sync or import, a built-in added by a future
  release) is listed after every ordered type. Several such types sort
  alphabetically among themselves.
- **Unknown ids are skipped.** An id in the stored list with no matching type
  (a deleted custom type, another diver's type, one from a newer version) is
  ignored when ordering.
- **Badges follow the order.** The dive type badges on dive list cards (both
  the card stat row and the compact tile), and in the dive detail header, list
  a dive's types in the diver's order rather than in the order they were
  added to the dive.
- **A dive's own types are displayed in the diver's order everywhere they are
  listed, display only.** Besides the badges, that is the "Dive type" row in
  the dive detail (`dive_detail_details_section.dart`), the chip row in the
  header card editor (`dive_header_card_editor.dart`) and the selected chips
  in `dive_type_multi_select_field.dart`. The editors sort only what they
  draw: the id list they hand back through `onChanged` keeps the dive's
  stored order, because the save writes `created_at` in list order and the
  first row is the representative type. A test proves a save after reordering
  leaves the stored order unchanged. (Builder call.)
- **Bulk edit:** the list of types already on the selected dives, sorted by
  label today (`bulk_dive_edit_page_collections.dart`), follows the diver's
  order. (Builder call.)
- **UDDF export:** the dive type definitions in the file follow the provider's
  order. Their order carries no meaning there, since dives reference types by
  id. (Builder call.)
- **Upgrade:** a diver who never reorders sees alphabetical order after the
  upgrade instead of the old seed order. That is the point of the issue, so
  no rung preserves the old order.
- **Reset button:** an app-bar action on the Dive types page, following the
  Currencies page (#4997): it writes null and shows a snackbar with Undo that
  restores the previous list.

## The Dive types page

Today the page shows a Custom section, then a Built-in section with the
Show switch column header. It becomes one reorderable list in the diver's
order, each tile with a drag handle, keeping each tile's existing content
(badge preview, Custom or Built-in subtitle, favourite star, Show switch for
built-ins, edit and delete for custom types). The Show column header stays
above the list so the switches on built-in rows keep their label. Hidden
built-ins stay in the list in their place, as today.

## Where the order is applied

- `diveTypesProvider` returns types in the diver's order, so every picker that
  reads it (the dive edit multi-select field, Refine, Connections search, bulk
  edit) inherits it with `favouritesFirst` still applied on top. Alphabetical
  needs the app's localizations outside a widget, which
  `l10nForLocaleTag(ref.watch(localeProvider))` already provides.
- A provider exposing each id's rank in that order lets the badge rows sort a
  dive's type ids without rebuilding per row, in keeping with the
  call-once-per-list contract in `dive_type_label_resolver.dart`.

## Storage and sync

- Column `diver_settings.dive_type_order`, `TEXT`, nullable, added in the next
  schema rung (v420; open work already claims 418 and 419) with the usual
  `before_open` backstop beside the v371 one in
  `before_open_settings_columns.dart`. No backfill: null already means
  alphabetical.
- `AppSettings.diveTypeOrder` (`List<String>?`), encoded and decoded in
  `DiverSettingsRepository` alongside `favouriteDiveTypeIds`.
- A conflict catalogue entry in `diver_settings_fields.dart` with a localized
  label, like `favouriteDiveTypeIds`.
- Copy (reset tooltip, reset snackbar, undo, drag handle semantics, conflict
  label) goes through the ARB files in every locale.

## Left to the builder

- The exact pure function signatures (ordering, moving an item, rank map),
  their file placement under `lib/features/dive_types/domain/`, and the
  provider names.
- Whether the reset action is hidden or merely a no-op while the order is
  already alphabetical.
- Test layout, following the favourites (#4638) and currencies (#5062)
  changes as templates.
