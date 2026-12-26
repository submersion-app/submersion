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
   2. The phone's location while downloading, only for the download's
      newest dive, only when it ended at most 3 hours before the fix was
      taken (and not more than 30 minutes after it, which allows for a
      computer clock running ahead), and only when the fix is at least as
      accurate as the matching distance.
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
   page. A Garmin watch read by cable is a download too, although its dives
   come through the file import.

## Flow

1. When the download starts and the active profile has both switches on, on
   Android and iOS only, the phone starts a position stream. The switches are
   read once the diver's saved settings have loaded. It keeps the most accurate fix, stops once a
   fix is within 10 m, when the wizard closes, or after 10 minutes. Once the
   download ends, the phone may leave the site: a fix at least as accurate as
   the matching distance ends the capture at once, and with none so far the
   first such fix does. A download tried again in the same wizard forgets
   the earlier fix and looks for a new one, since the diver may have moved in
   between. A fix older than 30 seconds as it arrives, or one
   whose accuracy the phone does not give, is passed over. While a surface
   track is recording, the phone's position is also asked for once: the app
   has one position stream, and the recording's reports only when the phone
   moves.
2. After the import has written the dives, stamped surface tracks and run the
   logbook rules, each new dive without a site gets a position by the rules
   above and is linked to the nearest own site within the matching distance.
   Each profile that got dives goes by its own settings: both switches and
   the distance. One whose settings cannot be read is left for the review.
   The writes run in their own change-log scope, so the change history names
   them. Each write checks, in its own transaction, that the dive still has
   no site: one that a sync or an edit gave it meanwhile stays.
3. A new dive that got a phone position but no own site within reach keeps
   that position for this session only, so the summary's **Match sites**
   review can suggest catalogue sites around it. Dives that went to another
   profile get the offer in that profile's row under **By profile**; the
   review then matches that profile's sites with its sensitivity, and a site
   added there becomes one of its own.
4. The summary shows how many dives were linked, to which sites and how far,
   with **Undo**. Undo reverts the link's change-log operation, which also
   takes back what the site brought along (water type, entry and exit
   methods, dive types), for the dives that still point at the chosen site.
   A dive the diver gave another site since keeps it, and so does any other
   value changed since. Dives the log left linked are then unlinked. A dive
   placed by the phone keeps that position for the summary's review. The
   position is kept before anything is unlinked, so an Undo that fails part
   way, or one the diver does not wait for, does not lose it.

## Settings (Settings > Data > Advanced > Import options)

- **Assign dive site automatically**, on by default
  (`diver_settings.auto_assign_site_on_download`).
- **Use phone location**, on by default, shown on Android and iOS only
  (`diver_settings.use_phone_location_for_site`). A download asks for the
  location permission when it is missing, unless the diver declined it for a
  download on this device before.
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
   writes as one operation under their own label, which the history page
   can revert later. Rejected: a per-dive flag with source and distance,
   which would need a schema change on `dives`, sync and a place to show it,
   for little use once the diver has seen the summary.
5. **Asking for the permission.** The first download on a device asks through
   the operating system's own prompt. A refusal is recorded in the device's
   preferences, and later downloads then only check the permission. A yes is
   not recorded: one given for a single use ("Allow Once", "Only this time")
   reads as never given once it has lapsed, and the next download asks again.
   The prompt comes as the download starts, after the scan's Bluetooth prompt:
   Android drops a request made while another is waiting for its answer.
   Android reports a declined permission as askable again, so asking at
   every download would meet a diver who said no with the prompt each time.
   A diver who changes their mind grants it in the system settings.
   Rejected: an extra explanation dialog before the first download, one
   more step in a flow that runs at the water's edge; asking from the
   settings switch, which is on by default and so would never be touched.
   Android has a second prompt: with Google's Location Accuracy off, Play
   Services show a dialog that asks for it each time a position is requested,
   and give none when it is declined. That too is recorded on the device. The
   phone's own receiver is then read without Play Services, at once and at
   every later download, which needs no dialog.
6. **Which dives take part.** New dives only (imported as new, kept
   standalone after a refused merge, or a filled planned dive without a
   site). Dives merged into an existing dive are left alone: that dive was
   already in the log and its site is the diver's business. A download sent
   to another profile matches against that profile's sites, by that profile's
   settings. Only the phone's position capture follows the active profile:
   it starts with the download, before it is settled where the dives go.
   A profile that has the phone switched off still gets no link from it.
7. **When it runs.** After the logbook rules, so a rule that sets a site wins
   and the assignment fills only what is still empty. Rejected: before the
   rules, where a rule would overwrite the automatic link anyway.
8. **Separation margin.** Ignored for the automatic link, as the issue asks:
   the diver downloading at the site stands next to the nearest one.
9. **Waiting for a fix after the download.** The import does not wait. The
   stream has been running since the download started, through the connection
   and the transfer, which takes long enough for a fix in most cases. While
   the diver reviews the dives it still takes the first usable fix when there
   is none, but no longer a more accurate one: that may be from the car park,
   or from the next site. A fix that is not good enough by then gives no
   automatic link, and the dive falls back to the review page. Rejected:
   holding the summary up to 30 seconds, which would make every download
   slower for divers at home.
10. **Desktop and web.** No phone capture: a desktop position comes from
    Wi-Fi at best, and the web has no download.
11. **Which dive the phone stands for.** Only the newest dive of the
    download, by its end, counting every downloaded dive: when the newest
    was merged into a logged dive or left out, the phone stands for none. Nor
   does it when a computer that sends its oldest dives first (the Shearwater
   Petrel) was cut off, since the newest dive is then one it did not send, or
    when a downloaded dive came without its time, since it then carries the
    moment of the download and which dive is the newest cannot be told. A
    day with two dives at two sites, downloaded at the second, would
    otherwise link both to the second site. Older dives
    without computer GPS go to the review. Rejected: every dive inside the
    3-hour window.
12. **Undo.** Reverting the link's change-log operation, because linking
    through `DiveRepository.setSite` also snaps water type, entry and exit
    methods and dive types from the site, which a plain unlink leaves on
    the dive. The plain unlink stays for what the revert leaves linked,
    since logging never blocks a write and the entry can be short or empty.
    Rejected: a site-only write for the
    automatic link, which would make it behave differently from choosing
    the same site by hand.
13. **A new dive whose site has no coordinates** (a placeholder from a
    logbook rule) is not relinked, but a phone position is kept for it, so
    the review can locate its site.
14. **A Garmin watch read by cable.** It shares the file import's wizard, in
    which the diver can also pick files, before or after reading the watch. So
    the link goes by what was read, not by how the wizard was opened: the
    import state holds the dive files the watch offered, and the result says
    whether the import was of those (`fromDeviceDownload`). FIT files the
    diver picks keep the review, also when they were copied from a watch.
    Only the watch's own GPS counts, since it is read on a desktop. That
    import goes on when the wizard is closed, and the link then runs too;
    without a summary, its Undo is in the change log.
