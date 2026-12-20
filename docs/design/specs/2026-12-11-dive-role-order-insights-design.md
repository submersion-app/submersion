# Dive role order and role insights (issue #5581)

## Intent

Divers who log many people per dive (buddy, dive guide, divemaster,
students, other divers, a custom Boat Captain) asked for three things:

1. Their own order of dive roles, set by dragging on the Dive roles page as
   on the Dive types page (#5418), so the roles they use most sit at the top.
2. The people on a dive listed by that role order first, then by name, so
   the dive's buddies group by role.
3. An Insights card for the roles the other people on a dive held, like the
   My role card (#4409), and a way to see which buddies held a role and how
   often.

## Goals

- One order of dive roles per diver, used wherever roles are listed: the
  Dive roles page, every role picker (buddy role sheet, my role sheet, bulk
  edit, Refine), and the new Insights card.
- Until the diver reorders anything, and after a reset, the order is today's
  order: built-in roles in seed order, then custom roles by `sort_order` and
  name. Nothing moves in the pickers for a diver who never drags. On the
  Dive roles page the custom roles, once listed first under their own
  header, now follow the built-ins, so a role added there is scrolled into
  view.
- The dive detail's Buddies section lists people by their best-placed role in
  that order, then by name. Each person's role line lists their roles in the
  same order.
- Insights > Social gains a "Roles of the people you dived with" card: per
  role, the dives on which someone held it and how many different people did.
  Tapping a role opens the people who held it, with their dive count in that
  role, each opening the buddy's page.

## Non-goals

- `DiveRoleSet`'s canonical order is unchanged. It decides which role the
  scalar `dive_buddies.role` / `dives.diver_role` columns store, and every
  device must agree on it, so a personal order must never touch it. The new
  order is display only.
- `BuddyWithRole.roles` keeps `DiveRoleSet` order (its first entry is the
  primary role). Display sorts a copy.
- The buddy editor on a dive (the open Buddies card, `BuddyPicker`) keeps the
  order people were added, so a row does not jump while its role is being
  changed. (Builder call.)
- PDF logbooks and the exports keep their order of people.
- The My role card keeps its count-descending bars.

## Approaches

1. **JSON list of role ids in diver settings (chosen).** A nullable
   `diver_settings.dive_role_order`, the shape of `dive_type_order` (v420),
   riding the settings load, save, sync and conflict plumbing. Null means the
   default order. Reset writes null.
2. **Rewrite `dive_roles.sort_order`.** Ruled out: built-in rows are shared by
   every diver on the device (null `diver_id`).
3. **A positions table.** Needs a new sync entity for a value that always
   changes as a whole. Rejected, as for dive types.

## Decided behaviour

### Order

- **Default:** the repository order (built-ins in seed order, then custom).
  Unlike dive types this is not alphabetical: the role list had a sensible
  order already and the issue asks only to be able to change it.
- **Setting an order:** the first drag writes the whole list as displayed,
  hidden built-ins included, with the moved role in its new place.
- **Roles not in a stored order** (a custom role created later, one synced
  in, a built-in added by a future release) follow every ordered role, in
  the default order among themselves.
- **Unknown ids** in the stored list are skipped.
- **Reset:** an app-bar action on the Dive roles page, disabled while the
  order is the default, with an Undo snackbar, as on the Dive types page.
- **Dive roles page:** one reorderable list with drag handles. Built-in and
  custom roles interleave freely; the Custom and Built-in section headers go,
  as they did on the Dive types page. Each tile keeps its content: custom
  roles keep rename and delete, built-ins keep the Show switch, and the
  subtitle says Custom or Built-in so the two stay distinguishable.

### Shared ordering code

The id-list ordering of `dive_type_order.dart` (place the ordered ids first,
skip unknown and repeated ids, append the rest; move one id; rank map; sort
ids by rank) moves to `lib/core/ordering/id_order.dart` as generic functions.
`dive_type_order.dart` keeps its public functions, now delegating, so no dive
type caller changes. Roles use the same functions with "the rest in the
given order" instead of alphabetical.

### Buddies section of a dive

- Sort key per person: the smallest rank among their roles in the diver's
  order, then the name (case- and accent-folded, `foldedTextComparator`),
  then the buddy id. A role missing from the order (not loaded yet) ranks
  after every known role.
- Each person's role line lists their roles in the diver's order.
- The diver's own role row stays first, as today.

### Insights card

- Placed directly after My role on the Social page.
- Rows in the diver's role order, one per role that at least one person held
  on a dive in the Insights filter. Each row: the role, a bar for the dives on
  which someone held it, and a second line "N people".
- A person's roles on a dive are resolved by `DiveRoleSet.resolveBuddy`, the
  rule the dive detail uses (a person linked to a dive twice takes the last
  link, as on the dive's page), in Dart, from the `dive_buddies` scalar and the
  `dive_buddy_roles` junction of the dives in scope. A dive with three
  students counts once under Student; one person with two roles counts under
  both.
- Other Diver is a row like any other: the card is about roles, and the
  issue names Other Diver explicitly. (The buddy rankings keep leaving it
  out.)
- A role another diver created (not visible to the dive's owner, by
  `diveRoleVisibleSql`'s rule) is not a row, as on My role.
- Buddies excluded from the rankings (#3624) count like everyone else. The
  flag keeps a placeholder out of the buddy rankings (Top buddies, records);
  this card summarises roles, and leaving them out of the people count while
  their dives still count would show a bar with no people. (Builder call.)
- Tapping a row opens a bottom sheet titled with the role: the people who
  held it, most dives first, then by name, each with that count. Tapping a
  person opens their buddy page. There is no query relation for the roles of
  the other people on a dive, so the sheet lists people, not dives; adding
  one is out of scope. (Builder call.)
- Empty state when no dive in scope has a person with a role, error state as
  the other cards.

## Storage and sync

- Column `diver_settings.dive_role_order`, `TEXT`, nullable, schema v452
  (renumbered from 437 and then 448 as main moved past them while this was
  open), with the `before_open` backstop beside the
  v420 one. No backfill.
- `AppSettings.diveRoleOrder` (`List<String>?`), encoded and decoded in
  `DiverSettingsRepository` beside `diveTypeOrder` (shared encode/decode).
- Conflict catalogue entry with a localized label.
- The column is in the `listArrangement` sync fact group: a reorder stamps
  only `list_arrangement_hlc`, never the row clock, so a device holding stale
  settings cannot republish them over a peer's newer change by dragging a role.
- The agent-access SQL column notes gain the column.
- Strings through the ARB files in every locale.

## Decisions

| Question | Chosen | Rejected | Why |
| --- | --- | --- | --- |
| Default order | today's order | alphabetical | nothing moves for divers who never reorder; the issue does not ask for alphabetical |
| Where the order lives | diver settings JSON | `dive_roles.sort_order` | built-in rows are shared by all divers on a device |
| Canonical primary role | unchanged | follow the diver's order | it is a cross-device storage rule; a personal order would make devices disagree |
| Sort people in the dive editor | no | yes | rows would jump while a role is changed |
| Insights metric | dives and distinct people | one of the two | "how many buddies fall into that role" needs people, a bar needs dives |
| Insights bar order | diver's role order | count descending | the issue's point is the diver's own grouping |
| Role resolution for Insights | Dart over `resolveBuddy` | new SQL rule | one spelling of the read rule; a SQL twin of `resolveBuddy` would be a second |
| Drill-in | people sheet | filtered dive list | no query relation exists for others' roles; a new one is out of scope |
| Buddies excluded from rankings | counted | left out of people | the card summarises roles, not a buddy ranking; leaving them out would show bars with no people |
| Sync clock of a reorder | `listArrangement` group clock | settings row clock | a reorder is an arrangement like a sort; the row clock would republish stale settings |
| Shared ordering code | generic `id_order.dart` | copy for roles | one rule for both catalogues |

## Cross-examination

- *Does the personal order leak into stored data?* No: `DiveRoleSet` and
  `BuddyWithRole.roles` are untouched; only widgets sort copies.
- *Large logbooks (15,000 dives, several people each):* the card reads one
  row per `dive_buddies` link and per junction row in scope and groups them
  in one pass in Dart: tens of thousands of short rows, read once per filter
  change and kept alive five minutes like the other Social cards.
- *Many roles:* each row is short (one bar, one line); twenty custom roles
  give twenty rows, which scroll with the page.
- *Long role and person names:* rows and sheet entries ellipsize; the sheet
  scrolls.
- *Diver switch:* the order lives in that diver's settings and the role list
  reloads per diver, so another diver's order never applies.
- *A role id with no row:* it is not an Insights row (as on My role); in the
  Buddies section it ranks after every known role and shows its raw slug, as
  today.
