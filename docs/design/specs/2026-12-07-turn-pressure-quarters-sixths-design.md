# Quarters and sixths as turn-pressure rules

Issue: #5498. Background: Discussion #2294.

## Intent

Cave and overhead teams often turn more conservatively than thirds: a quarter
or a sixth of the usable gas for the way in, chosen for flow, siphons,
restrictions or DPV use. The planner offers All usable, Halves, Thirds and
Custom. A quarter or a sixth is reachable only through Custom with a typed
fraction, which is awkward and does not say which rule is meant.

## Goals

- Quarters and Sixths are their own entries in the plan's Contingency turn
  rule dropdown and in the Settings planner default.
- The turn pressure is computed exactly as today: start minus usable gas times
  the fraction, floored at minimum gas (#3741).

## Non-goals

- Turn pressure per diver, or at a turn point along a route (#2164, #2294).
- Any change to the calculation.

## Storage: presets of Custom, no new stored value

`TurnPressureRule` is stored by name and read with `values.byName` in the plan
repository, the plan file codec and the diver settings repository. A new enum
value would make an older app version that receives a synced plan row, a plan
file or a settings row throw on read, and moving the sync floor for two
presets is out of proportion.

So Quarters and Sixths are stored as `TurnPressureRule.custom` with a fraction
of `0.25` and `1/6`. The rule and fraction stored are values every reader
already understands, so the sync floor does not move and no migration is
needed.

## Presentation

A presentation-level choice, `TurnRuleChoice { off, allUsable, halves,
thirds, quarters, sixths, custom }`, maps both ways:

- From storage: `custom` with a fraction within `1e-6` of `0.25` reads as
  Quarters, of `1/6` as Sixths; every other rule reads as itself.
- To storage: Quarters writes `custom` and `0.25`, Sixths `custom` and `1/6`;
  the other choices write their rule and leave the fraction alone.

Both dropdowns keep the diver's own explicit Custom choice for as long as the
widget lives: picking Custom while the fraction is a preset's, or typing 0.25
into the custom field, keeps the dropdown on Custom with the field visible.
Reopened later, the same plan reads as Quarters, which is the same rule.

Picking a preset also writes its fraction into the custom field's text, so
switching to Custom afterwards starts from that value.

## Decisions

| Question | Decision | Rejected | Why |
|---|---|---|---|
| New enum values or presets of Custom? | Presets of Custom | New enum values with a tolerant reader | Older versions in the field would still throw on read; the floor would have to move |
| How to keep Custom selectable when the fraction equals a preset? | Widget-local "Custom pinned" state | Clearing the fraction when Custom is chosen | Clearing loses the value the diver is about to edit |
| Tolerance for recognising a preset | `1e-6` | Exact equality | `1/6` round-trips through REAL and JSON |
| Sync conflict labels | Unchanged (rule shows as Custom, the fraction field beside it shows the value) | A preset-aware label | The conflict sheet compares stored fields; Custom plus 0.25 is exactly what is stored |

## Tests

- `TurnRuleChoice` mapping both ways, including tolerance and a non-preset
  custom fraction.
- Plan Contingency section: Quarters and Sixths are offered, picking one
  writes `custom` plus the fraction, a stored preset reads back as the preset,
  picking Custom after a preset keeps Custom and shows the field.
- Settings default section: the same for the default.
- Engine: a custom fraction of 0.25 gives the quarter turn pressure (exists in
  spirit; added as a regression).

## Docs

`docs/user/planning.md`: the Contingencies row lists quarters and sixths.
