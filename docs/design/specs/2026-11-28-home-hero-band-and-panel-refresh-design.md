# Home hero band and panel refresh: Design

**Date:** 2026-11-28
**Status:** Approved; hero band revised 2026-11-28 and 2026-11-29 (see Revision)
**Issue:** to be opened before the PR ("Home refresh: hero band, panel colour
and density")
**Feature area:** `lib/features/dashboard/`, `lib/features/settings/`,
`lib/core/theme/` (read only)

## Revision (2026-11-28, during implementation)

After seeing the two-row collapsing band, the maintainer asked for a shorter
band like the original banner, without the "Good morning" greeting, and
chose a single row that stays pinned whole (option A over two short rows
that fold). This replaces the band described under "The hero band":

- One row on the ocean, 72 points inside from tablet width up and 80 on a
  phone (plus the 12 point margin), grown with text scale up to 1.6x.
- From 800 points: + menu, the status lights (scrolling), the quiet totals
  (dives, hours, sites, countries), the diver switcher showing the avatar
  and the diver's full name (ellipsized past 200 points), the logo.
- On a phone: a column with a compact totals line ("412 dives · 386 h")
  over the + menu and the lights' short form; the avatar; the logo.
- The switcher sits just left of the logo at every width (the maintainer's
  follow-up after the PR opened).

Second revision, also after the PR opened (the maintainer chose option B of
three mockups, then asked for the + to go):

- The band's row leads with the totals on the left; the switcher and the
  logo close it. The band holds no + menu and no lights.
- The status lights sit in their own row under the band, on the page
  colour, pinned with it: every light from tablet width up, the short form
  on a phone. The row is left out while the lights load, or when every
  light is hidden and none is a safety warning.
- Quick Actions returns as the original card, on in every preset at the
  top right: closing the first row of content under the key numbers on a
  desktop (`homePlaceQuickActions`). Saved layouts get it once, placed the
  same way, so a saved preset still matches its preset; saving any layout
  afterwards records that (`homeQuickActionsPlaced`), so a diver who hides
  it keeps it hidden. An old Home's hidden Quick Actions card does not hide
  it on a fresh install.
- No greeting and no last-dive line; the "Last dive" status light already
  says how long ago the last dive was.
- The band is pinned at a fixed height and never collapses, so the
  collapse, the fade and the "ocean stops when collapsed" behaviour are
  gone. The ocean animates while Home is open, as the original banner did.

Third revision (2026-11-29): the maintainer asked for the legacy header
exactly as it was before this redesign, and chose to pin it rather than
let it scroll away as main's Banner style did:

- Home shows main's welcome banner (`HeroHeader`) unchanged: the greeting
  and name, the totals, the diver avatar at the left end and the logo at
  the right. The one-row band, the totals-first row and the name pill are
  gone. The only change: the greeting and the phone totals stop at two
  lines, since a pinned banner with a very long name at text scale 2 would
  otherwise fill a phone's screen.
- The banner and the lights row sit above the scroll view, so both stay
  put while the panels scroll. The demo mode card heads the scrolling part
  under them.
- The lights row has no padding of its own: the lights' 44-point hit areas
  give the gap under the banner, and the grid's top inset drops to 2 points
  when the row shows, so the gap above the first panel matches.
- Quick Actions stays a card at the top right, with no + menu, and there
  is still one header (no compact choice in Settings).
- The desktop banner's empty stretch holds global search (the maintainer
  chose it over a last dive and next trip line or more career stats): from
  a 960 point banner row, so it shows at the 1280 point startup window with
  the sidebar extended (a row of about 1035), a pill between the greeting
  (its own width, up to 320 points) and the stats (their own width, up to
  420), taking all the room they leave, labelled "Search dives, sites, buddies,
  gear" with the Cmd/Ctrl+K hint on desktop platforms; narrower, a
  44 point search icon beside the logo. It opens the search page as the
  shortcut does, caret in the field. Its 30% black fill keeps the white
  label at 5.18:1 on the light ocean's brightest stop. Phones have no
  search in the banner.

## Why

The maintainer is not a fan of Home as it stands after v1.8.5's technical
dashboard (#4824, PR #4826) and the header choice that followed (#5003, PR
#5010):

- The top of Home reads as a slim toolbar. It should be bigger and feel like
  the original ocean welcome banner. The banner came back in #5010 only as an
  opt-in setting, Compact stays the default, and even in Banner mode a thin
  row of lights under it still reads as a bar.
- The panels are sparse and uninteresting: low on colour, low on polish, and
  low on information. Every panel is the same flat gray box with a small
  gray all-caps title, and many answer one question in a large box (Key
  numbers tiles with one number each, Gas mix with two bars in a 180 pt box,
  empty states with one gray sentence in a 260 pt box).

Success: Home opens on a hero, not a toolbar, and each panel is worth
reading at a glance, in colour, in every theme preset, light and dark.

## Goals

- One header for every diver: a tall **hero band** on the original ocean,
  holding the greeting, the career totals, the diver avatar, the logo, the +
  quick actions menu and the status lights. No slim bar is left.
- On scroll, the band **collapses into a teal bar** that keeps the + menu,
  the status lights and the avatar, so the safety lights never leave the
  screen.
- The Compact/Banner **header setting is removed**.
- Every panel gets the refreshed **frame**: an accent icon beside the title,
  the title in sentence case, the headline numbers in the accent, charts in
  that accent, and a slight lift off the page.
- Panels gain **more facts in the same boxes** (the list under Panel
  content).
- **Empty states** become a short invitation with an action, not one gray
  sentence in a large box.

## Non-goals

- No change to the grid's row heights, width classes, packing or presets.
  The density work fills the boxes; it does not resize them.
- No change to which panels exist, which presets show them, or the status
  light rules and order.
- No new Home panels. (Open issues #4994 and #4995 ask for new panels and are
  separate work. #3644, "one calm underwater scene", is a different
  direction and is not taken up here.)
- Nothing new syncs. No schema change.

## Anti-goals

- A safety light (overdue gear, expired insurance, a closed or conflicting
  flight window) hidden or hard to see at any scroll position, or blending
  into the ocean.
- A trend, comparison or "best" shown when the data cannot support it, for
  example "+0% this year" for a diver with 5 dives.
- Numbers that ignore the active diver's unit settings, or that break the
  layout at 15,000 dives or with a long diver name on a 320 pt phone.
- Text below WCAG contrast on the ocean or on any accent in any theme.
- An animated ocean producing frames while collapsed or off screen.

## Constraints

- Panels keep fixed row heights (`homeRowHeight`: 96, 180, 260, 392 pt,
  grown with text scale up to 1.6x). New content must fit, or clip cleanly
  with `HomePanelFit.clip`, at text scale 1 and 2.
- Five theme presets (Submersion, Deep, Tropical, Minimalist, Console), each
  light and dark.
- Strings in all 11 locales.
- Every control keeps a 44 by 44 hit area.
- Each panel remains one semantics node reading as its title and headline
  value; any new number shown in a chart is also in that value.
- Files stay under 800 lines; `home_header_bar.dart` (452) and
  `key_numbers_panel.dart` (578) should not grow past that.

## Approaches

For the header (decided with the maintainer, with mockups):

1. **Banner by default:** flip #5010's default to Banner. Smallest change,
   but the thin lights row under the banner still reads as a bar. Rejected.
2. **One tall hero band holding everything (chosen).** The + menu and lights
   move onto the ocean as chips. One header for everyone.
3. **A taller, tinted compact bar.** Keeps the toolbar shape, no greeting or
   totals. Rejected as not hero enough.

For scrolling (decided with the maintainer, with mockups):

1. **The band collapses into a teal bar (chosen).** The greeting row folds
   away, the lights row stays on the ocean. One object that shrinks.
2. **The band scrolls away and a plain strip pins** (today's Banner mode).
   The lights change look between states and the slim bar returns. Rejected.

For panel density (decided with the maintainer, with mockups):

1. **More facts, same boxes (chosen).** Each panel gains a second layer:
   counts, a trend, a best.
2. **Same facts, smaller boxes.** Less dead space, nothing more to learn.
   Rejected.

For delivery: three PRs (header, frame, density) were recommended for
reviewability; the maintainer chose **one PR** for the whole refresh.

## Decisions

Decided with the maintainer:

| Decision | Choice |
| --- | --- |
| Header shape | One tall hero band on the ocean, holding everything |
| Scroll behaviour | Band collapses into a teal bar keeping the + menu, lights and avatar |
| Panel colour | Accent icon, sentence-case title, accented numbers and charts, slight lift |
| Panel density | More facts in the same boxes (list below accepted as proposed) |
| Delivery | One PR |
| Accent contrast | Accent only where 3:1 is enough: icons, large headline numbers, chart marks. Small text stays in the normal text colours. No palette change |

Calls made by the author, for the maintainer to check:

| Call | Reason |
| --- | --- |
| The Compact/Banner setting is removed: `HomeHeaderStyle`, the two `AppSettings` fields and setters, the Header section in Settings > Home, and its strings. Stored values are left in SharedPreferences and ignored | One header leaves nothing to choose. Leaving the keys costs nothing and needs no migration |
| The band keeps the original fixed ocean (`OceanBackground`) in every theme preset | As the banner was before #4826; the hero is the app's identity, not a themed surface |
| Each panel's accent comes from `FeatureAccentColors`, by the area the panel opens (table below) | Colour then means the same thing on Home as in the nav rail and Settings. All five presets share one light and one dark palette, so contrast is checked once per brightness (see Accent contrast) |
| The band is a custom `SliverPersistentHeaderDelegate` (pinned, `minExtent` = the lights row, `maxExtent` = the full band), not a `SliverAppBar` | Matches today's `HomeBannerRowDelegate`; `SliverAppBar` brings toolbar and back-button behaviour Home does not want |
| The band lives inside the scroll view, so pull to refresh starts below it once collapsed; at the top it pulls from under the band as Banner mode does today | Same as Banner mode today |
| Demo mode's card stays at the top of the scroll view, above the band | #4436: demo mode's way out heads the page |
| A shared rule decides when a trend or comparison is shown (thresholds below) | One rule, not one per panel, so 5-dive and 15,000-dive logs behave the same everywhere |
| Chart colours: a panel's accent, except where a colour already means something (gas colours from `GasColors`, gear service severity tones) | Keeps established meanings |

## The hero band

### Expanded

A rounded ocean band (20 pt radius, 12 pt margin, as the original banner)
in two rows:

- **Top row:** the diver avatar (`hero_diver_avatar.dart`, opens
  `showDiverSwitcherSheet`, shown with any number of profiles), the greeting
  ("Good morning / afternoon / evening, <first name>") with a second line
  "Last dive <n> days ago at <site>" (or the existing no-dives line), the
  career totals, and the app icon at the trailing end (opens About
  Submersion).
  - From 800 pt (`ResponsiveBreakpoints.isDesktop`, as the original): the
    quiet stats (dives, hours, sites, countries) sit between the greeting
    and the logo.
  - Below 800 pt: the totals go on the greeting's second line ("248 dives ·
    207 h"), and the last-dive line is dropped if it does not fit.
- **Bottom row:** the + quick actions menu (`HomeQuickActionsMenu`) as a
  white circular button, then the status lights as chips on the ocean.
  - From tablet width: the full scrolling list (`homeWideLights`).
  - On a phone: the short form (`homePhoneLightChips`): amber and red lights
    named, the rest counted, "All clear" when nothing needs attention.
  - The retry chip shows when the lights fail to load.

Chip colours on the ocean: amber and red lights keep their warning and alert
fills; neutral and OK lights use a pale teal fill with dark teal text. All
text meets 4.5:1 on its fill.

Heights (at text scale 1, grown with text scale as panel rows are): about
130 pt expanded on desktop and tablet; on a phone whatever the two rows
need, about 120 pt.

### Collapsed

As the diver scrolls, the top row fades and folds away (opacity and height
driven by `shrinkOffset`), leaving the bottom row on the ocean with square
top corners and rounded bottom corners. In the collapsed bar the avatar
moves to the trailing end (small, 32 pt, still opening the switcher) so the
diver can switch without scrolling up. The collapsed bar is at least 48 pt
tall for 44 pt hit areas.

The ocean stops animating once the band is fully collapsed (the trigger
`PauseWhenScrolledAway` uses becomes "collapsed").

### Removed

`HomeHeaderBar` (the compact bar), `HomeStatusStrip` (the phone strip under
it) and `HomeBannerRow` and its delegate are no longer built. Pieces they
share with the band (`HomeQuickActionsMenu`, the light builders, the retry
light) move to wherever the band needs them; dead code goes.

## The panel frame

`HomePanel` changes for every panel:

- **Title:** sentence case (no `toUpperCase`), `titleSmall` weight 500, in
  `onSurface`, with a 16 pt accent icon before it. `HomePanel` gains
  required `icon` and `accent` parameters (or a single panel identity the
  frame resolves to both).
- **Headline numbers** inside a panel use the accent colour when they are
  large text (at least 18 pt, or 14 pt bold, at text scale 1); smaller
  numbers and every fact line stay in `onSurface` or `onSurfaceVariant`.
- **Surface:** `surfaceContainerLow` fill with a hairline `outlineVariant`
  border, or a soft elevation, whichever reads as "lifted" in all five
  presets at 1.09:1 or better against the page (the reason the current fill
  is `surfaceContainer` is in its comment). Radius 12 pt.
- **Trailing text** (e.g. "Last 12 months") stays muted.

### Accent contrast

Decided with the maintainer after the builder check. All five presets share
`FeatureAccentColors.light` and `.dark`, and on a light panel fill several
accents sit between 3:1 and 4.5:1 (dives and species 4.1, sites 3.7,
equipment 3.4, transfer 3.1). So the accent goes only where WCAG asks for
3:1: icons, large headline numbers and chart marks. Small text never takes
the accent. `lib/core/theme/` stays read only: the nav rail, Settings and
every other screen keep their colours. A test checks each accent Home uses
against the panel fill at 3:1 in light and dark, so a later palette change
that drops one below fails here.

### Accent per panel

| Panel | Accent key | Icon (indicative) |
| --- | --- | --- |
| Key numbers tiles | `dives` (Dives, Last dive, Time under), `insights` (Avg SAC/RMV, Avg depth, Deepest this year), `species` (Species), `trips` (Next trip) | per tile |
| Recent outings, Recent dives, Latest profile, Latest vs average | `dives` | scuba mask, list, chart line, scale |
| Dives per month, Activity calendar, SAC trend, Depth mix, Gas mix, Dive types | `insights` | bar chart, calendar, trend, layers, gas bottle, tag |
| Gear service, Coming due | `equipment` | wrench, calendar due |
| Next trip | `trips` | plane |
| Top sites, Recent sites map | `sites` | map pin, map |
| Top buddies | `buddies` | users |
| Species seen | `species` | fish |
| Photo ribbon | `media` | photo |
| On this day | `dives` | history |
| Courses, Pre-dive, Waiting for download | `courses`, `planning`, `transfer` | school, checklist, download |
| Quick actions | `dashboard` | bolt |

The builder picks the exact icons from the app's existing icon set.

### Empty states

`HomePanelAsync`'s one muted line becomes a compact invitation: an icon in
the accent, one line of text, and where there is something to do, a tonal
button ("Add gear", "Log a dive", "Plan a trip"). It is centred in the
panel. Panels whose emptiness has no action (a chart with too little data)
show the icon and line only. With an empty log, every dive-driven panel
shows the icon and line only, so the first-dive panel keeps the only
action and "Log a dive" is not repeated down the page. Wording follows the app's existing empty-state
strings where they exist.

## Panel content

Additions, accepted by the maintainer as proposed. Every number follows the
active diver's units and the existing formatters.

- **Key numbers** (author's call after the builder check: the tiles
  already carry more than the screenshots showed, so most stay as they are)
  - Dives, Time under, Avg SAC/RMV: unchanged content. Dives already has its
    12-month sparkline and "+N this year"; Avg SAC/RMV already compares its
    last 10 dives with the 10 before and has a sparkline. Their averaging
    windows do not change.
  - Last dive: the dive's max depth and runtime added to the site and date
    line, where the tile's width allows (dropped first when it does not).
  - Every tile: new frame and accent.
- **Gas mix, Dive types:** a ring chart beside the rows; each row shows its
  dive count beside its share; one line on how the top segment's share
  moved over the last 12 months against the 12 before ("Nitrox up 9 points
  in the last 12 months"). The shared `_SharesPanel` carries this.
- **Depth mix** (author's call): keeps its own chart, every band in depth
  order with its depth palette. Each band gains its dive count, and a header
  line names the band with the most dives. No ring, no top-three cut, no
  change line.
- **Dives per month:** a header line with the 12-month total and the busiest
  month ("31 in the last 12 months · busiest Jul, 6").
- **Latest vs average:** already labels each bar "value vs average"; it
  gains an average marker at the bar's midpoint so the comparison reads
  without the text.
- **Top sites, Top buddies:** each row adds its dive count and the date last
  dived there or together.
- **SAC trend:** the average of its window (the last 30 dives with a
  value) above the chart, and the change from the first 15 of those dives
  to the last 15.
- **Activity calendar** (author's call): the header line gives days dived in
  the window and how many of its months had a dive ("41 days · 9 of 12
  months"). No streak: a day streak reads 0 for almost every diver outside a
  trip.
- **Recent dives, Recent outings, Latest profile, Gear service, Coming due,
  Next trip, Species seen, conditional panels:** new frame and accent; no
  content change beyond the empty states.

### When a trend or comparison shows

One shared helper decides, used by every panel above:

- Periods are rolling: "the last 12 months" against the 12 before, counted
  back from today, never calendar years (so January does not empty every
  comparison). A change in share is in percentage points.
- A change between two periods needs at least 5 dives in each period
  compared.
- A sparkline needs at least 3 months with dives in the 12-month window.
- A "busiest month" needs at least 2 months with dives.
- Where the rule says no, the line is left out, not replaced with "n/a" or
  "+0%".

## Settings

Settings > Home loses its Header section. `home_appearance_page.dart` keeps
the layout picker and panel list.

## Strings

- New: the band's last-dive line, any new empty-state invitations and
  buttons, the new fact lines (deepest/longest, average length, change this
  year, busiest month, last dived, days dived and streak) and their
  semantics. All 11 locales.
- Removed: the Header setting's strings (title, option names, descriptions)
  and any banner-row-only strings, if nothing else uses them.
- The panel titles are already localized; only their casing changes.

## User docs

The `docs/user/` pages for Dashboard, Settings and Customize display are
updated: the hero band and its collapse replace the two header styles, and
the Header setting is gone.

## Testing

- **Hero band:** greeting by hour and name fallback; last-dive line; quiet
  stats from 800 pt and the totals line below; avatar opens the switcher
  with one profile; logo opens About; + menu opens its actions; every light
  shows, safety lights included even when hidden; phone short form; retry
  chip on error.
- **Collapse:** after scrolling, the lights row and avatar remain on screen
  and the greeting does not; the + menu and a safety light are tappable when
  collapsed; the ocean stops animating when fully collapsed; pull to
  refresh still reloads everything.
- **Removal:** no compact bar, phone strip or banner row is built at any
  width; the settings page has no Header section; a stored header value has
  no effect.
- **Frame:** every panel shows its icon and sentence-case title; the
  semantics label is unchanged in shape (title, headline).
- **Content:** each new fact with real values; each threshold on both sides
  (4 and 5 dives, 2 and 3 months); unit conversion for depth, time and
  gas consumption; counts at 15,000 dives fit.
- **Layout:** no overflow at phone (320 pt and 390 pt) and desktop widths,
  at text scale 1 and 2, for a 5-dive log and a 15,000-dive log; band and
  panels in all five presets, light and dark (goldens where the repo uses
  them for Home).
- **Contrast:** chip text on the ocean and accent numbers on panel fills
  meet their ratios in every preset (the repo has `contrast_ratio.dart`).

## Left to the builder

- Exact paddings, font sizes, ring and sparkline dimensions, and the band's
  expanded heights, within the shapes above.
- The fade and fold curve as the band collapses.
- Whether `HomePanel` takes an icon and accent or a panel identity it
  resolves.
- Which providers gain the new facts and how (new providers or extended
  ones), keeping queries off the main isolate as the existing ones do.
- File layout; new widgets in their own files.
- Exact icons, from the app's existing set.
