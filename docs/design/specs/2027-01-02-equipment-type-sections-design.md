# Equipment sections per gear type

Issue: #4185 (second request; the first shipped with #4975)

Supersedes `2026-11-09-equipment-detail-hidden-sections-design.md`, written
before #4975 gave the page a shared order and visibility. Its rule (the type's
choice, else the shared one, else shown) and its goals are kept: a due service
and a condition warning are never hidden, and data never looks lost. Hiding
Firmware also hides the word on a safety update, as it has since #4975; that is
left to a change of its own.

## Goal

A diver who does not follow service or components on a mask or a snorkel can
hide those sections for that type, and keep them on a regulator.

## Design

- **Set where it bothers.** An item's menu has "Sections for Mask": a sheet on
  a phone, a dialog on a desktop, with one switch per section the type can
  have. Settings lists the types that differ ("Exceptions by Type"), so a
  choice is found again.
- **The type's own on top.** The shared choice (#4975) stays the base. A type
  holds only what it sets for itself, and that wins, in both directions.
  Switching back to the shared value drops the entry. An entry the shared
  choice later comes to match is kept, and is not listed as an exception until
  the two differ again.
- **One order for every type**, as decided in
  `2026-11-27-equipment-detail-card-order-design.md`.
- **Hidden, not lost.** Nothing is deleted. A locked page that hides sections
  ends with a line that says so; Show reveals them for this visit, Customize
  opens the choice. Unlocked, an editable hidden card waits on the add strip,
  as before.
- **Safety signals stay.** The service banner in the header is no section. The
  condition findings card shows while the item has an active finding of caution
  or more, with a note saying why; the trend cards stay hidden, so the line at
  the end shows too when there are any.
- **The line keeps its word.** It shows only when a hidden section has
  something to add, and Show belongs to the open page, not to the item.

| Shared | Type | Type shows | Others show |
|---|---|---|---|
| on | - | yes | yes |
| on | off | no | yes |
| off | - | no | no |
| off | on | yes | no |

## Storage and sync

`diver_settings.equipment_type_sections` (TEXT, nullable), schema v860:
`{"mask": {"serviceClocks": false}}`. Null means no differences.

- A column of its own, because an older build reads the existing column as a
  list and rewrites it without keys it does not know.
- Additive and nullable, so the sync floor does not move. An older peer omits
  the column, and the receiver keeps its value.
- Type and section names this build does not know are kept on save.

## Decisions

| Question | Choice | Rejected |
|---|---|---|
| Where is it set? | Item menu, plus an overview in Settings | A grid of all types and sections |
| Built-in defaults per type? | None | Would hide cards on update, and add a third layer that explains itself poorly |
| Can a type show what is hidden for all? | Yes | Hiding only; would need a switch per remaining type |
| Show a hidden section once it has data? | No | The switch would say off while the card shows |
| Is the hidden line counted? | No | "3 sections hidden": some sections draw nothing when empty, so the number would promise cards that do not appear |
| Can Details be hidden? | Yes | The earlier spec said no, but #4975 shipped it as hideable, and it stays reachable |
| A new item whose type is picked on the page? | Cards that are open stay open | Closing them under the diver, who may be typing in one |
| Several types at once? | Yes, by copying one type's choice. A target's own choice for other sections stays | Repeating it per type; replacing the targets, which would drop choices unannounced |
