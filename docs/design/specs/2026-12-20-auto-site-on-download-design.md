# Assign the nearest own dive site on a dive computer download

Issue: #5967.

## Intent

Many divers download their dive computer right at the dive site. Today the
import summary offers a **Match sites** review, which preselects a clear match
but still needs a tap per import, and it only knows a dive's position when the
dive computer recorded one (or a photo or a recorded surface track placed it).

This change links each new downloaded dive to the diver's nearest **own** site
without asking, when the site is close enough, and uses the phone's location
as a second position source for divers whose computer has no GPS.

## Rules

1. **Position, by priority**
   1. The dive computer's GPS: the exit fix, else the entry fix. A fix of
      0/0 or outside the valid range is ignored.
   2. The phone's location while downloading, only for a dive that ended at
      most 3 hours before the fix was taken (and not more than 30 minutes
      after it, which allows for a computer clock running ahead), and only
      when the fix is at least as accurate as the matching distance.
2. **Nearest wins.** Every own site with coordinates within the matching
   distance is a candidate; the nearest is linked. The runner-up separation
   rule of the review page does not apply.
3. **Matching distance** is the inner radius of the existing sensitivity:
   Strict 100 m, Balanced 150 m, Relaxed 300 m. The outer radius and the
   separation margin keep serving the review page.
4. **Own sites only.** Catalogue sites are never linked automatically; they
   stay suggestions on the review page.
5. **Never overwrite.** A dive that already has a site (a filled planned dive,
   a logbook rule) is left alone.
6. **Dive computer downloads only.** File and cloud imports keep the review
   page.

## Flow

1. When the download wizard opens and both switches are on, on Android and
   iOS only, the phone starts a position stream. It keeps the most accurate
   fix, stops once a fix is within 10 m, when the wizard closes, or after
   10 minutes.
2. After the import has written the dives, stamped surface tracks and run the
   logbook rules, each new dive without a site gets a position by the rules
   above and is linked to the nearest own site within the matching distance.
   The writes run in their own change-log scope, so the change history names
   them.
3. A new dive that got a phone position but no own site within reach keeps
   that position for this session only, so the summary's **Match sites**
   review can suggest catalogue sites around it.
4. The summary shows how many dives were linked, to which sites and how far,
   with **Undo**. Undo unlinks only dives that still point at the site the
   assignment chose.

## Settings (Settings > Data > Advanced > Import options)

- **Assign dive site automatically**, on by default
  (`diver_settings.auto_assign_site_on_download`).
- **Use phone location**, on by default, shown on Android and iOS only
  (`diver_settings.use_phone_location_for_site`). The operating system asks
  for the location permission the first time a download needs it.
- **Auto site matching** keeps Strict/Balanced/Relaxed and now shows each
  level's matching distance in the diver's distance unit. The default for a
  new diver becomes **Strict**.

## Decisions

Each records the question, the choice, the rejected alternative and why.

1. **Is the phone position written to the dive?** No. It is kept in memory
   for the session. A fix taken at download time is not a measurement of the
   dive: a diver who downloads at the hotel within the time window would get
   the hotel's position stored as the dive's entry or exit for good.
   Rejected: stamping it as the dive's exit position, as surface tracks do.
   A track is matched to the dive by time; a download-time fix is not.
2. **Is the last known position used when no live fix arrives?** No.
   `LocationService.getCurrentLocation` falls back to it, but it carries no
   age and can be days old. The capture reads a position stream whose fixes
   carry their own timestamp and accuracy. Rejected: reusing
   `getCurrentLocation`.
3. **Existing divers' sensitivity.** The stored value is left as it is. A
   stored `balanced` cannot be told apart from a deliberate choice, so moving
   everyone to Strict would override divers who picked Balanced. Only the
   `AppSettings` default changes, which every new settings row is written
   from. The column's SQL default stays `balanced`, so an upgraded database
   and a fresh one keep the same schema, and so does the sync default, which
   only fills a value a payload lacks (every peer since v76 sends one).
   Rejected: a migration rewriting `balanced` to `strict`.
4. **Marking the dive as auto-assigned.** No new dive column. The summary's
   Undo covers the moment of the import, and the change history records the
   writes under their own label. Rejected: a per-dive flag with source and
   distance, which would need a schema change on `dives`, sync and a place to
   show it, for little use once the diver has seen the summary.
5. **Explaining the permission before asking.** The operating system's own
   prompt is used; the setting's description says what the location is for.
   Rejected: an extra dialog before the first download, one more step in a
   flow that runs at the water's edge.
6. **Which dives take part.** New dives only (imported as new, kept
   standalone after a refused merge, or a filled planned dive without a
   site). Dives merged into an existing dive are left alone: that dive was
   already in the log and its site is the diver's business. A download sent
   to another profile matches against that profile's sites.
7. **When it runs.** After the logbook rules, so a rule that sets a site wins
   and the assignment fills only what is still empty. Rejected: before the
   rules, where a rule would overwrite the automatic link anyway.
8. **Separation margin.** Ignored for the automatic link, as the issue asks:
   the diver downloading at the site stands next to the nearest one.
9. **Waiting for a fix after the download.** The import does not wait. The
   stream has been running since the wizard opened, through the connection
   and the download, which takes long enough for a fix in most cases. A fix
   that is not good enough by then gives no automatic link, and the dive
   falls back to the review page. Rejected: holding the summary up to 30
   seconds, which would make every download slower for divers at home.
10. **Desktop and web.** No phone capture: a desktop position comes from
    Wi-Fi at best, and the web has no download.
