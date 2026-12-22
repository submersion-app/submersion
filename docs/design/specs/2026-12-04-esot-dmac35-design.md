# ESOT (DMAC 35) beside OTU: design

Issue: #5254 (Refs #5215, PR #5241). Release: v1.8.8.

## Intent

Submersion holds pulmonary oxygen exposure to OTU and the REPEX limits
(Hamilton 1988, wired in by PR #5241). REPEX is expert opinion, and OTU
predicts pulmonary oxygen toxicity poorly for exposures under about five
hours, which covers almost every dive. The current professional guidance,
DMAC 35 Rev. 1 (Diving Medical Advisory Committee, February 2025),
recommends ESOT (Equivalent Surface Oxygen Time, Risberg et al.) and its own
limits instead.

This feature computes ESOT for every dive, carries it over the day and the
run of diving days as DMAC 35 prescribes, and shows it against the DMAC 35
limits next to OTU. OTU and REPEX stay exactly as they are: dive computers
record and export OTU, and divers compare against it.

No dive computer or mainstream logbook shows ESOT yet (Shearwater, Suunto,
Garmin and Subsurface all report OTU and CNS).

## Goals

- ESOT for each dive with a profile, from the same samples and gases as OTU.
- The ESOT dose carried since the last 12 h rest at the end of each dive (and now, on the CNS/OTU page),
  with DMAC 35's recovery between exposures.
- The run of diving days, judged against DMAC 35 Table 2.
- ESOT shown with its own limit bars beside OTU's on every surface where OTU
  has limits today, and an ESOT warning in the planner beside the OTU one.

## Non-goals

- No change to OTU, REPEX, CNS or their colours and warnings.
- No setting to choose between OTU and ESOT (considered and not chosen).
- No database column, migration or sync change: ESOT is computed from the
  cached profile analysis.
- No ESOT in exports (UDDF, CSV), statistics or the dive list.
- No ESOT for dives without a profile (as for OTU).

## Anti-goals

- ESOT must never change an OTU number, bar or warning. A regression in any
  REPEX test is a failure even if ESOT works.
- The card must not imply DMAC 35 covers recreational rebreather diving.
- No silent rounding that makes a dose over a limit read as under it.

## Decisions (made with the maintainer)

1. **Placement: side by side (option A).** ESOT gets its own section with its
   own bars and colours beside OTU's, on every surface where OTU shows limits.
   Neither measure drives the other's colours.
2. **Rebreather dives count, with a note.** CCR and SCR dives add ESOT and
   count toward the limits like any other dive. When the carried dose or the run
   includes a rebreather dive, the ESOT section shows a one-line note that
   DMAC 35's limits were not written for recreational rebreather diving.
3. **Build: a parallel pipeline (approach 1).** ESOT gets its own calculator,
   entities and issue beside OTU's; OTU's code is not refactored into a shared
   abstraction.

## Approaches considered

| Approach | Trade-off | Outcome |
| --- | --- | --- |
| 1. Parallel ESOT pipeline beside OTU's | Some repeated code shape; OTU code untouched; each model readable against its own source | **Chosen** |
| 2. One pulmonary-model interface both implement | REPEX and DMAC share almost no rules (calendar-day sum vs decaying 24 h dose; run total vs highest-day rule), so the interface is mostly escape hatches; refactors month-old OTU code | Rejected |
| 3. Store ESOT per dive in the database | Schema version, sync serialization and backfill for nothing: analysis is already cached | Rejected |

## The rules (DMAC 35 Rev. 1)

Quoted section numbers are the document's.

### Dose (Section 2.3, Appendix II Eq. 3 and 4)

`ESOT = t × pO2^2.285`, t in minutes, pO2 in atm, summed over segments.
One ESOT is one minute of 100 % oxygen at the surface. There is no pO2
threshold: every segment of the dive counts, air included (DMAC Table 1
gives an air dive to 27 msw for 60 min as 33 ESOT).

Implementation calls (mine):

- pO2 is the same ppO2 the OTU integration already uses for each sample
  interval (bar). The bar/atm difference (1.3 %) is ignored, as DMAC itself
  does in its worked examples (pO2 = depth in msw / 10 + 1).
- Integrate per sample interval exactly as `ProfileAnalysisService` does for
  OTU (`_calculateOcGasAwareMetrics`, `_calculateOtuCurve`), with the same
  interval averaging, and in `O2ToxicityCalculator` for the paths that use
  it.
- **Gauge dives** (no gas known): no ESOT, as they get no OTU. They follow
  the CNS precedent instead of the no-profile rule: the carried dose becomes a
  minimum, shown as "at least" while such a dive is inside the dose, and the
  dive counts as a diving day (its gas is unknown, so it is not air-only).
- Keep an `esotCurve` (cumulative ESOT per sample) beside `otuCurve`, for the
  profile cursor and for splitting a dive at a window edge.

### Recovery and the carried dose (Section 3, Appendix I, Appendix II Eq. 5)

`ESOT_rec = ESOT_i × e^(−r · s^texp · t)`, r = 0.439, s = 0.906, t the
normoxic interval in hours, texp the total hyperoxic exposure time in hours
so far in the chain (for the third dive, the first two dives' exposure time
added). A surface interval of 12 h or more zeroes the dose.

Definitions (mine, following the text):

- **Chain:** consecutive dives of one diver whose surface intervals are all
  under 12 h. A gap of 12 h or more starts a new chain.
- **Exposure time of a dive:** its runtime (entry to exit), in hours.
- **Dose at the end of a dive:** walk the chain oldest first with
  `acc = 0, texp = 0`; for each dive, `acc = acc × e^(−r · s^texp · gapHours)`
  (gap from the previous dive's exit), then `acc += dive.esot`,
  `texp += dive.exposureHours`.
- **Dose now** (CNS/OTU page): the last dive's end dose decayed to now with
  the chain's texp; zero once 12 h have passed.
- **Dose at a point in the dive** (profile cursor): the carried dose at entry
  plus `esotCurve` at that sample.

**Short nights chain days together (maintainer's decision).** The chain is
taken literally: any surface interval under 12 h links the dives on either
side, across midnight and across days, and both the dose and texp keep
growing. On a liveaboard with nights under 12 h the dose climbs over the trip
(about 164, 215, 280, 365, 477, 623, 809 over seven days of five 55 min EAN32
dives at pO2 1.28), and the diver meets the limits mid-trip. That is DMAC's
"minimum 12 h inter-day (overnight) normoxic interval" made visible, not a
bug. Because the dose is no longer bounded to 24 h, the bar is labelled
"Since 12 h rest" rather than "Last 24 h" (my wording).

**Lookback (my call).** The chain walk goes back until it finds a surface
interval of 12 h or more, at most 30 days. A chain with no such interval in
30 days keeps what it found and marks the dose as a minimum ("at least"),
like a gauge dive.

The dose is not a calendar-day sum (unlike OTU's Daily row).

### Diving days and the run (Section 3 Table 2, Appendix III Table 5)

| Highest daily dose in the run | Diving days allowed | Then |
| --- | --- | --- |
| up to 450 | 7 | two days off |
| 451 to 500 | 5 | two days off |
| 501 to 660 | 1 | 48 h off |
| over 660 | over the single-exposure limit | |
| more than 7 days | to be assessed by a diving medical advisor | |

"A multi-day exposure should be followed with two recovery days" without
diving or with air diving only, and "air in-water decompression dives can
even be done on the two days off diving".

Definitions (mine):

- **Calendar days** in the wall-clock-as-UTC dive-time frame, as
  `divingDayRun` already uses. A dive marks every day from entry to exit; a
  surfacing exactly at midnight ends on the day before (`lastDayOfDive`).
- **Counted diving day:** a calendar day marked by at least one dive that is
  not air-only. A dive is **air-only** when it is open circuit and every gas
  it breathed has an O2 fraction of at most 21 %. A dive with no gas recorded
  is treated as air, as the rest of the app does. Air-only dives still add
  ESOT to the carried dose; they only do not count as diving days.
- **Run:** counted diving days in which no two consecutive calendar days are
  both uncounted. Two consecutive uncounted days end it. A single rest day
  neither ends the run nor counts as a diving day.
- **Daily dose of a counted day:** the highest dose reached at the end of any
  dive marking that day.
- **Lookback:** far enough to count 8 diving days with single rest days
  between them: 15 calendar days plus the one-day lookback for a dive that
  began the evening before. A run of more than 7 counted days shows "7+" and
  the advisor message rather than a count.

What the bars measure:

- **Since 12 h rest bar:** dose against the cap for the day's place in the
  run: 660 on day 1, 500 on days 2 to 5, 450 on days 6 and 7, and 450 past
  day 7 too (the lowest the table goes; my call).
- **Past day 7 (maintainer's decision):** days still count literally, every
  non-air day included. The Diving days row reads "7+ days: see a diving
  medical advisor", full and amber (not red, not error colour), and the
  planner gives an info note (`PlanIssueSeverity.info`), not a warning. A run
  that is over its allowed days for a dose reason (a 480 day on day 6, a 600
  day on day 2) stays red with a warning; only "longer than the table" is
  amber.
- **Diving days bar:** counted days in the run against the days allowed by the
  run's highest daily dose so far (7, 5 or 1; 0 when a day was over 660, which
  reads as over). The label reads "Diving days: 3 of 5". A run whose count
  exceeds what its highest day allows reads over 100 % even when today's dose
  is low; that is DMAC's rule (one 600-ESOT day makes any second day too many).

### Scope (Sections 1 and 3)

DMAC writes for surface-oriented occupational diving, calls the principles
"equally applicable" to recreational diving, puts "dives planned by technical
recreational divers ... using rebreathers with high FiO2 or fixed pO2" out of
scope, and excludes saturation and HBO treatment. Per decision 2, rebreather
dives count with a note. The info sheet states the scope in a sentence.

## What changes, by layer

Names are proposals; the builder may rename to fit the codebase.

### core/deco

- `EsotCalculator` beside `OtuCalculator`: `esotForSegment(ppO2, seconds)`.
- `O2ToxicityCalculator`: accumulate `esot` and the `esotCurve` beside OTU.
- `O2Exposure`: `esot` (this dive), `esotStart` (carried dose at entry),
  `esotExposureHoursStart` (the texp the carry was built with, so the dose can
  decay after this dive) and whether the carry is a minimum (gauge dive), in
  `copyWith` and `props`.
- `EsotDose` (new): chain carry and decay (`decay(dose, texpHours, gap)`),
  constants r, s, 12 h reset, the single-exposure limit 660.
- `EsotRun` (new, beside `OtuRun`): counted days, highest daily dose, whether
  a rebreather dive is in it, `dayCap` by place in the run, `allowedDays` by
  highest dose, `beyondGuidance` past 7 days, and `copyWith`.

### dive_log

- `ProfileAnalysis`: `esotCurve`; `ProfileAnalysisService` fills it beside
  `otuCurve`.
- Providers: the carried dose at a dive's entry (`_computeResidualEsot`,
  lookback by chain, like `_computeResidualCns`), and an `esotRunProvider`
  (like `otuRunProvider`) built from a new `esotDivingDayRun` in
  `domain/services`. `DiveTimes` (or the query it comes from) needs the dive
  mode and whether the dive is air-only; add the narrowest projection that
  gives them.
- `OtuLimitProgressRow` becomes unit-agnostic (a unit label parameter), or a
  sibling `EsotLimitProgressRow` shares its colour function. Colours keep the
  same 50 / 80 / 100 % steps.
- `O2ToxicityCard`: an ESOT section under the OTU section: "This dive" value,
  "Since 12 h rest" bar, "Diving days" bar, the rebreather note when it applies.
- The compact profile panel: the same two ESOT bars, with the cursor overlay
  from `esotCurve` as OTU does.
- `o2_toxicity_info`: an ESOT paragraph (what it is, DMAC 35 Rev. 1, Table 2
  in short, the 12 h reset, scope).

### safety

- `CnsOtuSnapshot` and `CnsOtuLiveService`: the dose now and the run.
- `CnsOtuPage`: the ESOT rows in the totals card (or a sibling card).

### planner and dive_planner

- `DivePlan` / plan state: start fields beside the OTU ones: carried dose,
  chain exposure hours, run counted days, run highest dose, whether today is
  already counted, rebreather-in-run.
- `PlanEngine`: accumulate ESOT per step (`esotSteps`) like `otuSteps`.
- `esotIssue` beside `otuIssue`: new `PlanIssueType.esotHigh`, severity
  warning (same as OTU). It fires on whichever the dive reaches first: the carried
  dose over the day's cap, or the run over its allowed days; onset runtime via
  `runtimeReaching` as OTU does. A run past 7 days gives an info note
  (`PlanIssueSeverity.info`) with the advisor message, not a warning.
- `PlanSeriesCalculator` and follow providers: carry the dose (with decay) and
  the run across planned dives in a series and from logged history, as they
  do for OTU.
- `dive_plan_state_mapper`, `plan_result.dart`: the new fields.

### agent_access

- `plan_result_document`: `esot_total`, the carried dose, the day cap and the
  run (days, allowed) beside the OTU fields.

### l10n and docs

- New strings in `app_en.arb` and the other locales, following the repo's
  translation practice.
- `docs/user/glossary.md`: an ESOT entry. `docs/user/planning.md`: the ESOT
  warning.

## Edge cases

- **Dive without a profile:** adds no ESOT (as OTU leaves it out), but it
  stays a dive in the chain: its runtime is exposure time (added to texp, so
  recovery after it is slower) and its exit starts the next surface interval.
  It marks its calendar days, and the run counts it as a diving day unless it
  is air-only.
- **Undived plans:** excluded from logged history the way
  `withoutUndivedPlans` excludes them for OTU.
- **Midnight crossings and DST:** reuse `divingDayRun`'s day marking and the
  wall-clock-as-UTC frame; tests must pass under `TZ=Australia/Sydney` (CI).
- **First day over 660:** dose bar over, Diving days 1 of 0 over.
- **Long runs:** 7+ counted days show the amber advisor message, never a
  number.
- **Range of divers:** a diver with 5 dives and one with 15,000 (lookback is
  bounded by the 15-day run window and the 30-day chain cap); a 6 m air reef dive (a few ESOT, green) and a
  deep trimix dive with long oxygen stops (hundreds of ESOT).

## Verification

Unit tests from DMAC's own numbers:

- Table 3 k values (pO2 1.4 gives 2.16 per minute; 2.2 gives 6.06) and cells
  (1.4 atm, 120 min: 259).
- Appendix I SurDO2 example: 37 + 122 + 182 = 341 within rounding.
- Appendix III examples: 267 and 441.
- Recovery: 346 ESOT after a 160 min exposure decays over 5 h to
  `346 × e^(−0.439 × 0.906^(160/60) × 5)` (about 64; DMAC's chart reading with
  the conservative 3 h line gives about 69).
- Three-dive chain uses the summed texp; a 12 h interval resets.
- Run rules: 450 for 7 days fits, 8th day is beyond guidance; a 480 day caps
  at 5; a 600 day caps at 1; one rest day keeps the run, two end it; air-only
  days do not count.

Widget tests: the card and compact panel show the ESOT section; the
rebreather note appears only when a rebreather dive is in the dose or run; no
OTU test changes. Planner tests: `esotIssue` onset and the series carry.

Screenshots: the dive detail card, the profile panel, the CNS/OTU page, the
planner warning; light and dark; phone and desktop; a short reef dive and a
multi-day trimix run.

## Left to the builder

- Exact file split, provider names and whether the progress row is
  generalised or duplicated.
- String wording beyond the labels above, and the info sheet's prose.
- Whether the ESOT section on the CNS/OTU page is in the existing totals card
  or its own card.
