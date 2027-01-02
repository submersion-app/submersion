# Data Quality Assistant

Dive data arrives from computers, files, and other apps, and it arrives
imperfect. A computer's clock was never set after a flight. A pressure sensor
dropped out for ninety seconds. The same dive got downloaded twice from two
different devices. A surface interval got logged as two dives instead of one.

The **Data Quality Assistant** finds these problems and offers to fix them. It
is a review inbox, not an autocorrect: it never changes your data on its own,
and every repair it offers is one you tap deliberately.

> [!TIP]
> <strong>Open it from the Dives list's overflow menu: Data quality review.</strong>
> The menu item carries a badge with the number of open findings, so you can
> ignore it completely until there is something to look at.

## How Findings Appear

Submersion checks dives in two ways:

- **Automatically, in the background**, whenever dives change: after an
  import (dive computer, file, or Apple Health), after you edit and save a dive,
  and after you combine, split, or consolidate dives. These targeted scans also
  look at neighbouring dives within 12 hours, because problems like duplicates
  and accidental splits are only visible in pairs.
- **On demand**, with **Scan library** (the radar icon in the inbox), which
  sweeps your whole logbook in batches with a progress bar you can cancel at any
  time.

There is no scan at app startup, and nothing runs while you are diving.

> [!TIP]
> <strong>Run <em>Scan library</em> once after importing a back catalogue.</strong>
> Automatic scans cover dives as they change; a full sweep is how you check
> everything that was already there. Dives that structurally cannot produce a
> finding are skipped, so the sweep is faster than the dive count suggests.

## Where Findings Show Up

| Surface | Shows |
|---------|-------|
| **Dives** overflow menu, **Data quality review** | The full inbox, with a badge count |
| The **Data quality** chip on the [Dashboard](dashboard.md) | The full inbox |
| The **Review** chip on a dive's detail page | That dive's findings only |
| **Review** on an import's summary | Just the dives from that import |

Each of these opens the same inbox, pre-filtered.

## What It Checks

The checks below run over each dive. Each finding is **informational**, a
**warning**, or **critical**, and says exactly what it saw: "Depth spike to 47 m
at 12:31", not "profile problem".

### Time

| Check | Flags |
|-------|-------|
| **Clock & timezone** | A dive dated in the future, dated before 1950, a source clock offset by a whole number of hours (1 to 14, the classic unset-timezone signature), or a dive that overlaps another dive in time |

### Duplicates and splits

| Check | Flags |
|-------|-------|
| **Likely duplicate** | Two dives within 15 minutes of each other that match closely enough to be the same dive downloaded twice, or two dives up to 2 hours apart with the same depth profile from two different computers, where one clock is wrong |
| **Accidental split** | The same computer resuming within about 10 minutes at shallow depth: one dive recorded as two |

### Profile

| Check | Flags |
|-------|-------|
| **Sample gaps** | Gaps of 30 s or more that are also well above the profile's own sampling interval |
| **Depth spike** | Depth changing faster than 3 m/s, negative depths, or a logged max depth that disagrees with the profile |
| **Impossible rate** | A vertical rate of 30 m/min or more sustained for at least 30 s |

### Temperature and pressure

| Check | Flags |
|-------|-------|
| **Temperature anomaly** | Water temperature outside &minus;2&nbsp;°C to 40&nbsp;°C, a jump of more than 5&nbsp;°C between adjacent samples, or values whose pattern indicates a unit conversion bug |
| **Pressure anomaly** | End pressure above start pressure, a cylinder record that disagrees with the sensor series by more than 10 bar, pressure rising mid-dive with no gas switch, or an implied surface consumption rate that is not physically plausible |

### Gas and cylinders

| Check | Flags |
|-------|-------|
| **Gas/MOD inconsistency** | ppO<sub>2</sub> reaching 1.6 bar (warning) or 1.8 bar (critical) and sustained, a hypoxic mix shown in use at the surface, or a gas switch deeper than that gas's MOD |
| **Wrong cylinder** | A cylinder losing most of its pressure while the gas timeline says it was not in use, or two cylinders carrying a near-identical pressure series. When the two cylinders belong to one computer, hold different gases and no shared transmitter explains it, the series was copied onto one of them, and the card says so |
| **Missing gas switch** | An open-circuit dive with two or more cylinders and no gas switch recorded, where the transmitter pressures show the diver changing cylinders: one starting to be breathed, or, on a two-cylinder dive, one being left for the other. A cylinder whose pressure only falls more slowly at a shallow stop still counts as breathed: the check allows for the diver using less gas when shallower. A change deeper than the gas's MOD is named but never suggested, and a dive whose switch list you emptied yourself in the dive editor is left alone |

### Multiple sources

| Check | Flags |
|-------|-------|
| **Conflicting sources** | Two computers on the same dive disagreeing on max depth, duration, or temperature. Each value is labelled with the source it comes from. When depths differ by a consistent ratio, the finding also points out that a salt/fresh water setting difference would explain it. A recording that covers only part of the dive is compared within its own time window, and an identical copy of a source is not reported. A logbook whose runtime spans the primary recording and other recorded segments of the same dive (a pre-dip, then a pause of up to 30 minutes) is not reported for its longer duration |

### Gear and transmitters

| Check | Flags |
|-------|-------|
| **Shared gear on overlapping dives** | The same piece of gear on two divers' dives at overlapping times, when gear is shared between [diver profiles](diver-profile.md) |
| **Unassigned transmitter** | A dive with pressure from an air-integrated transmitter that is not assigned to any cylinder. A transmitter marked **Used on rental cylinders** is never flagged |

> [!NOTE]
> Thresholds are stored in metric and displayed in **your** unit settings, so a
> depth-spike finding reads in feet if that is how you log. The gas checks apply
> to open-circuit dives only.

## Working Through the Inbox

Findings are grouped under the dive they belong to and can be narrowed with the
filter chips along the top: **All**, **Time**, **Profile**, **Gas**, **Cylinders**,
**Duplicates**, **Sources**.

Each card shows a severity icon, a plain-language description of what was found,
and can be expanded for detail. Every card offers up to three kinds of response:

1. **A repair**: one tap, described below.
2. **Go to dive**: open the dive and deal with it yourself.
3. **Dismiss**: you looked, and it is fine.

### Dismissing, and what rescans do

Dismissal is a decision the app remembers:

- A **dismissed** finding stays dismissed through every future scan.
- A finding whose underlying problem you **fixed** disappears on the next scan of
  that dive; you do not have to tidy up after yourself.
- A finding that comes back because the problem came back is **reopened**.

## Repairs

Where a fix is unambiguous and loses no information, the assistant offers to do
it for you. Where it would require judgment, it explains and gets out of the
way.

| Finding | Offered |
|---------|---------|
| Clock offset | **Shift time by** the detected offset, or **Shift all dives from this import** |
| Likely duplicate | **Consolidate** the pair into one dive, or **Delete duplicate** |
| Accidental split | **Combine into one dive** |
| Sample gaps | **Fill gaps** |
| Depth spike | **Remove spike**, **Clamp above-surface depths** for negative depths, or **Recalculate from profile** when only the stored max depth is wrong |
| Impossible rate | **Smooth impossible rates** |
| Temperature anomaly | **Smooth temperature**, or **Convert temperature** when a unit bug is the likely cause |
| Pressure anomaly | **Swap start/end pressure**, or **Use sensor values** for the cylinder record |
| Wrong cylinder | **Swap cylinder series** or **Move series to another cylinder**; for a copied series, **Remove the copy** from the cylinder it does not belong to |
| Missing gas switch | **Add gas switch** (or **Add N gas switches**), written as if you had typed them in the dive editor. A change deeper than its gas's MOD, or a cylinder breathed again on a dive with more than two cylinders, gets navigation only |
| Conflicting sources | **Make this source primary**, **Split into separate dives**, **Remove** the source, or **Compare profiles**. When the source is far shorter than the primary, removing it comes first, and making a source primary says what the dive's value becomes |
| Shared gear on overlapping dives | **Remove from** one diver's dive |
| Unassigned transmitter | **Assign transmitter** to a cylinder, or turn on **Used on rental cylinders** in its setup if you move it between rented cylinders |
| Gas/MOD | Navigation only; what to change is your call |

> [!TIP]
> <strong>Most repairs can be undone.</strong> Applying one shows a confirmation
> with an <strong>Undo</strong> action. Repairs that route through an existing
> dialog (consolidating duplicates, combining a split pair) use that dialog's own
> confirmation instead.

After **Shift time by** or **Shift all dives from this import**, Submersion asks
whether to replace weather that was fetched for the old times, also on dives
where you wrote a weather description of your own, which is kept. **Undo** then
restores the old weather together with the old times, and so does reverting the
shift later from the [change log](change-log.md).

**Make this source primary** and **Remove** can move a dive too, as it takes the
time of its new primary source. Submersion asks the same question then, but only
when that time falls in another hour of the weather data.

### Merging dives recorded by two computers

A second computer with a wrong clock can fill your log with dives you already
have. The **Likely duplicate** check finds them by their depth profile, and the
card says how far the clocks are apart.

To merge many at once, choose the **Duplicates** chip and tap the merge button
at the top. Submersion lists every pair with the dive that stays, the recording
that is added to it, the clock difference and the mean depth difference. Untick
the pairs you do not want and confirm. The dive you logged first stays, with
its date, time and entries. To keep the other one, tap the swap button beside
the pair. **Undo** takes all of them back.

If a sync or an edit changes one of the chosen dives while the list is open,
nothing is merged yet. Submersion updates the list, unticks the pairs that
changed and asks you to confirm again.

**Consolidate** on a single card opens the same list for that pair. If the
profiles no longer single out these two dives, for example because a sync
brought in a third recording, it opens the combine dialog instead, where you
decide yourself.

Only dives that both name their computer are paired this way. When one of them
names none, for example after a file import, it may be a second copy of the same
recording, so Submersion leaves it to you to merge.

If the clock was off by whole hours, **Clock & timezone** reports the added
recording afterwards. Its first repair corrects the times of that recording only
and leaves the dive as it is.

Profile repairs (despiking, gap filling, temperature smoothing) never destroy
what your computer recorded. They work like editing a profile by hand: each one
is saved as a new profile revision labelled **Data quality repair**, and the
original download is kept as its own revision you can switch back to (see
[Editing a profile](dive-profiles.md#editing-a-profile)).

### Removing redundant file sources

Dives imported from a file and later downloaded from the same computer can
carry the file import as a second source. Files exported by older versions
recorded the bottom time as the dive time, so such a source shows up as
**Conflicting sources**. Under the **Sources** chip, the toolbar button
**Remove redundant file sources** removes every such source in one go,
including an exact copy of the download that raises no finding at all, but only
when the same dive keeps a downloaded recording of the same computer model and
the file source has no profile, cylinder, pressure series, event or gas switch
of its own. A serial number only the file source knows moves to the downloaded
source. A dialog states the count first, and one **Undo** puts everything back.

### Cleaning up Diving Log notes

Earlier versions wrote a line into a dive's notes for every Diving Log value
without a field of its own, even where it said nothing: a plain gas name
(`Gas / computer settings: Air`), the lowest altitude range
(`Altitude / surface pressure: 0m ... 850m`), or a `Suit:` line on a dive that
already lists the wetsuit or drysuit as gear. `Nitrox` counts as needless only
when a cylinder of the dive holds nitrox, and `Trimix` or `Heliox` only when one
holds helium. Gear that only goes with a suit, such as `Drysuit gloves` or
`Drysuit wrist seals`, does not count as the suit. New imports leave these lines
out. For dives already in your log, open the page's menu (three dots) and choose
**Clean up Diving Log notes**. The entry shows the number of dives and appears
only when there are any.

Only whole lines in exactly that form are removed, only on dives imported from
Diving Log, and only from the block of imported lines at the very end of the
notes. The same line anywhere else may be your own, so it stays, and so does the
block when you have added text after it. Higher altitude ranges and gas names
with a mix, such as `Nitrox 32`, stay too. A `Suit:` line goes only when it
stands right before that block and a line of the block goes as well. If your own
comment ended with a paragraph of exactly this form in exactly this place, it
cannot be told apart and goes too. **Undo**, or reverting the entry in the
[change log](change-log.md), puts the lines back.

## Choosing Which Checks Run

**Settings > Data > Advanced > Data tools > Data quality** lists all thirteen checks with a
switch each. Turning one off stops it running on future scans and
leaves the findings it already produced untouched.

Useful if a check does not match how you dive: a gauge-mode diver with no gas
timeline, or a rebreather diver who does not want open-circuit gas checks.

## Findings Across Your Devices

Findings, and your dismissals of them, sync with the rest of your logbook. The
identity of a finding is derived from the dive and the check that produced it,
so two devices scanning the same library independently arrive at the same
findings rather than two copies of each. Dismiss something on your phone and it
is dismissed on your Mac.

## "New quality checks are available"

Each check records which version of itself produced a finding. When a Submersion
update improves a check, the inbox shows a banner offering a **Rescan** so your
findings reflect the current rules rather than an older release's. Nothing
rescans without you asking.

## What It Will Not Do

- **It will not change data behind your back.** Every write is a repair you
  tapped.
- **It will not grade your diving.** These are data problems (a broken clock, a
  dropped sensor), not judgments about the dive. For observations
  about how a dive was conducted, see [Safety](safety.md).
- **It cannot check what it cannot see.** Profile-based checks need a recorded
  profile; a manually entered dive with a depth and a duration has almost nothing
  to check.
- **It will not catch everything.** A dive computer that logs a plausible wrong
  number leaves no trace to detect.

## See also

- [Import & Export](import-export.md): where most flagged data comes from
- [Dive Computers](dive-computer.md): downloading dives, and multiple computers on one dive
- [Dive Profiles & Deco](dive-profiles.md): profile editing and restoring the original
- [Safety](safety.md): the post-dive safety review, which observes the dive rather than the data
- [Settings](settings.md): units, and the full settings reference
