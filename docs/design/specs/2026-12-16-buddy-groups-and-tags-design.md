# Buddy groups and buddy tags (#5814)

## Intent

A diver's buddy list mixes people from very different parts of their diving
life: divemasters and instructors who work at particular dive shops, people
from a club, people met on a trip. Today the list is one flat alphabetical
run, so the diver cannot see those circles, and when logging a dive with a
shop they scroll past hundreds of names to find that shop's staff.

This adds two ways to organise buddies:

- **Buddy groups**: named circles of buddies ("Ocean Divers staff",
  "Thursday club"). A group may link to one dive centre, which makes it that
  shop's people. The Buddies list can be grouped by them, and the dive
  editor's buddy picker leads with the shop's people when the dive is at
  that shop.
- **Buddy tags**: the existing tag system gains buddies as a scope, so a
  buddy can carry generic tags like every other tagged entity.

## Goals

- Create, rename, delete buddy groups; give each an optional dive centre and
  notes; add and remove members from either side (the group or the buddy).
- A buddy may belong to any number of groups (a freelance instructor at two
  shops who is also in a club).
- The Buddies list can group by buddy group or by tag, with collapsible
  headers like trips in the dive list, and remembers the choice.
- On a dive whose dive centre is linked to one or more groups, the buddy
  picker shows those groups' members first, then everyone else.
- Tags apply to buddies, through every tag surface that other scopes use.
- A dive centre's page lists the people in the groups linked to it.

## Non-goals

- No top-level Groups section in the navigation; groups live inside Buddies.
- No group "type" field (shop, club, other): the centre link already marks a
  shop group.
- No hiding of non-members in the picker; it reorders, it never filters out.
- No group or tag information on shared buddy cards (NFC / QR / file).
- No UDDF or CSV export of groups or buddy tags (backup and sync carry them).
- No global search over groups.
- No per-group statistics (shared dives per group) in this build.

## Anti-goals (a failure even if it technically works)

- A buddy who is not in the shop group becomes harder to find on a shop dive
  (the regular buddy who came along must stay one scroll away, never behind
  a filter).
- A private grouping ("people I avoid") leaks to another diver through a
  buddy card, a shared library or an agent read outside the diver's own
  profile.
- Merging two buddies drops one of their groups or tags.
- The list grouped by group duplicates a buddy so heavily that counts or
  selection break: a buddy under two headers is one buddy, selected once.

## Constraints

- Schema is v446 today; this adds one rung. Tables go in
  `lib/core/database/tables/`, the rung and helpers in
  `lib/core/database/migrations/`, never in `database.dart`.
- Every new table and column syncs with an HLC through the existing sync
  serializers, change log and backup, following the clockless child design
  (#1769): a child change never re-stamps its parent.
- The tag scope follows the tag scope registry (`tag_scope_tables.dart`), as
  dive centres did in #5354: an `applies_to_buddies` flag on `tags` and a
  `buddy_tags` junction. Existing tags do not gain the scope (default false);
  tags created afterwards are offered everywhere (#4407).
- `buddy_picker.dart` (900 lines) and `buddy_list_content.dart` (1090) are
  already over the 800-line guide and `dive_center_detail_page.dart` is at
  761: new code goes in new files and those files only gain call sites.
- UI follows `docs/developer/ui-conventions.md`; every string localised.
- Buddies are per diver profile (`buddies.diver_id`); groups are too.
- Ownership scoping (my call): a group is always owned by one profile
  (`buddy_groups.diver_id` set, never null). A group may hold any buddy the
  profile can see, including ownerless buddies (`diver_id` null, which
  `buddy_repository.dart` already shows in every profile), and may link an
  ownerless centre. The grouping stays private because every query that
  reads groups (list grouping, buddy detail, the picker lookup, the centre's
  People section, agent reads, the member picker) filters `buddy_groups` by
  the active profile. Profile B never sees profile A's groups, even around a
  buddy or centre both can see. Existing ownerless buddies need no change.

## Approaches considered

- **A. Shop affiliation on the buddy plus buddy tags.** A buddy links to one
  or more dive centres; clubs use tags. Smallest grouping model, but a club
  or a trip crew is only a tag and has no page or notes of its own.
- **B. A buddy group entity plus buddy tags (chosen by Eric).** Groups are
  first-class: named, with an optional centre and notes, and editable as a
  set. Tags stay for generic labels. More tables, but groups model shops and
  clubs the same way and give the picker an explicit "this shop's people".
- **C. Tags only.** Smallest build, but a tag has no link to a centre, so the
  picker could only guess a shop's people from dive history. Rejected.

Placement: groups live inside Buddies (a group-by control and a Manage groups
page) rather than as their own navigation section like Trips (chosen by
Eric). Picker: the shop's people first, everyone else below, rather than a
filter the diver must clear (chosen by Eric).

## Design

### Data

**`buddy_groups`** (new): `id`, `diver_id` (FK divers), `name` (text),
`dive_center_id` (nullable, FK dive_centers, set null on centre delete),
`notes` (text, default ''), `created_at`, `updated_at`, `hlc`.

**`buddy_group_members`** (new junction): `id`, `group_id` (FK buddy_groups,
cascade), `buddy_id` (FK buddies, cascade), `created_at`, `hlc`. One row per
(group, buddy) pair; a clockless child of the group.

**`tags.applies_to_buddies`** (bool, default false) and **`buddy_tags`**
(junction per the registry: `id`, `buddy_id`, `tag_id`, `created_at`, `hlc`),
a clockless child of the buddy.

**`diver_settings.buddy_list_group_by`** (text, nullable): `none`, `group`,
`tag`. Null reads as `none`. Synced in the list-arrangement fact group with
`site_list_group_by` and `certification_list_group_by`.

Several groups may link the same centre ("Ocean Divers staff", "Ocean Divers
Tuesday crew"). Group names need not be unique, but the Manage groups page
warns on an exact duplicate within the profile (my call: a warning, not a
block, since two shops can share a name in different towns).

### Buddies list: grouping

A "Group by" control on the Buddies list, the same control the Sites and
Certifications lists use: None, Buddy group, Tag. The choice is saved in
`buddy_list_group_by`; folded headers behave as the Sites list's do.

- **Buddy group**: one collapsible header per group, alphabetical, showing
  the group name, a shop icon when it links a centre (with the centre name as
  a subtitle), and the member count. Buddies with no group sit in a final
  "No group" section. A buddy in two groups appears under both.
- **Tag**: one header per buddy tag, coloured like the tag chip, then "No
  tags". A buddy with several tags appears under each.
- Within a header the list's current sort applies.
- While grouped, the list's pinned "Favorites" header is not shown; the
  grouping replaces the flat order, and a favourite keeps its star wherever
  it appears (my call). Grouping None keeps today's favourites header.
- Selection, counts and bulk actions treat a buddy as one buddy wherever it
  appears; the list's total count is buddies, not rows.
- When no groups (or no buddy tags) exist yet, the grouped view shows
  everyone under "No group" with a one-line hint and a "Manage groups" action
  (or the tag manage page).
- Table mode keeps its current ungrouped behaviour unless the Sites table
  already groups, in which case it matches Sites (left to the builder to
  confirm).
- The list's filter sheet gains Group and Tag through the buddy query
  entity, as centre tags did.

### Manage groups page

Opened from the Buddies list's overflow menu ("Manage groups"). Lists the
diver's groups with member count and linked centre; a FAB creates one.

A group's edit page has: name, dive centre (the existing centre picker,
clearable), notes, and members (chips with remove, plus "Add members", which
opens a multi-select buddy picker). Delete asks to confirm and says the
buddies themselves stay.

### Buddy detail and edit

- Detail page: a Groups row (chips that open the group) and a Tags row (the
  tag chips every tagged entity shows), each hidden when empty.
- Edit page: a Groups card (add to an existing group, create a new one inline,
  remove) and a Tags card (the shared tag editor, scoped to buddies), as new
  edit sittings beside the existing ones.

### Dive buddy picker: shop's people first

`BuddyPicker` gains an optional `diveCenterId`. The dive editor passes the
draft's current centre, so changing the centre in the same sitting updates
the picker. When the centre is linked to one or more groups:

- The pick sheet shows one leading section per linked group, titled with the
  group name, holding its members in the sheet's usual order; then "All
  buddies" with everyone not already shown above.
- Order (chosen by Eric): the linked groups' sections, then the existing
  "Favorites" section, then "All buddies". Every buddy appears once: a
  favourite who is in a linked group shows in the group's section (with its
  star), not again under Favorites.
- A buddy in two linked groups appears only in the first (alphabetical).
- Each leading section is a foldable header, open by default, so a big shop
  group (80 staff, or three linked groups) folds away in one tap and "All
  buddies" is never more than a fold away. Fold state lasts for the sheet
  only (my call).
- Search still searches everyone; while searching, the shop sections are
  left out and the picker shows its usual search results (favourites, then
  everyone else).
- No linked group, or no centre: the sheet is unchanged.

Bulk dive edit passes the centre the bulk edit is setting, if any (my
call): the bulk page holds the dives' ids, not their centres.

### Dive centre page: People

The centre detail page gains a "People" section listing the members of every
group linked to it (each buddy once, grouped under the group name when more
than one group links it), with a link to the group's edit page. Hidden when
no group links the centre. Lives in its own file.

### Tags: the buddy scope

Through the exhaustive scope switches, as #5354 did for centres: Manage Tags
gains the "Buddies" scope (label, use-for checkbox, usage count, narrowing
line), the tag row mapper and entity gain the flag, import tag scopes and
UDDF tag parsing learn it, and tag uniqueness and usage messages cover it.

### Merge, delete, sync, backup

- **Merging buddies** moves the merged buddy's group memberships and tag
  links to the survivor, dropping duplicates (a pair already present), in the
  merge's existing transaction and change-log writes; the merge snapshot
  includes them so undo restores them.
- **Deleting a buddy** removes its memberships and tag links (cascade).
- **Deleting a group** removes its memberships; buddies stay.
- **Deleting a centre** leaves its groups with no centre.
- **Deleting a diver profile** deletes its groups (diver delete steps).
- New tables and the settings column join the sync serializers, change log,
  conflict catalogue and backup as their siblings do.
- Buddy cards (`buddy_card_builder.dart`) carry neither groups nor tags.

### Agent access

Agent access gains read and write families for buddy groups, group members
and buddy tag links, as other records have, so
`agent_write_coverage_test.dart` passes without exemptions. Reads stay inside
the active profile.

### Demo data

The demo seeder adds a shop group linked to a demo centre, a club group, and
a few buddy tags, so the feature shows in demo mode.

## Range checks

- A diver with no groups, 1 group and 30; a group with 0, 1 and 80 members;
  a buddy in 6 groups; 250 buddies grouped by tag with 15 tags; a centre
  linked by 3 groups; long group and centre names; phone and desktop widths
  on the Buddies list, Manage groups, the group edit page, the pick sheet and
  the centre page.

## Left to the builder

- Exact widget composition, card ids, file split and provider names.
- Sync serializer, change-log and conflict-catalogue registration details,
  following sibling tables (`dive_center_tags`, `trip` children).
- Whether the group edit page is a full page or a sheet on phone, following
  the nearest existing manage page (the tag manage page).
- Icons, within the project's icon set.
