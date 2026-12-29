# Fetch the weather after a dive computer download

Issue: #6272. Builds on the automatic site link (#5967) and the conditions
fetch (#4329, #5336).

## Behaviour

With **Assign dive site automatically** on, a dive computer download (or a
Garmin watch read by cable) fetches the weather in the background for each new
dive with a known place: its site's coordinates, else the dive computer's GPS
fix. The summary appears at once. Only empty fields are filled.

## Where

- `DownloadConditionsFetcher` picks the new dives of every profile that has
  the switch on and hands them to `BulkConditionsService.run`, which already
  filters to located dives with a gap and asks once per place and day.
- `ImportWizardNotifier.performImport` starts it after the site link.
  `ImportWizardState.fetchingConditions` hides the summary's "Fetch
  conditions" row until the fetch is done.

## Decisions

1. **No setting of its own.** The fetch follows the switch of the site link;
   its subtitle says so.
2. **Every new dive with a place, not only the linked ones.** A dive with a
   GPS fix but no own site near has a place too, and so has one a logbook
   rule gave a site.
3. **In the background.** Rejected: waiting for the network before the
   summary. The fetch reads through the app's container, so it goes on when
   the diver closes the wizard.
4. **The row is hidden while the fetch runs.** Offered meanwhile, it would
   start the same requests twice. What the fetch could not fill is offered
   afterwards, so offline ends with the button as before.
5. **30 seconds per request, and two stalls in a row end the run.** Nobody
   watches it, so a connection that never answers must end on its own, or the
   row would stay hidden.
6. **A dive that moved meanwhile is left alone**, whether it got another site
   or its site got other coordinates. `run` reads the dive's place again
   before it writes. This holds for every bulk fetch, not only this one.
7. **Undo keeps the weather.** The site lay at most 300 m from the measured
   position. A dive undone before its request answered stays empty, and the
   summary offers it.
8. **PRIVACY.md names the lookup.** It runs without a tap on a weather
   feature, so it is listed there with the switch that stops it.
9. **Not covered:** file imports, and a dive placed only by the phone's
   location, which is never stored on the dive.
