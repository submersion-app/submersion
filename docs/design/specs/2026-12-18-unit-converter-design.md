# Unit converter

Date: 2026-12-18. Release: v1.8.9.

## Intent

A diver regularly meets a number in the other measurement system and needs it
in their own, quickly and often with wet hands:

- at a fill station abroad, the gauge reads 3000 psi and they think in bar;
- a wreck guide says the deck is at 95 ft;
- a rental shop hands them an "AL80" or an "HP100" and they log in litres;
- a buddy quotes their gas use as 0.6 cuft/min, or as 25 psi a minute on an
  AL80, and they want to compare it with their own;
- a resort asks them to bring 14 lb of weight.

Plain pairs (psi to bar, ft to m) are on every phone already. What makes this
worth having inside Submersion is the dive-aware conversions a generic
converter gets wrong: cylinder size (a generic converter turns "80 cuft" into
2265 L, when the diver wants 11.1 L at 207 bar) and gas consumption rates
(a pressure rate means nothing without the cylinder it was measured on).

## Goals

- One screen that converts both ways, live, between the metric and imperial
  units the app already supports.
- Nine categories: Depth, Pressure, Temperature, Weight, Gas volume, Altitude,
  Distance, Cylinder, SAC / RMV.
- Cylinder and SAC / RMV answers agree with the numbers the rest of the app
  shows for the same cylinder.
- Works at phone and desktop widths, in every locale the app ships.

## Non-goals

- Units outside the app's two systems: no kPa, atm, ata, Kelvin, stone,
  fathoms, knots.
- Calculators that only look like conversions: depth to ambient pressure,
  END, MOD, gas blending. Those live in Gas Calculators.
- History, favourites, copy buttons, sharing, or writing a result into a dive,
  a cylinder or a piece of equipment.

## Anti-goals (a failure even if it works)

- A cylinder answer that disagrees with what the dive log or equipment screens
  show for the same tank.
- Treating a cylinder's rated cuft as a gas volume (80 cuft becoming 2265 L of
  "cylinder size").
- A screen that needs more than one tap to get from opening it to psi to bar,
  for a diver who used Pressure last time.

## Approaches considered

1. **One long page of cards**, a card per category, each with two linked
   fields. Nothing to pick, but nine cards is a lot of scrolling on a phone and
   the dive-aware cards need extra inputs that break the rhythm.
2. **One converter with a category row (chosen).** A scrollable row of chips
   above a single set of fields. One tap to switch, remembers the last
   category, and Cylinder and SAC / RMV can show their extra inputs only when
   selected. Same shape at phone and desktop widths.
3. **A sub-hub of tiles, like Gas Calculators**, one page per conversion.
   Consistent with an existing pattern, but two taps and a page change for a
   two-number job.

The maintainer picked approach 2.

## Decided by the maintainer

- Scope: plain pairs plus the dive-aware conversions (cylinder size and
  gas consumption rates).
- Layout: approach 2, one converter with a category row.
- SAC / RMV: all four rates linked (L/min, cuft/min, bar/min, psi/min), with a
  cylinder input because a pressure rate only converts to a volume rate
  through a cylinder.
- Cylinder size in cuft follows the rule the dive log already uses (rated
  figure for a known tank, ideal gas otherwise), not the gas model setting.
- SAC to RMV uses rated capacity divided by working pressure (the "tank
  factor" divers use by hand), so it agrees with the Cylinder category.
- The SAC / RMV cylinder can be a preset or a custom cylinder the diver
  enters.
- A cuft figure divers use as a nickname reads as that cylinder: "80" at
  3000 psi is read as the AL80 (11.1 L, rated 77.4 cuft), with a caption
  saying so. Decided after the final review; the cost is that a genuine
  80 cuft tank at 3000 psi reads 1.4% high.

## Design

### Where it lives

A new Planning hub tool, id `unit-converter`, titled "Unit converter", listed
in `planningToolsOf` (lib/features/planning/presentation/planning_tools.dart)
with the default `detailPane` presentation, so it opens in the Planning detail
pane on desktop and as a pushed page below the master-detail breakpoint. Route
`/planning/unit-converter`, registered beside `surface-interval`, `no-fly` and
`cns-otu` in app_router.dart. The feature's code goes in
`lib/features/unit_converter/` (domain for the pure conversion logic,
presentation for the page, widgets and providers).

### The screen

- A horizontally scrollable chip row of the nine categories, in the order
  listed under Goals. The selected chip uses the app's standard selected
  styling.
- Below it, the fields for the selected category. Every field is editable;
  typing in any field updates the others live. There is no Convert button and
  no swap button.
- The field in the diver's own unit (from their unit settings) carries a
  "your unit" marker so they know which number to read. Order within a pair
  is metric first, imperial second, regardless of settings, so the layout
  does not move when settings change.
- The screen reopens on the last category used, remembered on this device
  (not synced; it is a convenience, not a diver setting). First open: Pressure.
- Fields open empty, except the cylinder inputs described below, which start
  on a default cylinder.

### Plain categories

Each is a two-field pair converted with the existing `convert()` on the unit
enums in lib/core/constants/units.dart, so the arithmetic is the app's own:

| Category    | Metric | Imperial | Negative values allowed |
| ----------- | ------ | -------- | ----------------------- |
| Depth       | m      | ft       | no                      |
| Pressure    | bar    | psi      | no                      |
| Temperature | C      | F        | yes (ice diving)        |
| Weight      | kg     | lb       | no                      |
| Gas volume  | L      | cuft     | no                      |
| Altitude    | m      | ft       | yes (below-sea-level dive sites, such as the Dead Sea at about -430 m) |
| Distance    | km     | mi       | no                      |

Temperature uses the absolute conversion, not `convertDelta`.

### Cylinder

Two sides: water volume (L) plus working pressure on the metric side, rated
capacity (cuft) plus working pressure on the imperial side. Working pressure is
one shared input shown with a bar/psi pair of its own (editing either updates
the other), because both sides need the same value.

The conversion follows the rule the app already uses to show a tank's size in
cuft (`UnitFormatter._formatTankVolumeValue`), so the converter and the dive
log never disagree about the same tank:

- If the water volume and working pressure match a known preset
  (`TankPresets.matchBySpecs`), the cuft figure is that preset's published
  rated capacity (an AL80 at 3000 psi shows 77.4 cuft).
- Otherwise it is the ideal-gas figure the app falls back to:
  `water litres x working pressure bar / 28.3168`.
- The reverse direction (cuft plus working pressure to litres) inverts the same
  rule: a cuft figure and working pressure that match a preset's rated capacity
  give that preset's water volume; otherwise the ideal-gas inverse. This rule
  already exists as `tankVolumeFromInput`
  (lib/features/equipment/presentation/helpers/tank_volume_input.dart, using
  `TankPresets.matchByCapacity`); reuse it, moving it to a shared location if
  a presentation helper cannot be imported from the converter's domain layer.
- The diver's gas model setting plays no part, exactly as it plays none in the
  dive log's tank size display.
- A nickname figure: when the ideal-gas water volume of a typed cuft figure
  falls inside a rated preset's spec window (the dive log's own tolerance:
  0.2 L and 2 bar), it reads as that preset's water volume, and the caption
  says "Read as AL80, rated 77.4 cuft" with that preset's chip selected.
  The exact rating is not a nickname and shows "Matches AL80".

Quick picks above the fields offer the app's cylinder presets (the metric and
imperial choice lists the gas calculators use: Steel 10, 12, 15; AL63, AL80,
HP100, AL100, HP120). Picking one fills water volume, working pressure and
rated capacity. When the current values match a preset, its name is shown as a
caption ("Matches AL80"). Default cylinder: Steel 12 for a diver whose volume
unit is litres, AL80 for one using cuft.

### SAC / RMV

Four linked fields in two pairs, using the app's own terms:

- RMV (volume per minute): L/min and cuft/min, a straight volume conversion.
- SAC (pressure per minute): bar/min and psi/min, a straight pressure
  conversion.

The two pairs are joined through a cylinder picker ("On cylinder: AL80") with
the same presets and default as the Cylinder category, plus a Custom choice
that shows water volume (L) and working pressure (bar/psi pair) fields for a
cylinder outside the presets (a twin 12, a 7 L). Typing in any of the four
rate fields updates the other three. Changing the cylinder keeps whichever
rate field was last typed in fixed and recomputes the rest.

The bridge between the pairs is the cylinder's gas per unit of pressure:

    litres per bar = (cylinder size in cuft by the Cylinder rule
                      x 28.3168) / working pressure in bar
    RMV (L/min)    = SAC (bar/min) x litres per bar

For a preset with a published rating this is rated capacity over working
pressure (AL80: 77.4 cuft x 28.3168 / 206.843 bar = 10.6 L per bar). For a
cylinder with no rating, the Cylinder rule's ideal-gas fallback makes it the
water volume (12 L per bar for a Steel 12). Either way the SAC / RMV
category and the Cylinder category agree about the same cylinder.

This is deliberately not the dive log's per-dive conversion: a dive turns
pressure into volume from its own start and end pressures and gas mix under
the diver's gas model, and a converter has none of those. The gas model
setting plays no part here.

Worked check: 25 psi/min on an AL80 is 1.724 bar/min, which is 18.3 L/min or
0.64 cuft/min (0.645 sits on the rounding boundary; the app's
constants put it a hair below).

*Builder's call (made in design):* the SAC / RMV cylinder, including a custom
one, is its own state, not shared with the Cylinder category.

### Input handling

- Decimal keyboard. Accept the locale's decimal separator and also `.`.
- An empty field clears the fields it drives.
- Input that does not parse, or a negative value where the table says no,
  shows an inline error under that field and leaves the other fields as they
  were until the input is valid again.
- Only fields other than the one being typed in are rewritten, so the caret
  never jumps.
- Results are rounded the way the rest of the app displays each unit (through
  the existing formatting helpers rather than new rounding rules).

### Accessibility and localisation

- Each field has a semantics label naming its unit in words.
- Every new string goes into all 12 ARB locales, translated, following the
  feature-grouped ARB layout.
- Chip row and fields remain usable at large text sizes.

### Range of use

Check at both ends: phone width and desktop detail pane; a long locale (German)
in the chip row; large values (6000 m altitude, 300 bar, 50 L twinset water
volume) and tiny ones (0.4 cuft/min RMV).

## Testing

- Domain unit tests for every category, both directions, including round trips
  and the negative-value rules.
- Cylinder: every preset converts to its published rated cuft and back to its
  water volume; a non-preset cylinder uses the ideal-gas rule; results match
  `UnitFormatter.formatTankVolume` for the same input.
- SAC / RMV: the bridge uses rated capacity over working pressure for every
  rated preset, water volume for unrated ones and for custom cylinders, and
  matches the worked check above (25 psi/min on an AL80 is 18.3 L/min).
- A custom cylinder in SAC / RMV follows the same Cylinder rule: one whose
  values match a preset gets that preset's rating, any other the ideal-gas
  fallback.
- Widget tests: live update in both directions, inline error on invalid
  input, the remembered category, the cylinder quick picks, and layout at phone
  and desktop widths.

## Left to the builder

- Icon and colour of the Planning tile, and its position in the tools list.
- Exact storage key and mechanism for the remembered category (device-local).
- Decimal places per field where the existing helpers do not already decide.
- Whether the working pressure input in Cylinder sits above or between the two
  sides.

## Addendum: tile-grid redesign (approved 2026-12-18)

The first build read as plain Material form fields, and its scrolling chip
row hid most categories past the edge of a phone. The maintainer judged it
boring and hard to read, and chose a tile grid with large value cards over a
category hub list or a dropdown picker. Conversion rules, input handling and
error behaviour stay exactly as above; only the look and the category picker
change.

### Category grid

- A 3x3 grid of tiles replaces the chip row: an icon above the full category
  name, all nine visible at once. The selected tile takes the accent tint.
- The grid sits inside the 560 px reading width at every size, so desktop
  shows the same 3x3 grid as a phone.

### Value cards

- Each unit is a card holding a large editable number, with its unit as a
  small label above it. The card in the diver's unit is tinted and labelled
  "your unit" (the existing marker, moved into the card).
- Both cards of a pair stay editable, as before, so the swap arrow goes.
- Errors show under the card that holds the unreadable text, as before.

### Common values (plain pairs only)

A row of chips under the pair; tapping one fills that value into the card of
the diver's unit and converts it. Values, diver unit first:

| Category | Metric | Imperial |
| --- | --- | --- |
| Depth | 5, 18, 30, 40 m | 15, 60, 100, 130 ft |
| Pressure | 50, 200, 232, 300 bar | 725, 3000, 3442, 4351 psi |
| Temperature | 4, 10, 20, 28 C | 39, 50, 68, 82 F |
| Weight | 2, 4, 6, 8 kg | 4, 10, 14, 20 lbs |
| Gas volume | 1000, 2000, 2400, 3000 L | 40, 63, 80, 100 cuft |
| Altitude | 300, 700, 1000, 2000 m | 1000, 2300, 3000, 6000 ft |
| Distance | 1, 5, 10, 50 km | 1, 3, 5, 25 mi |

### Cylinder

Preset chips on top; water volume and rated capacity as the large pair of
cards, with the Matches / Read as caption under them; working pressure as a
smaller pair of cards below.

### SAC / RMV

RMV and SAC as large pairs. The cylinder chips fold into one
"Measured on AL80" row with a Change action that opens a sheet listing the
presets and Custom. Choosing Custom shows the custom fields inline, as before.

### Testing

Existing behaviour tests keep passing against the new widgets (finders may
change). New tests: every category tile is visible without scrolling at phone
width, tapping a tile selects it, a common-value chip fills the diver's card
and converts, the cylinder sheet picks a preset, and the layout holds at 2x
text in German at phone width.
