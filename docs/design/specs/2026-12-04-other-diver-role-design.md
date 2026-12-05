# Other Diver role

## Intent

Divers often know people who were on the same dive without being their
buddy: a friend in another team on the same boat, club members on a group
shore dive, an instructor leading a different group. Today the only ways to
log them are the built-in Buddy role, which makes them count as a buddy in
every statistic, or a custom role, which the statistics also count as a
buddy. A new built-in role, **Other Diver**, records that someone was there
without saying they were the diver's buddy.

## Goals

- A tenth built-in dive role, `otherDiver`, named "Other Diver", translated
  in every shipped language.
- Someone whose only role on a dive is Other Diver is not a buddy on that
  dive in any buddy statistic.
- They stay visible everywhere the question is "who was there".

## Non-goals

- No change to how the diver's own role works beyond hiding this role from
  the own-role picker.
- No UDDF or other interchange change: formats with no such concept carry
  the person as they carry any non-leader today.

## Anti-goals

- Hiding an Other Diver from the dive, their own page, search or filters.
- A stored flag that repeats what the role already says and can drift from
  it.

## Approaches

- **A. Decide from the primary role (chosen).** `dive_buddies.role` holds a
  person's primary role in the canonical order every device shares. Ranking
  Other Diver ahead of every other role makes it the primary whenever the
  person holds it. Each buddy statistic adds `role <> 'otherDiver'`, spelled once in a shared
  SQL helper. No schema change, no migration, and data written by older app
  versions reads correctly through the existing scalar-wins rule.
- **B. A stored "not a buddy" flag per link.** Needs a column, a migration
  rung, sync serializer changes and backfill, and duplicates the role.
- **C. Filter in Dart after loading.** Loads every link and its roles to
  count them; slow on a 15,000-dive log and splits the counting rule from
  the SQL that already does the counting.

## Design (as decided)

### The role

- `DiveRole.otherDiverId = 'otherDiver'`, appended to `DiveRole.builtInIds`
  and to `kSeedBuiltInDiveRolesSql` (sort order 9). The seed runs again on
  every open (`INSERT OR IGNORE`), so existing databases gain the row with
  no migration rung.
- Display name from l10n key `diveRole_builtin_otherDiver` ("Other Diver"),
  added to every ARB file.

### Ordering and combination rules (`DiveRoleSet`)

- Canonical rank: Other Diver first, then the other built-ins in list
  order, then custom ids, then Buddy last. The SQL mirror `_rankSql` in
  `diver_role_set_sql.dart` follows the same order. (Seed `sort_order`, the
  picker order, is separate and keeps Other Diver at the end of the list.)
- `normalize` drops Buddy when Other Diver is in the same set (the same
  shape as Solo being dropped beside any other role), so imports, merges
  and the union rule can never leave both.
- `toggle`: ticking Other Diver clears Buddy, ticking Buddy clears Other
  Diver. Other Diver beside a specific role (an instructor leading another
  group) is allowed.

Because Other Diver ranks ahead of every role, the primary role is
`otherDiver` exactly when the person holds it, alone or beside a specific
role. Such a person is not a buddy in any statistic. Older app versions,
which read only the primary role, show the raw id for them (the existing
`DiveRole.synthetic` fallback), never a wrong role.

### Who counts as a buddy

One helper, `buddyLinkCountsSql(alias)`, returns
`(<alias>.role IS NULL OR <alias>.role <> 'otherDiver')`. These read it:

- Insights Solo vs buddy, its drill-in, and the dive focus factors
  (`_soloBuddyColumnsSql`): a dive has a linked buddy only through a link
  that counts. A dive whose only people are Other Divers is solo when the
  diver's own role is Solo and not recorded otherwise.
- Insights Top Buddies (`getTopBuddies`).
- The regular-buddy observation input (`_buddiesByDive`).

Unchanged, because they answer "who was there": the dive's people section
and editors, the buddy list and its dive counts, the buddy page and its
statistics, connections, search and filters, signatures, the dive list's
people column, data-quality counts, export.

### Own-role picker

Other Diver describes someone else, so the picker for the diver's own role
leaves it out, and so do the dive filter's My role chips. A dive or filter
that already holds `otherDiver` (from an agent write or import) still shows
it.

### Copying a dive to a linked diver's log

When a dive is copied to the log of a linked diver profile who was an Other
Diver on it, that diver was not on the owner's team: on the copy, the owner
and everyone else on the dive are Other Divers (keeping any specific role),
and Other Diver is dropped from the diver's own roles.

## Left to the builder

- Exact placement of the shared SQL helper (next to the existing role SQL
  in `lib/features/dive_roles/data/`).
- Test fixtures: one dive with only an Other Diver, one with an Other Diver
  and a Buddy, one with Other Diver plus Instructor, at both a small and a
  many-dive scale.
