# Dive computers

Download your dives straight from a dive computer over Bluetooth or USB. Submersion reads the full profile (depth, temperature, cylinder pressure, gas mixes, decompression data, and more) and turns each recorded dive into a log entry.

> [!NOTE]
> **Where to find it:** Tap the **+** button on the **Dives** list and choose **Import from Computer**, or open **Transfer** in the main navigation. Transfer lists your **Known Computers** and offers **Connect New Computer** and, on iOS, **Import from Apple Watch**.

<!-- screenshot: images/dive-computer/discover.png: device discovery -->

## Supported computers and connections

Submersion talks to dive computers through **libdivecomputer**, the same open-source engine behind Subsurface and other dive-log tools, which supports 350+ models across the major brands: **Shearwater, Suunto, Mares, Scubapro, Oceanic, Aqualung, Cressi**, and many more. How a model can connect depends on the model and on your platform:

| Platform | Bluetooth LE | USB |
|----------|--------------|-----|
| **iOS** | Yes | No |
| **Android** | Yes | USB serial cables |
| **macOS, Windows, Linux** | Yes | USB serial cables and USB HID |

Bluetooth Classic and infrared are not supported.

The [support matrix](https://submersion.app/computers/) lists every model, the connections each platform can use for it, and what divers have reported: verified, issues, not working, or untested. Check your model there before buying a cable, and add your own result to fill a gap.

When you scan, Submersion shows a **Bluetooth** tab and a **USB Cable** tab. The Bluetooth tab discovers nearby devices live; the USB Cable tab lists supported models grouped by manufacturer so you can pick yours and connect the cable.

> [!TIP]
> Each discovered Bluetooth device is tagged. A **Supported** badge means the model is in libdivecomputer's library and should download automatically; a **Known** badge means you have already paired and downloaded from it before.

### Garmin watches

Garmin watches are not downloaded over Bluetooth or USB pairing. Their dives come in through one of these instead:

- **FIT files:** **Transfer** > **File Import**, then choose `.fit` files exported from Garmin Connect or copied from the watch.
- **Cable (desktop):** with the watch plugged in, **Transfer** > **File Import** shows **Import from Garmin Device**, which reads the watch's `GARMIN/Activity` folder. New dives with GPS are [linked to your nearest site](#matching-dives-to-sites), as after any download.
- **Garmin Connect:** **Transfer** > **Cloud** > **Garmin** signs in to your account and imports dives directly.

A dive that comes with its FIT file is filed under the model that recorded it:

| Series | Models |
|--------|--------|
| **Descent** | Mk1, Mk2 / Mk2i, Mk2s, Mk3, Mk3i, X50i, G1, G2 |
| **Fenix** | Fenix 7, 7S, 7X, 7 Pro Solar, 7S Pro Solar, 7X Pro Solar, Fenix 8, 8 Solar, 8 Pro |
| **Epix** | Epix (Gen 2), Epix Pro (Gen 2) |
| **Enduro** | Enduro 2, Enduro 3 |
| **Tactix** | Tactix 7, Tactix 8 |

Other Garmin watches with a dive mode also import; they are labelled plainly "Garmin" until their model is added. A Garmin Connect dive with no FIT file (one entered by hand, for example) names no watch, so it is filed under a single "Garmin Connect" computer instead.

## Connecting a computer for the first time

1. Put your dive computer into its transfer or Bluetooth mode. Every brand does this differently, so check your computer's manual; the app cannot wake the device for you.
2. Start the connect flow: **Dives > + > Import from Computer**, or **Transfer > Connect New Computer**.
3. **Scan.** On the **Bluetooth** tab, wait for your computer to appear, then tap it. (For a wired computer, switch to the **USB Cable** tab, pick the model, and connect the cable.)
4. **Confirm.** Give the computer a name you will recognise, for example "My Perdix". A **Recognized Device** badge confirms Submersion knows how to talk to it. Tap **Connect & Download**.
5. **Download.** Submersion connects and pulls in your dives, showing progress as it goes.

After the first successful download, the computer is saved to your list so future downloads take a single tap.

### Entering a BLE PIN code

Some Bluetooth computers, notably **Aqualung and Apeks models built on the Pelagic chipset** (i300R, i330R, i470TC, i770R, Apeks DSX, and similar), require a one-time PIN to pair. When one is needed, the computer shows a code on its own screen and Submersion shows a **PIN Code Required** dialog. Type the code shown on the computer and tap **Submit**.

> [!TIP]
> You normally only enter the PIN once per device. Submersion securely remembers the access code it derives from your PIN, so later downloads connect without asking again. If the computer is factory-reset, it will simply ask for a new PIN.

## Downloading dives

Once a computer is saved, download from it by tapping it in your list (or the **download** icon next to it) and confirming. The download screen shows a progress ring, the current status, and each dive as it arrives.

<!-- screenshot: images/dive-computer/download-progress.png: download in progress -->

### New dives only vs. a full re-download

By default Submersion downloads **only the dives added since your last download**. It does this with libdivecomputer's fingerprint mechanism: after each successful import it remembers the newest dive, and on the next download the computer stops sending as soon as it reaches that point. This keeps downloads fast even on a computer that stores hundreds of dives.

- The **first** download from a computer has no previous point to stop at. If your logbook already has dives, Submersion asks how to start (**First download from this computer**): **Download all dives**, **Download new dives**, or **Only download dives after** a date you choose, so you can skip dives you logged some other way.
- If there is genuinely nothing new, the download tells you so.
- To pull every dive again from scratch (for example after a problem, or to recover dives you deleted in the app), open the computer's detail page and choose **Re-import all dives**. This option appears only once the computer has a saved download history.

### Keeping the computer's clock right

Turn on **Sync dive computer clocks** on the **Transfer** page and Submersion sets each computer's clock to this device's time after every download, on models that allow it, then reports **Clock synced** (or that clock sync is not supported by this model). It is off by default and applies to this device only. Each computer's page has a **Clock sync** card to override it for that computer: **Always**, **App setting**, or **Never**.

> [!WARNING]
> A full re-download of a computer with a large dive history can take several minutes. Keep the computer awake and within range for the whole transfer.

### Staying on the download screen

A download holds an open Bluetooth connection, so leaving the screen mid-transfer would silently abandon it. If you press back, switch tabs, or close the screen while a download is running, Submersion asks first:

> **Download in Progress**: leaving will cancel the current download from your dive computer.

Choose **Stay** to keep downloading, or **Leave** to cancel and navigate away. You can also stop a download yourself at any time with the **Cancel** button on the progress screen.

## After a download

### Duplicate detection

Submersion checks every downloaded dive against the dives already in your log so the same dive does not appear twice. Matching uses the computer's own dive fingerprint plus a comparison of start time, depth, and duration, with a tolerance for small clock drift between devices. Each match is rated by confidence (exact, likely, or possible).

When a download contains dives that look like ones you already have, the import review step lets you decide what to do with each:

| Action | What it does |
|--------|--------------|
| **Skip** | Leave the existing dive as-is and do not import the download. |
| **Import as New** | Add it as a separate dive anyway. |
| **Consolidate** | Attach the download to the matching dive as an additional computer's data (see below). When the match is high-confidence, **Consolidate** is pre-selected. |
| **Replace Source** | Swap the matched dive's recorded data for this freshly downloaded version. |

Re-downloading a dive from a computer that is already one of the dive's sources is recognised by fingerprint and defaults to **Skip**.

**When the other computer's clock is wrong.** If a downloaded dive matches nothing by time, Submersion compares its depth profile with the dives logged up to 2 hours before and after it. When one of them clearly has the same profile and comes from another computer, the review suggests it and says how far the clock is off, for example "Same depth profile as a logged dive. Clock is 1h 8m behind." Nothing is selected for you. Choose **Consolidate** to add the recording to the logged dive, which keeps its own date and time. For many such dives, tap **Consolidate matched** at the top of the list.

Submersion suggests nothing when several dives fit equally well, when a dive has no profile, or when it spent less than 10 minutes under water. Dives you already downloaded are found by the [data quality assistant](data-quality-assistant.md#merging-dives-recorded-by-two-computers).

### Matching dives to sites

Right after a download, each new dive that has no site yet is linked to the nearest of **your own** sites, when one lies within the matching distance of your **Auto site matching** level (100 m for **Strict**, the default). The position comes from the dive computer's GPS when it recorded one. Otherwise, on a phone, Submersion uses the phone's own location while you download, but only for the newest dive of the download, only when it ended in the last 3 hours, and only when the phone knows its position at least that precisely: download at the water's edge and the dive you just made gets its site. The first download asks for the location permission. If you decline, downloads do not ask again, and you can allow it later in your phone's settings; if you allow it for one time only, the next download asks again. On Android, a second prompt may ask you to turn on Google's Location Accuracy; if you decline that one, Submersion reads the phone's GPS directly and does not ask again. The summary lists the dives it linked, to which sites and how far away, with **Undo**, which also takes back the water type, entry and exit and dive types the site filled in. A dive that already has a site is never changed, and sites from the built-in database are never linked on their own. Turn this off, or stop it from using the phone's location, in **Settings > Data > Advanced > Import options**. See [Dive sites](dive-sites.md#linking-a-download-to-your-nearest-site).

If your downloaded dives carry GPS coordinates (see **Surface GPS** below), the import summary offers a **Match sites** step. It looks at the newly imported dives that have a position but no [dive site](dive-sites.md) yet, ranks your existing sites by distance, and proposes the nearest one, assigning a clear match automatically or suggesting candidates for you to confirm. Dives without GPS are not affected; you assign their sites by hand. When the dives went to another diver profile, the step is in that profile's row under **By profile**, and matches that profile's sites. You can also run this review any time from the **Dives** list's overflow menu with **Match Dives to Sites**.

### Which diver the dives belong to

Downloaded dives are filed under the [diver profile](diver-profile.md) that is active when you download. If two people share one physical computer, each diver keeps their **own** record of that device and their own dives; switching the active profile keeps the two libraries cleanly separate.

### Linked computer

Each dive Submersion downloads stays linked to the computer that recorded it. On a dive's detail page, the dive-computer row is tappable and jumps straight to that computer's page, where you can see its stats and download again.

## Your computer's page

Tap any saved computer to open its detail page. It shows the model, serial number and notes, its **Connections**, and **Statistics** for the dives imported and the last download. From here you can:

- **Download Dives**: pull new dives from this computer, over the connection this device used for it last.
- **View Dives from This Computer**: open the [Dives](dive-logging.md) list filtered to this computer.
- **Re-import all dives**: force a full re-download (shown once a download history exists).
- **Re-parse all dives**: rebuild the dives from the raw data Submersion kept from each download, without connecting to the computer. Useful after an update that reads more from your model. On a rebreather dive every open-circuit cylinder becomes a **Bailout**, except one whose role you set yourself. A role set before v1.8.9 stays only if it differs from what an earlier import gave that cylinder.
- **Merge with another computer**: when the same physical computer ended up as two entries (for example, after a reinstall, or one entry from a file import and one from a Bluetooth download), fold one into the other. A banner offers **Merge** when two entries share a serial number. The kept entry gets both entries' connections.
- Mark it as a favorite with the star, **Edit** its name and notes, or **Delete** it.

### Connections

One computer can reach Submersion in several ways: over Bluetooth or USB, from a file such as a Garmin FIT file or a Shearwater Cloud export, or from Garmin Connect or the Suunto app. The **Connections** card lists each way this computer has come in, with when it was last used.

- **This device** marks a Bluetooth, USB or infrared connection this phone, tablet or computer has used. Each device keeps its own: downloading over Bluetooth on your phone and over USB on your laptop no longer overwrites one with the other.
- The download button beside a connection marked **This device** downloads over that connection instead of the last one used.
- Every download and import path now finds the computer by its serial number, so the same computer stays one entry.

Shearwater serial numbers show in the 8-character form the computer itself shows (for example `A1B2C3D4`). A download used to store them as a long decimal number, which is why a Shearwater Cloud import and a Bluetooth download could create two entries for one Perdix. Existing entries are converted when you open this version.

### Sidemount on a computer without a sidemount mode

Some air-integrated computers, such as the Scubapro Galileo G2 HUD, have no sidemount mode. Sidemount divers using one often give the two transmitters two different gases, for example Air on transmitter 1 and EAN22 on transmitter 2, and switch gas on the computer each time they change cylinders. The computer then follows the cylinder they are breathing from, but the dive arrives in Submersion as two back-gas cylinders, the second one on a gas that was never in it.

Turn on **Sidemount with a stand-in gas** on the computer's page to fix this:

- **Real gas is on** says which transmitter's gas is the one you breathed: **Transmitter 1** (the default) or **Transmitter 2**.
- **Transmitter 1 is** says which side that cylinder was on: **Left** (the default) or **Right**.

From then on, every download and re-parse from that computer fixes a dive that has exactly two open-circuit cylinders with transmitter readings from it, whose mixes are within 3 percentage points of each other in oxygen and in helium. A gas set up on the computer but never read by a transmitter does not count. The stand-in cylinder takes the real gas, and the two become **Sidemount Left** and **Sidemount Right**. Pressures and the gas switches you made on the computer stay as they were, and now read as cylinder changes on one gas, so decompression, oxygen exposure, SAC per cylinder and statistics all use the gas you breathed. A dive with a real deco gas (Air and EAN50, say) or only one cylinder is left as the computer logged it, and so is any gas or role you set by hand. A download that fills in a planned dive also keeps the computer's gases; re-parse that dive, or use **Make sidemount pair**.

When you save the setting, Submersion offers to fix the dives already downloaded from that computer, and **Apply to past dives** under the setting offers it again later. The fix is one entry in the [change log](change-log.md), so you can undo it there.

For a single dive from anywhere, such as a file import, open the dive's **Cylinders** card and tap **Make sidemount pair**. It appears when two of the dive's cylinders have close mixes, and asks which one holds the real gas and which is on the left.

Turning the setting off changes nothing at once: new downloads keep the computer's gases again, and a dive the setting fixed goes back to the computer's version the next time you re-parse it. A dive you fixed with **Make sidemount pair** keeps your change.

### A backup computer

A computer you only carry as a backup often has gases set up that you did not take on the dive. When its dives are merged into your main computer's, each of those gases would become an extra cylinder.

Turn on **Backup computer** on the computer's page to leave them out. From then on, a merge works like this:

- A cylinder both computers list stays one cylinder, and keeps the pressures of either.
- A cylinder only the backup lists is left out, unless it has pressures, a gas switch or something you entered yourself.
- If your main computer recorded no cylinder to breathe from, the backup's are all added.
- The gas the backup was set to (the diluent, or the first back gas) stays when your main computer does not list it, even if other cylinders match, so the backup's own recording is still calculated with the right gas.

On a dive where the backup is the primary computer, or the only source, its cylinders count as usual. A cylinder you entered by hand counts as the primary's: when you merge the backup into a dive you logged yourself with a cylinder, its extra cylinders are left out, even if it was the only computer you wore.

You can decide differently for one import: on the review step of a dive computer download, open **Options** and change **Leave out extra cylinders**. In **Combine dives**, every cylinder only the other computer lists has a tick of its own, and your main computer is selected as the primary one even if the backup started first.

For dives merged earlier, unlock the page and choose **Remove extra cylinders from past dives** under the setting. Submersion shows how many cylinders on how many dives it would remove. Cylinders with pressures or a gas switch are only included if you tick them. Cylinders you added or edited stay, as do any that came from a file import. An edit made before Submersion kept track of them, or one that has since left the change log, cannot be recognized, so look through the dives afterwards if you corrected cylinders long ago. The removal is one entry in the [change log](change-log.md), so you can undo it there.

## Using more than one computer

Many divers wear two computers for redundancy, or switch between a primary and a backup. Submersion handles this in two ways.

**Separate computers, separate records.** Pair as many computers as you like. Each keeps its own dive count, fingerprint, and download history.

**One dive, multiple computers.** When you download the *same* dive from a second computer, choose **Consolidate** at the duplicate review to attach it to the existing dive as an additional data source rather than creating a duplicate. A consolidated dive keeps everything each computer recorded: profiles, cylinders and transmitter pressure curves, events, and per-computer statistics.

- The **dive profile** chart can overlay each computer's depth (and ceiling, temperature, and other traces) with per-computer toggles in its **SOURCES** bar. The primary computer draws as a solid line; others as dashed lines.
- The dive's **Data Sources** section compares the computers side by side.
- You can promote any computer with **Set as primary** (its readings become the dive's headline figures; for several dives at once, select them in the dive list and choose [**Set primary source**](dive-logging.md#selecting-and-bulk-editing)), or **Split into separate dive** to move one back out into its own dive. See [Dive Profiles](dive-profiles.md#multiple-profiles-per-dive).

If the dives were already imported as separate entries, select them in the dive list and choose **Combine**. **Combine dives** offers two ways to bring them together:

- **Join into one dive**: for back-to-back records of one dive (for example, a computer that split a dive at a short surface interval).
- **Merge as another computer**: for the same dive recorded by two computers. When their clocks disagree, Submersion lines the records up by their depth profiles (**Best fit**) or by their starts (**Align starts**), shows the result before anything is saved, and suggests this mode when two computers' profiles match.

**Separate combined dives** on the dive undoes a combine.

> [!TIP]
> The **primary** computer supplies the numbers used in your [statistics](statistics.md) and summaries. Set whichever computer you trust most (usually your most accurate or most featureful one) as primary.

## Surface GPS (Shearwater Swift)

If you dive a **Shearwater Swift GPS** transmitter paired with a compatible Shearwater computer (Perdix, Petrel, Teric, and family), the transmitter records a GPS fix at **entry** (start of descent) and **exit** (on surfacing). Submersion reads both points during a direct download and stores them with the dive.

On the dive's detail page you then get:

- **Entry and exit pins** on the header map, with a line showing your surface drift between them.
- An optional **Surface GPS** section listing the entry and exit coordinates, the drift distance and bearing, with a full-screen map and coordinates you can copy.

These coordinates are read straight from the dive computer's log and are read-only. They are recorded **per dive** and never create or move dive sites on their own, but, as noted above, they are exactly what the post-download **Match sites** step uses to suggest a site for each dive.

## Troubleshooting

| Problem | What to try |
|---------|-------------|
| **The computer never appears when scanning** | Put it back into transfer or Bluetooth mode (it often times out), make sure Bluetooth is on, and keep the two devices close together. On Android, grant the Bluetooth and Nearby Devices permissions when prompted (older Android versions ask for Location for Bluetooth scanning). |
| **"Computer not found"** | The computer dropped out of pairing mode or moved out of range. Re-enable its transfer mode and scan again. |
| **The connection fails partway through** | Check the computer's battery, keep it within range for the whole transfer, and try again; incremental download means a retry only re-fetches what is missing. If the download stops partway, Submersion offers to import the dives it already received. |
| **A PIN dialog keeps reappearing** | You may have mistyped the code. Each retry shows a fresh code on the computer; enter the current one. |
| **No dives downloaded** | If the computer is already up to date, the download says there is nothing new; that is expected. To pull older dives again, use **Re-import all dives**. |
| **"No USB serial ports found"** | USB works on Android, macOS, Windows and Linux, not on iOS. Check the cable is connected and the computer powered on; on Android, allow Submersion to use the USB device when asked. |
| **Dive times are offset** | Check the computer's clock, or turn on **Sync dive computer clocks** (see [Keeping the computer's clock right](#keeping-the-computers-clock-right)). |

## See also

- [Dive logging](dive-logging.md): what happens to dives once they are imported.
- [Dive profiles](dive-profiles.md): reading and overlaying the depth and decompression data you downloaded.
- [Dive sites](dive-sites.md): how the post-download site matching works.
- [Import and export](import-export.md): bringing in dives from files instead of a computer.
