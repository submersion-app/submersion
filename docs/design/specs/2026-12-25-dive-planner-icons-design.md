# Dive planner icons (#6157)

The dive plan sets the icon, and every place in the app that leads to a plan
uses it. The calendar and route glyphs used before stand for a date and for a
route, not for a plan.

| Meaning | Drawing | Constant |
|---|---|---|
| Open the dive planner, or start a new plan | Plan sheet with a dive profile, a calculator in front | `divePlanner` |
| All saved plans | Plan sheets stacked with an offset | `divePlans` |
| The Planning section | Plan sheet alone | `divePlan`, `divePlanOutlined` when not selected |
| One dive plan: in the lists and in the global search | Plan sheet alone | `divePlan` |

The drawings are in `scripts/artwork/equipment_glyphs.py`, the constants in
`lib/core/icons/submersion_icons.dart`.

## Left as they are

- Calendar icons on invoices, trips (also "Plan a dive") and currency rules:
  those are about a date.
- `Icons.route` on GPS tracks, underwater routes and mission legs: those are
  about a route.
