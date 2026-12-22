# Home "Latest profile" panel draws the dive page's chart

Date: 2026-12-05
Release: v1.8.8

## Intent

The Home "Latest profile" panel is a bare filled depth line with a one-line
summary in its header: no axes, no scale and no markers. It tells the diver
little about the dive. The diver wants it drawn the way the dive details page
draws the profile, with axes, gas switches, stops, NDL and photo markers.

## Goals

- The panel draws the newest dive with the same chart widget the dive details
  page uses, so the two can never disagree about the same dive.
- It shows, with axes: depth, NDL on the right axis, the deco stop band and
  ceiling, safety stops and the dive's other events, gas switch markers and
  photo markers.
- Tapping anywhere on it still opens the dive.

## Non-goals

- Zooming, scrubbing, tooltips or tapping a marker on Home. The full chart is
  one tap away.
- A legend or curve toggles on Home.

## Anti-goals

- Toggling a curve on Home changing the dive details chart, or the other way
  round.
- Home loading any dive but the newest, or loading it before the panel nears
  the screen (the grid builds panels lazily today and keeps doing so).

## Approaches

| Approach | Trade-off |
| --- | --- |
| **Chosen:** embed `DiveProfileChartHost` in a compact, read-only mode | Same inputs as the dive page by construction. Home runs the newest dive's full analysis instead of a 120-point line, which the dive page then reuses on tap. |
| Bare `DiveProfileChart` with a hand-picked set of inputs | Fewer providers, but a second hand-copied wiring, the drift the host exists to prevent. |
| Add axes and markers to `HomeSparkline` | Cheapest, but does not look like the dive page. |

This reverses one decision of the Home technical dashboard
(`2026-11-20-home-technical-dashboard-design.md`): "The latest profile is a
static chart of about 120 points, not the interactive one". The diver chose
the real chart knowing it costs the analysis.

## Design

- **Which curves:** a fixed Home set, scoped to the panel the way the
  planner's logged-dive chart scopes its own (`loggedDiveChartOverrides`): a
  `ProviderScope` overriding `profileLegendProvider` with a subclass whose
  `build()` starts from `super.build()` and sets depth, NDL as the right-axis
  metric, deco stops, ceiling, events (computed events by the dive page's own
  rule), gas switch markers and photo markers on, and every other curve off.
  The max-depth and pressure-threshold pins are off. The dive page's own
  toggles are untouched.
- **Compact mode:** a new `compact` flag on `DiveProfileChartHost`, passed to
  `DiveProfileChart`, hides the legend row and zoom controls and draws no
  safety findings lane. The panel wraps the chart in `IgnorePointer`, so a tap
  reaches the panel and opens `/dives/<id>`.
- **Size:** the panel moves from medium (180) to tall (260) height. Panels
  that share its row grow with it (in the Balanced preset on desktop, Recent
  dives; in Logbook, Latest dive vs average).
- **Header:** keeps its summary (depth, runtime, water temperature, site).
- **Data:** the panel reads the newest dive hydrated through `diveProvider`,
  as today. The 120-point downsampling in `homeLatestProfileProvider` goes;
  the provider returns the dive only.
- **States:** loading, error and "No profile data for this dive" stay as
  today.

## Left to the builder

- Exact name of the compact flag and of the Home legend subclass.
- Whether the right axis falls back to nothing on a dive with no NDL (the
  chart's own behaviour when its metric has no data).
