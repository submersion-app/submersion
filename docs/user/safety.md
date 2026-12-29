# Safety

Submersion's safety suite is four independent tools that pick up where the dive
itself leaves off:

| Tool | Answers |
|------|---------|
| **[Post-dive safety review](#post-dive-safety-review)** | What happened on that profile that is worth noticing? |
| **[Flying after diving](#flying-after-diving)** | When is it safe to get on a plane? |
| **[Emergency card](#emergency-card)** | Who do I call, right now, with no signal? |
| **[Near-miss log](#near-miss-log)** | What almost went wrong, and what would help next time? |

They share one design rule: observe, don't scold. Findings are worded
neutrally, drawn in the same colours as the rest of the app rather than alarm
red, and every one of them can be dismissed. Nothing here grades you, and
nothing is sent anywhere.

> [!WARNING]
> **None of this is medical or decompression advice.** The review describes a
> dive you have already done, and the no-fly countdown reproduces published
> guideline intervals, not a physiological model of your body. Your dive
> computer, your training, and a diving physician outrank all of it.

---

## Post-Dive Safety Review

When a dive has a recorded depth profile, Submersion replays it through the same
Bühlmann engine used elsewhere in the app and notes anything the rules flag. The
result is a short, quiet list on the dive, not a score.

### What it looks at

| Rule | Flags | Severity |
|------|-------|----------|
| **Rapid ascents** | An ascent faster than 9 m/min, over a rise of at least 3 m | Caution, or significant above 12 m/min |
| **Missed or shortened deco stops** | Shallower than the required ceiling while under a decompression obligation | Significant |
| **Omitted safety stops** | The recommended stop skipped or cut short on a no-deco dive deeper than 10 m | Caution deeper than 25 m, otherwise informational |
| **Sawtooth profiles** | Four or more repeated up-and-down depth changes of at least 6 m | Caution |
| **High surfacing gradient factor** | Surfacing above your configured GF high | Informational |
| **Late gas switch** | A deco gas switched to later than it could have been, or not at all | Significant when it added 5 minutes or more of deco, caution when it added any, otherwise informational |
| **Isobaric counterdiffusion** | A tissue compartment that already holds more inert gas than is breathed still takes gas up, because helium enters faster than nitrogen leaves; or a gas switch breaks the rule of fifths | Caution |
| **Gas sharing** | Two divers breathing from one cylinder for 2 minutes or more, found when a buddy logged the same dive in another diver profile with cylinder pressure: one cylinder stops dropping while the other drops at 1.5 times its usual rate or more, both divers within 3 m of depth. Not judged on rebreather dives, on a dive with a gas switch to another cylinder, or without the buddy's copy | Informational |

Each finding records when in the dive it happened and by how much, so the list
reads like "Ascent exceeded 11 m/min for 40 s" rather than a bare label. Short
blips are filtered out as sample noise, and shortfalls are measured against a
small tolerance, so ordinary depth wobble does not produce findings.

> [!TIP]
> **The thresholds are fixed on purpose.** The rapid-ascent rule always uses 9
> and 12 m/min. If findings followed a preference, changing it would silently
> rewrite the history of dives you had already reviewed.

### Where findings appear

- **On the dive:** a **Safety review** section in the dive's details, listing
  each observation with its time range and value. **Details** highlights it on
  the profile.
- **In the dive list:** a small dot beside dives that have observations.
  Hovering (or a long press) shows the count. Dives with nothing to report have
  no mark.

### Dismissing

Any finding can be dismissed with **Dismiss**, which is useful when you know the
context: a free-flow ascent you had to make, or a sawtooth profile that was the
point of the dive. **Dismiss all** clears a whole dive. Dismissed findings are
hidden behind **Show N dismissed** and can be brought back with **Restore**.
Dismissals sync to your other devices along with everything else.

### Settings

**Settings > Safety** controls the review:

- **Post-dive safety review:** the master switch.
- **Rules:** turn individual rules on or off. Turning a rule back on immediately
  shows the findings it already produced; nothing has to be analysed again.
- **Analyze all dives:** analyses every dive with a profile that has not been
  reviewed yet, with a progress count. Dives already analysed are skipped. If a
  dive cannot be analysed (a damaged profile, for instance), the sweep carries on
  and reports how many were skipped.
- **Dismiss all observations:** marks every observation from the rules you have
  switched on as reviewed. Observations from rules you have switched off are
  left alone, and show again if you switch the rule back on. You can restore
  dismissed observations one dive at a time.

> [!TIP]
> **Reviews are computed on first view.** You do not have to run anything:
> opening a dive analyses it if needed and stores the result. Use **Analyze all
> dives** when you want the whole logbook done at once, for example right after
> importing years of dives.

### Honest re-grading

Each stored review records the version of the rules that produced it. When the
rules or thresholds change in a later release, older reviews are recomputed the
next time you look at them, so what you see always reflects the current rules.

### Dives without a profile

The review needs a recorded profile: it analyses a depth-over-time series, not
your logged maximum depth and duration. Dives entered by hand with no profile
have no review section.

> [!NOTE]
> **Altitude:** if a dive site records an altitude but the dive itself does not,
> the dive's details show a note that the decompression analysis assumed sea
> level. Set the dive's altitude so the analysis, and so the review, accounts for
> it.

---

## Flying After Diving

Submersion counts down a **no-fly** time from your most recent dives, using the
published DAN/UHMS guideline intervals.

### The intervals

Your last 48 hours of dives are classified into one of three cases, and the
matching interval is counted from the end of the most recent dive:

| Your last dives | Standard | Strict |
|-----------------|----------|--------|
| A single no-decompression dive | 12 h | 18 h |
| Repetitive dives | 18 h | 24 h |
| Any dive with a decompression obligation | 24 h | 48 h |

A planned dive does not count, even once its planned time has passed, until it
is logged as executed. A dive mirrored from a buddy's logged dive counts straight
away, because that dive happened.

Choose **Standard (12/18/24 h)** or **Strict (18/24/48 h)** under **Flying
after diving** in **Settings > Safety**. Strict is the more conservative reading
of the same guidance, sensible if you are older, dehydrated, cold, tired, or
simply prefer margin.

### Where it appears

- **Planning > Flying after diving:** the full readout, with the time remaining,
  the clock time you are clear, which case applied, and the guideline behind
  it. The countdown ticks while the page is open.
- **The Dashboard:** the **No-fly** chip shows the time remaining, or
  "No-fly 0:00" when you are clear. See [The Dashboard](dashboard.md).
- **Outside the app, on iPhone and iPad:** see the next section.

Dive times are kept as the clock showed them, without a time zone. Submersion
reads them both in the zone of the dive's position (or of its site) and in your
device's current zone, and counts from the later of the two. A flight east
therefore takes nothing off your no-fly time. After a flight west, the countdown
can run too long by the hours between the zones.

If you time a dive with your phone, set the phone to local time first. A dive
timed on home time counts correctly only until the phone changes to local time,
and can then show too little no-fly time. The same goes for a dive from Apple
Health, which comes in on the clock your phone has at the import. A dive with no
position is read in your device's zone alone, so give it a site with a position
before you fly across time zones.

### On the Lock Screen, Home Screen and Apple Watch

An iPhone or iPad can show your surface interval and your no-fly time without
opening Submersion. Both tick by themselves, and a tap opens the no-fly page.

**The widget** needs iOS or iPadOS 16.2. Add **Surface interval and no-fly** to
the Home Screen or Lock Screen as you would any other widget, then open
Submersion once so that it has something to show. It covers the whole no-fly
window, then shows your surface interval until 48 hours after the dive. While a
dive you started in the app is still open, it says **Dive in progress**.

**The Live Activity** appears after a dive on the Lock Screen, in the Dynamic
Island and, on an Apple Watch paired with an iPhone on iOS 18 or later, in the
Smart Stack. It is off until you turn on **Live Activity after a dive** under
**Flying after diving** in **Settings > Safety**. An iPad needs iPadOS 17.

- It starts when the app is open and holds a dive that ended recently, for
  example right after a download. iOS does not let an app start one in the
  background.
- iOS ends it after 8 hours and can leave it on the Lock Screen for up to 4 hours
  more. The widget carries on for the rest of the no-fly window.
- Swipe it away and it stays away for that dive. iOS does not tell Submersion
  that you did, so it can return once if you next open the app more than 8 hours
  after it started.

Both show what Submersion last knew. A dive logged on another device appears
once this one has opened the app and synced.

> [!WARNING]
> **This is a guideline clock, not a tissue model.** Submersion deliberately does
> not compute flying times from the decompression engine, because no diving
> medical body endorses model-derived flying times. It is also not a substitute
> for the no-fly time your dive computer shows: if the two disagree, take the
> longer one.

---

## Emergency Card

A single screen with what you would need in an emergency, built entirely from
data already on your device. No network, no location permission and no sign-in:
it works on a boat with no signal, which is the condition that matters.

Open it with **Emergency card** in the Dashboard's quick actions (tap **+**), or from
**Settings > Diver Profile > Emergency card**.

### What it shows

1. **Who to call first.** When your insurance details include a
   **24h Emergency Assistance Number**, the card leads with your insurer's line, because the insurer
   authorizes the evacuation and coordinates the chamber. The regional diver
   emergency hotline follows. Without an insurer number, the hotline comes first.
   Each is a one-tap call.
2. **Local emergency services** for the same region.
3. **Your details:** blood type, allergies and medications from your diver
   profile, your emergency contacts, and your dive insurance policy.
4. **Nearest chambers**, nearest first, each with its contact details and the
   date they were last verified. **View all** (with the number of chambers) lists the whole directory.

### How your region is chosen

The card uses the country of your most recent dive's site, and shows it under
the hotline. When that is not known, it uses the worldwide hotline and says so.

To set the region yourself, for example the day before you travel, tap
**Change region** and pick the country. The card then says the region was set
manually, and it stays until you change it again. Pick **Automatic (most recent
dive)** to go back to following your dives.

### Chambers

Submersion ships a chamber directory with the app, so it is available offline
from the first launch. On top of that you can:

- **Add chamber** for one you know about locally.
- Hide a bundled entry that is wrong or no longer operating (with an undo).

> [!WARNING]
> **Verify before you rely on it.** Chamber availability changes: facilities
> close, staffing varies, and a chamber listed as operating may not be able to
> take you. Every entry carries a verified date so you can see how fresh it is.
> Always call the diver emergency hotline first; they know which chamber is
> accepting patients tonight.

> [!TIP]
> Fill in your medical details, emergency contacts and insurance under
> **Settings > Diver Profile** (see [Diver Profile](diver-profile.md)). The card
> tells you when there is nothing to show, and the day you need it is not the
> day to find it empty.

### Emergency tag

If you are pulled out of the water unconscious, your phone may be lost, locked
or flooded. An emergency tag puts your details on your gear instead: an NFC
tag (a sticker or a key fob) on your BCD or backplate, or a printed card in
your dry box. Whoever helps you reads it with their own phone, without
Submersion.

Open it with the NFC button at the top of the emergency card.

1. **When someone taps the tag**, choose what their phone does:
   - **Open a web page** shows your details on `submersion.app`. It works on
     any phone, but needs a signal to load the page.
   - **Call a number** offers to call one of your emergency contacts or your
     insurer's 24-hour line. It works on any phone with no signal.

   The tag also holds your details as plain text, which NFC reader apps show
   with no signal. With **Open a web page** you can turn **Also write the
   details as plain text** off: the link then has the whole tag to itself, so
   more of your details fit on a small tag.
2. **What to include:** your name is always on the tag. Switch on the details
   you want a stranger to see: year of birth, allergies, medications, blood
   type, medical notes, your emergency contacts and your insurance. A detail
   you have not recorded stays off. Your choices are saved for next time.
3. **Preview** shows the text exactly as it will be written, and how much room
   it takes. Common stickers hold 144 bytes (NTAG213), 504 (NTAG215) or 888
   (NTAG216).
4. **Write NFC tag** and hold the tag against your phone. If it is too small,
   details come off in a fixed order (medical notes first, then year of birth,
   the second contact, the policy number, medications, blood type, insurance,
   allergies, the first contact) and Submersion tells you which.
5. **Print card** makes a card the size of a postcard (A6) with the same text
   and a QR code, to cut out and laminate. It needs no phone at all.

> [!WARNING]
> **Anyone who taps the tag can read everything on it**, at any time, until
> you rewrite or remove it. Put on it only what you want a stranger to know.
> Rewrite the tag when your details change: it does not update itself.

The web page reads your details from the link in the phone's browser and sends
nothing to a server. The format is public: see
[Emergency Tag Format](../developer/reference/formats/emergency-tag.md).

---

## Near-Miss Log

A private log for the dives where something almost went wrong. Aviation has had
non-punitive incident reporting for decades, and it works for the same reason it
would work here: patterns only become visible if the small things get written
down.

Open it from **Settings > Diver Profile > Near-miss log**, or choose
**Log near-miss** from a dive's menu to link the report to that dive.

### What a report holds

| Field | Notes |
|-------|-------|
| **When it happened** | Defaults to today, or to the day of a linked check-in; a near-miss need not be tied to a logged dive |
| **Category** | Buoyancy, gas supply, equipment, buddy separation, marine life, boat or surface, medical, planning, or other |
| **Severity** | Minor, moderate or serious: your own judgment |
| **Equipment involved** | Optional: an item of gear, from the dive's gear or from all your gear |
| **Gear check-in** | Optional, once an item is named: the check-in that recorded the fault |
| **What happened** | The narrative: just the facts, in your own words |
| **What contributed (optional)** | Conditions, fatigue, time pressure, an unfamiliar rig |
| **What would help next time (optional)** | The part that actually changes behaviour |

Reports linked to a dive show as a quiet chip on that dive's details. For the
reports themselves on the dive's page, switch on the **Near-misses** section
(**Settings > Appearance > Dives > Section Order & Visibility**, or **Display
options** in the dive page's menu): each report appears as a card with its
category, severity, what happened, and the follow-up notes you wrote, and **+**
logs another one against the dive. The chip stands aside while the section is
on. Neither appears in an image of the dive page you save or share. If you later
delete the dive, the report survives and only loses the link: deleting a dive
should never destroy the lesson. A report that names an item of gear also feeds
that item's condition findings (see [Equipment](equipment.md)).

### Linking a report to a gear check-in

When gear fails, the check-in and the near-miss are two records of one event.
Link them from whichever you wrote first:

- **From the check-in:** an issue shows **Log near-miss**, which opens a report
  already filled in with the item, the dive, the day and your note. Once linked,
  the row shows **Near-miss linked** and opens the report.
- **From the report:** name the item, then choose **Gear check-in**. If that item
  has exactly one issue on the dive, it is selected for you. **Add check-in**
  records a new one without leaving the report.

Deleting the check-in, saving it as OK, or naming a different item on the report
removes the link and keeps both records. The check-in stays exportable and the
report stays private: an exported check-in never mentions the near-miss.

> [!TIP]
> **Privacy is the point.** Near-miss reports sync between your own devices and
> are included in your backups, but they are never included in exports or shared
> logbook pages. A log you might have to show someone is a log you will not
> write honestly.

---

## Where Everything Lives

| Feature | Where |
|---------|-------|
| Safety review settings, rules, analysing every dive | Settings > Safety |
| No-fly guideline choice | Settings > Safety > Flying after diving |
| No-fly countdown | Planning > Flying after diving, and the Dashboard's No-fly light |
| Live Activity after a dive (iPhone and iPad) | Settings > Safety > Flying after diving |
| Findings for one dive | The dive's details > Safety review |
| Emergency card | The Dashboard's quick actions (tap **+**), or Settings > Diver Profile > Emergency card |
| Emergency tag and printed card | Emergency card > the NFC button |
| Medical details, contacts, insurance | Settings > Diver Profile |
| Near-miss log | Settings > Diver Profile > Near-miss log, or a dive's menu |
| Near-misses on a dive's page | Settings > Appearance > Dives > Section Order & Visibility, or a dive's menu > Display options |

## What the Suite Does Not Do

- **It is not real-time.** Nothing here runs during a dive. Your computer is the
  instrument you dive; this is what you look at afterwards.
- **It does not judge.** There is no safety score, no streak, no comparison with
  other divers, and nothing leaves your devices.
- **It does not replace training.** A rule can tell you an ascent was fast; only
  training and honest reflection tell you why it happened.

## See also

- [Dive Profiles & Deco](dive-profiles.md): the gradient factors and profile analysis the review builds on
- [Planning & Calculators](planning.md): where the no-fly countdown lives
- [Diver Profile & Multi-Diver](diver-profile.md): medical details, contacts and insurance
- [Settings](settings.md): the full settings reference
- [Glossary](glossary.md): gradient factors, ceilings, and other terms used above
