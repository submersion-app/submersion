# Connections: task-first controls

Date: 2026-12-05. Release: v1.8.8.

## Intent

A diver opened Connections to explore it and could not make sense of the
controls. The View tab is one column of thirteen controls in the order the
features shipped: the mode switch, Color by, six drawing settings (Layout,
Labels, Node size, Lines, Hide unconnected, Spacing), and only then the
controls that decide what is on the map (search and hops in Around mode,
presets and the custom map editor in Whole map mode). On a phone the sheet
opens at 22% height, so a newcomer sees the mode switch and Color by and
nothing that says what the map is or how to see another one. Several labels
are jargon ("Around one entity", "Hops", "Kinds", "Links"). The app bar adds
an icon-only view menu whose icon changes with the view, and an icon that
appears only in Around mode and does what the mode switch does.

The redesign makes the first thing in the panel answer "what is this map
showing me, and what can I pick instead?", and puts the drawing settings one
tap away instead of in the way.

## Goals

- The View tab reads top to bottom in the order a diver decides things: what
  to show first, how it looks second, the summary last.
- Every section says in one line what it is for.
- Plain labels in place of graph jargon, in every shipped language.
- The app bar's controls say what they are.

## Non-goals

- No change to what any control does, to the data, to the providers'
  semantics, to saved maps, deep links, the Filter tab, the Details tab, the
  canvas overlays (insight strip, timeline, hidden-nodes chip) or the table
  views.
- No guided first-run screen (approach C was not chosen).
- No new controls beyond the section headers, hints and the Appearance
  disclosure.

## Anti-goals

- Removing a capability. Every control in today's View tab is still reachable.
- Hiding the colour key for Groups or Recency on desktop, where the panel is
  the only place it appears.
- Breaking stored state: the view JSON, the display JSON and saved maps
  written by older builds must still load.

## Approaches considered

- **A. One task-first panel (chosen).** Reorder the View tab into "What to
  show" (always open) and "Appearance" (collapsed), reword the labels, add
  one-line hints. Least structural change; keeps three tabs.
- **B. A separate Style tab.** Map, Style, Filter, Details. A cleaner split,
  but four tabs on a phone sheet, and a newcomer still has to guess which tab
  to open.
- **C. A guided start on top of A.** Three large entry choices on the canvas
  before anything is picked. Kindest on a first visit, but more to build and
  seen once.

Eric chose A, and chose to tidy the app bar as part of it.

## Design

### View tab, top to bottom

1. **What to show** (section heading, always visible).
   - Mode switch: **Everything** / **Around one** (today "Whole map" /
     "Around one entity"; the enum values stay `map` / `around`). Everything
     is now the first segment (today Around is first), matching the page's
     starting mode and the approved mockup.
   - One-line hint under the switch, per mode:
     - Everything: "Ready-made maps of how your buddies, sites, trips and gear
       connect."
     - Around one: "Centre the map on one buddy, site, trip or anything else."
   - **Everything mode:**
     - The preset and saved-map card grid as today, without the "Presets"
       label (the heading and hint cover it).
     - Under the grid, one line describing the selected preset, from a new
       per-preset description string (nine). Nothing is shown for a saved
       map, an edited preset or a custom map.
     - The custom map editor's expansion title becomes **Build your own**
       (today "Custom map"). Inside it: "Kinds" becomes **Show**, "Links"
       becomes **Connect**, and the slider label becomes "Only where they
       share at least {count} dives" (plural forms as today). Save as map is
       unchanged. The canvas caption for a custom map keeps saying "Custom
       map", so the editor title needs its own string.
   - **Around one mode:**
     - The search field first, as today.
     - "Centred on" and the centre's name, as today.
     - "Hops" becomes **Reach**, with segments **Direct** / **2 steps** /
       **3 steps** (values 1, 2, 3 unchanged).
     - "Show" and the kind chips with counts, as today.
2. **Appearance** (a disclosure row, collapsed by default, Graph view only).
   - Collapsed, it shows the title and a one-line subtitle naming what is
     inside: "Color, layout, labels, lines".
   - Expanded, it holds, in this order: Color by (with its key), then the
     drawing settings exactly as today (Layout, Labels, Node size, Lines,
     Hide unconnected, Spacing).
   - In the Pairs, Entities and Matrix views the whole section, and the key
     below, is hidden: no table view reads the highlight mode, so Color by
     would change nothing there (today it is shown and does nothing). It
     stays reachable from the Graph view.
   - The info button that today sits on the "Display" title moves to the
     Appearance row. The info sheet's hops term reads "Reach" (label and body
     reworded to match).
   - Open or closed is remembered on this device, alongside the other display
     settings (a new `appearanceOpen` field in `ConnectionsDisplay`'s JSON,
     default false; JSON without it loads as closed).
   - When Appearance is closed and Color by is Groups or Recency, the colour
     key shows directly under the Appearance row, outside the disclosure, so
     the map's colours are always explained.
3. **Summary**, unchanged, after a divider, as today.

### Phone sheet height

- The sheet opens at 38% of the body (today 22%), so the heading, the mode
  switch, its hint and the first row of map cards show without dragging.
- On a short phone 38% is not enough (a 640 px phone needs about 50%), so
  the sheet opens at 38% or, when that is too short, as tall as it takes to
  show the first row of map cards, never past 50%. Eric chose this after
  the final review measured the gap.
- Snap sizes become 22%, the opening size and 50%; the minimum (12%) and
  maximum (85%) are unchanged. A diver who wants the larger map drags down
  to 22%.
- Selecting a node still raises the sheet to 50% when it is lower.
- The graph still fits into the space above the sheet; check it at both
  common phone heights with the sheet at 38%.
- Desktop is unaffected (side panel).

Eric chose 38% over keeping 22%.

### App bar

- The view menu becomes a labelled button showing the current view's icon,
  its name ("Graph", "Pairs", "Entities", "Matrix") and a drop-down arrow. The
  menu's items are unchanged.
- The "Show whole web" icon (Around mode with a centre) is removed; the
  Everything segment does the same. Whatever that button did beyond the mode
  change (it also clears the selection) the mode switch must now do too, or
  stale-selection handling must already cover it.
- Share and Relayout are unchanged.

### Strings

- Reworded in place (key kept, value changed in every locale):
  `connections_mode_around`, `connections_mode_map`,
  `connections_around_hops`, `connections_editor_kinds`,
  `connections_editor_links`, `connections_editor_minShared`.
- New: the What to show heading, the two mode hints, nine preset
  descriptions, the Build your own title, the Appearance title and its
  subtitle, the three Reach segment labels.
- Removed when no longer used: `connections_tooltip_showWholeWeb`,
  `connections_presets_title`, `connections_display_title` (if Appearance
  takes a new key).
- Every new or changed string is translated into all twelve shipped
  languages (ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh), following the
  existing Connections terminology in each.

## Constraints

- Both phone (draggable sheet) and desktop (340 px side panel) layouts.
- The labelled view button must fit the app bar at 360 px width in every
  language; the page title gives way (ellipsis) before the button does.
- UI colours, type and spacing come from the APIs in
  `docs/developer/ui-conventions.md`.
- Files stay under the 800-line guard; new widgets go in their own files under
  `lib/features/connections/presentation/panel/`.

## Left to the builder

- Widget structure for the sections and the disclosure (ExpansionTile or a
  custom row), as long as the open state is driven by `ConnectionsDisplay`.
- Exact wording of the nine preset descriptions, in the plain voice of the
  existing hints.
- Test layout: widget tests for section order in both modes, the Appearance
  disclosure and its persistence, the key outside the disclosure, the
  labelled view button and the removed icon; a JSON round-trip test for
  `appearanceOpen`, including JSON without it.
