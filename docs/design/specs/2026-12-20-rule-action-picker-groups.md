# Rule action picker: groups and domain order

Issue: #5997

## Problem

The "+ Add action" sheet of the rule editor lists every action in one flat
list: the membership actions, the append action, then every settable field in
the declaration order of `BulkField` / `SiteRuleField`. That order grew with
the code and means nothing to a diver ("Set dive mode" is entry 48 of 55,
between the weather fields and the setpoints). Every field entry starts with
the same verb, so the list does not scan.

## Design

- `lib/features/rules/presentation/rule_action_groups.dart` owns the grouping:
  - `enum RuleActionGroup` with the dive groups (lists, dive and statistics,
    organization, water and conditions, weather, deco and dive computer, dive
    mode and rebreather, equipment, notes) and the site groups (lists,
    location, dive site, access and safety, description), declared in display
    order.
  - Exhaustive `switch` functions give every `BulkField`, `SiteRuleField`,
    `DiveCollection` and `SiteCollection` its slot: `(group, rank)`. A new
    enum value fails compilation until it is placed. Fields a rule cannot set
    (`kRuleSettableDiveFields` excludes them) map to `null`.
  - `ruleActionSections(subject)` returns the groups of one subject, each with
    its templates sorted by rank; groups without entries are left out.
- `RuleActionTemplate.pickerLabel(l)`: under a heading the field entries drop
  the "Set" verb and show the capitalised field name. Membership and append
  entries keep their full label, since each collection has an add and a
  remove entry. `label(l)` keeps the full wording for the action editor's
  title and the rule summary.
- The sheet renders a heading per group and the entries below it. Search
  matches the short label, the full label and the group name; a match on the
  group name shows the whole group, groups without a match are hidden.
- The stored rule format (`actionsJson`) is untouched.

## Decisions

| Question | Decision | Rejected | Why |
|---|---|---|---|
| Order within a group | Fixed domain order (rank per field) | Alphabetical by localised label | Pairs such as GF low / GF high and the setpoints belong together; alphabetical scatters them and differs per language. |
| Where do the equipment collections go | Group "Equipment" with exposure protection | Group "Lists" | Otherwise "Equipment" would be a heading with a single entry while "Add equipment" sits elsewhere. |
| "Set" verb | Dropped in the picker only | Dropped everywhere | The action editor title and the rule summary ("Set dive mode: CCR") still need the verb to read as an action. |
| Search on the full label | Kept, alongside the short label | Short label only | A diver who types "set swell" still finds the entry; nothing that worked before stops working. |
| Completeness guard | Exhaustive switch plus a test that every offered action sits in exactly one group | A hand-maintained list per group | The compiler catches a new enum value; the test catches a settable field mapped to `null`. |
| Capitalisation | First character upper-cased, as `label` already does for memberships | New localisation keys per field | 42 fields times 12 languages for no gain; scripts without case are unaffected. |
| Lazy list | Keep `ListView` with headings as rows | `CustomScrollView` with sticky headers | About 64 rows; a flat list stays simple and keyboard/scroll behaviour is unchanged. |
