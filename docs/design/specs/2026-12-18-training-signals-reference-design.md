# Training: hand signals and dive flags reference

Date: 2026-12-18. Release: v1.8.9.

## Intent

A diver opens Training a few days before a trip to refresh the hand signals
they learned on their course and have not used in a while, and to check which
dive flag means what before boat diving somewhere new. They read it calmly, at
home or on the boat, not underwater. Success is a diver who can scan the
signals in a minute, recognise each hand shape at a glance, and arrive at the
briefing already remembering them.

Hand signals are not fully standardised. The core set (OK, problem, up, down,
stop, low on air, out of air) is taught almost identically by the major
agencies, but numbers, gas-pressure signals and some local habits differ, which
is why dive briefings go over signals. The screen says so.

## Goals

- A third Training tab, **Signals**, beside Certifications and Courses.
- Original drawn illustrations of each hand signal, in one consistent line
  style that works in light and dark themes.
- Each entry shows its drawing, its name, one line on how to make it and one
  line on what it means.
- The surface signals a boat crew watches for, the light signals used on
  night dives, and the diver-down and Alpha flags with where each is used.
- Every string translated into all 12 app languages.

## Non-goals

- No technical, cave, marine-life, numbers or gas-pressure signals. They vary
  by agency and region and would triple the translation work.
- No editing, custom signals, favourites, search or quiz.
- Nothing stored in the database and nothing synced. The content ships with
  the app.
- No detail page or tap-to-enlarge in this version.

## Anti-goals

- Copying, tracing or closely imitating any training agency's artwork. The
  drawings are original and ship under the app's own licence.
- Presenting the drawings as the one correct form. The briefing note must be
  visible without scrolling.
- Anything a diver could mistake for in-water guidance on a dive computer
  screen; this is reading material.

## Approaches considered

**Where it lives.**

1. A third tab of Training's `SectionTabsHost` (chosen). The host already
   takes any number of tabs, so Signals gets its own address, the phone swipe
   between tabs and kept scroll position with no change to the host. Training
   is where a diver already looks for training material. Cost: three tabs, one
   of them read-only.
2. A button in the Training header opening a separate page. Leaves the tabs
   alone but is easy to miss and works unlike anything else in Training.
3. A new nav entry. Rejected as far more weight than about 25 entries need.

**How the drawings are made.**

1. SVG asset files drawn with `jovial_svg`, which the app already uses for
   country flags (chosen). Line colour follows the theme; each drawing can be
   viewed and corrected on its own; an illustrator can replace the art later
   without code changes.
2. One Dart `CustomPainter` per signal. No asset files, but every hand becomes
   a block of coordinates in code, harder to review and impossible for an
   illustrator to replace.

**How entries are shown** (chosen in the conversation from mockups): words
only and photos were rejected in favour of drawings; list rows were rejected in
favour of a card grid, because recognising the hand shape is the point of a
refresher.

## Design

### Navigation

- `TrainingTab` gains a third value, `signals('/signals', 'signals')`, after
  `courses`. Its address is `/signals`, route name `signals`, built through
  `trainingHostPage` like the other two tabs, so the host stays mounted across
  switches.
- `TrainingPage.labels` gains a third label, "Signals" (new string). The tab's
  body is the new `SignalsReferencePage`.
- `/training` still redirects to Certifications.
- A new `signals` accent in `FeatureAccentColors` (light and dark), a hue that
  stays distinct from `certifications` (amber) and `courses` (indigo) and
  meets the same contrast bar the file's comments describe.

### The screen

- Read-only: no add button, no selection, no count under the title (the
  header's subtitle is null).
- Top of the body: a short note, "Signals vary between agencies and regions.
  Agree on them with your buddy at the briefing."
- Then the groups, in teaching order, each under a section heading:

| Group | Entries |
| --- | --- |
| Basics | OK, Problem, Up (end the dive), Down, Stop, Slow down, Level off |
| Air | Low on air, Out of air, Share air, Check your gas |
| Buddy and direction | Stay together, Follow me, Look, Turn around |
| Problems | Ear problem, Cramp, Cold, Dizzy |
| Surface | OK (one hand on head), OK (both arms in a ring over the head), Distress (arm waving side to side) |
| Light signals | OK (slow circle), Attention (slow side to side), Emergency (rapid side to side) |
| Flags | Diver-down flag, Alpha flag |

- Each group is a grid of cards: drawing on top, then name, then the "how"
  line, then the "means" line. Two columns at phone width, more as the width
  grows (a maximum card width around 220 logical pixels). Cards in a row
  share a height and grow with their text, so large text sizes and long
  translations wrap rather than clip.
- Light-signal cards: the "how" line describes the beam movement; the
  Emergency card adds that the light is turned away once the buddy looks, so
  it does not blind them. (Builder's call, recorded here.) A still drawing
  cannot show speed, so Attention is drawn with a single slow double-headed
  arrow and Emergency with a repeated zigzag arrow, and its "how" line leads
  with "rapidly". Both keep side to side, the motion most sources share.
- Flag cards: the "means" line carries where the flag is used, with a closing
  "Check local rules":
  - Diver-down flag (red with a white diagonal stripe): marks where divers are
    in the water; used, and required by many US states, in North America and
    parts of the Caribbean.
  - Alpha flag (International Code of Signals flag A, white and blue
    swallowtail): flown by a boat with divers down, meaning keep well clear at
    slow speed; the international standard.
- Desktop: the same scrolling grid fills the content area under the Training
  header with its tab switch; there is no master-detail split.

### Drawings

- One SVG per entry under `assets/signals/`, named by entry id
  (`ok.svg`, `low_on_air.svg`, `alpha_flag.svg`, ...), registered in
  `pubspec.yaml`.
- Hand signals and light signals: line art, a single stroke colour of
  `currentColor`, round caps and joins, one common viewBox and stroke width so
  every drawing reads as one set. Motion (rocking, circling, side to side) is
  shown with a small curved arrow in the same line style.
- Rendered with `jovial_svg`, with `currentColor` set to the theme's
  on-surface colour so the drawings follow light and dark mode.
- Flags: their real colours (fixed, not themed), with a thin outline so the
  white parts hold their edge on a light card.
- The drawings are original work, made for Submersion, authored by hand as
  SVG. They are final art in this release, not placeholders.
- Approval gate (decided by the maintainer): before the screen is built, every
  drawing goes to the maintainer as one contact sheet, rendered in light and
  dark, and is corrected until approved. The screen is built around the
  approved set.

### Which form of each signal

(Builder's call, recorded here.) Where agencies teach more than one form of a
signal (share air, check your gas, stop, look, stay together, level off,
dizzy, cold, cramp), the drawing and the "how" line show the form in the
RSTC common set that PADI, SSI and most recreational agencies teach. The
briefing note covers the rest.

### Content model

- A constant catalogue in Dart: an ordered list of groups, each with ordered
  entries; an entry has an id (also its asset name) and its localized name,
  how and means strings looked up through `context.l10n`.
- New ARB keys follow the existing `feature_area_item` convention, for example
  `signals_ok_name`, `signals_ok_how`, `signals_ok_means`, plus group headings,
  the tab label and the briefing note. All 12 locales get real translations.

### Accessibility

- Each card is one semantics node reading name, how and means; the drawing
  itself is excluded from semantics.
- Section headings are marked as headers.
- Layout checked at the largest text scale the app supports, at phone and
  desktop widths.

## Constraints

- UI colours, type, spacing and radii come from the APIs in
  `docs/developer/ui-conventions.md`, never literals (the flag artwork is the
  one exception, being fixed-colour artwork).
- Files stay within the repository's size guards (800 lines at most).
- The phone header's tab switch takes three labels. (Builder's call, recorded
  here.) The switch's `TabBar` is already scrollable, so where three labels
  do not fit (long translations at large text scales) it scrolls rather than
  overflowing; that is accepted. No tab-only short labels and no change to
  the shared `nav_certifications` and `nav_courses` strings. A widget test
  checks the three labels fit on one row at 390 logical pixels and the
  default text scale in English.
- The Training header's per-tab icon (`FeatureAppBarTitle`) and the nav
  entry's matched paths gain `signals` and `/signals`, so the Training nav item
  stays highlighted on the new tab.

## Left to the builder

- The exact SVG geometry of each drawing, within the style rules above.
- The accent colour value for `signals`.
- Widget structure of the grid, provided rows share a height and grow with
  text.
- Test structure, provided it covers: every catalogue entry has an asset that
  exists and parses and has all three strings in every locale; `/signals`
  selects the Signals tab and the switch shows three labels; the screen
  renders every group, the briefing note, and survives the largest text
  scale at phone width.
