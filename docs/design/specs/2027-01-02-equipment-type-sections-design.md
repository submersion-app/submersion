# Equipment sections per gear type

Issue: #4185 (second request; the first shipped with #4975)

## Goal

A diver who does not follow service or components on a mask or a snorkel can
hide those sections for that type, and keep them on a regulator.

## Design

- **Set where it bothers.** An item's menu has "Sections for Mask": a sheet on
  a phone, a dialog on a desktop, with one switch per section the type can
  have. Settings lists the types that differ ("Exceptions by Type"), so a
  choice is found again.
- **Differences only.** The shared choice (#4975) stays the base. A type holds
  only what it sets differently, and that wins, in both directions. Switching
  back to the shared value drops the difference.
- **One order for every type**, as decided in
  `2026-11-27-equipment-detail-card-order-design.md`.
- **Hidden stays hidden, also with data.** Nothing is deleted. The service
  banner in the header is no section, so a due service still shows. An editable
  hidden card waits on the add strip, as before.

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
| Several types at once? | Yes, by copying one type's choice | Repeating it per type |
