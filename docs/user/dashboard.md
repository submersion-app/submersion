# Dashboard

The Dashboard is your home screen: a dense, at-a-glance view of your diving, the things that need attention, and quick ways into the rest of the app. It is made of panels laid out in rows that always run edge to edge. You pick a ready-made layout and can then show, hide and reorder the panels.

> [!NOTE]
> **Where to find it:** Tap **Home**, the first item on the phone's bottom bar or the top of the navigation rail. It is the first screen you see when you open Submersion.

<!-- screenshot: images/dashboard/overview.png: populated dashboard -->

## Header

Home opens on the welcome banner: an animated ocean with a greeting for the time of day, your name, and your dive and hour totals. On a wider screen it also shows your dives, hours, sites and countries. It holds:

- your [diver profile](diver-profile.md) avatar at the left end. Tap it to switch diver or add another,
- on a wider screen, a search field (Cmd+F on a Mac, Ctrl+F on Windows and Linux) that opens [Search](dive-logging.md#search) to find dives, sites, buddies, gear and more. Where the screen is too narrow for the field, a search button sits beside the logo instead,
- and the Submersion logo at the right end. Tap it for **About Submersion**: the version you are running and when it was built.

The **status lights** (see below) sit in a row under the banner: every light on a wider screen, the short form on a phone. The banner and the lights stay at the top while the panels scroll under them, so a safety warning is always in view. When no light has anything to show, the row is left out.

The **Quick Actions** card at the top right of the panels holds **Log Dive** (log manually or download from a computer), **Dive Planner** (see [Planning](planning.md)), **Swap with a buddy** (not in a web browser), **Insights**, **Tracks**, the **Emergency card** (hotlines, chambers and your medical details; see [Safety](safety.md)) and the **Diver passport** (your experience and certifications on one page; see [Diver Profile](diver-profile.md#diver-passport)).

## Status lights

The status lights show what needs your attention. Each has a colour and a short label: green when all is well, amber when something is due soon, and red when it needs action. Tap a light to open the screen behind it; a gear light, for example, opens that piece of equipment. Red and amber lights come first.

| Light | What it shows |
|-------|---------------|
| **Dive currency** | Days since your last dive, or "Dove today". |
| **No-fly timer** | Time left before flying is advised after your last dive. |
| **Flight dive window** | Before a planned flight, how long you can still dive. |
| **Gear service** | The equipment whose service is due soonest, or overdue. |
| **Insurance** | Whether your dive insurance is current, expiring, or missing. |
| **Certification currency** | Certifications that need refreshing. |
| **Documents** | Documents that are expiring or have expired. |
| **Upcoming trip** | A countdown to your next [trip](trips.md). |
| **Active checklist** | A pre-dive checklist you have started. |
| **Course progress** | How far through a [course](certifications-and-courses.md) you are. |
| **Media uploads** | Photos and videos still waiting to upload. |
| **Backup age** | When you last backed up, or "No backup yet". |
| **Sync status** | Whether every change has synced. |
| **Nearby device** | A paired device that cannot sync. |
| **Data quality** | How many [data issues](data-quality-assistant.md) are waiting. |

On a phone any red or amber light is named, and the rest are folded into one **all clear** count. Tap the count to see every light.

You can turn any light off (see [Customizing the Dashboard](#customizing-the-dashboard)), but a few safety warnings show anyway: overdue gear, an expired insurance policy, a closed flight window, and a certification that lapsed on a date you entered (a card expiry or a logged renewal).

## Panels

Tap any panel to open the full screen behind it.

| Panel | What it shows |
|-------|---------------|
| **Key numbers** | A row of headline numbers, each with a comparison and, where there is one, a small trend line: dives, time underwater, days since your last dive, average gas consumption, species seen (with how many are new this year) and days to your next trip. Deepest dive this year and average depth can be added. |
| **Activity calendar** | One square per day for the last twelve months (six on a phone), darker on days with more dives. |
| **Gear service** | The equipment nearest its service, each with a bar showing how far through its interval it is, and the service that is due (for example `Reg · Annual service`). Overdue gear comes first. An item with an **Identifier** (the mark you write on it, such as `P1`) shows it on a second line under the name. When several items share a name, that line also shows what tells them apart, as the equipment list does: the serial number, else the size, else the purchase date (for example `S/N 4711 · Hydrostatic test`). |
| **Coming due** | The next gear services, insurance renewal, certifications and documents, soonest first. A gear row names the service, and same-named gear is told apart as in **Gear service**. |
| **Next trip** | Your next trip's dates, countdown and checklist progress. |
| **Latest profile** | The depth profile of your most recent dive. |
| **Latest dive vs average** | Your most recent dive's depth, runtime and gas consumption against your averages over the last twelve months. |
| **Recent dives** | Your latest dives as a table. Tap a row to open the dive. |
| **SAC trend** or **RMV trend** | Your gas consumption over your last 30 dives, as SAC (bar a minute) or RMV (litres a minute), depending on which you read in [settings](settings.md). |
| **Depth mix** | How many of your dives reached each depth band. |
| **Dives per month** | Your dives in each of the last twelve months. |
| **Gas mix**, **Dive types** | The share of your dives on air, nitrox and trimix, and by dive type. |
| **Top sites**, **Top buddies** | The sites and buddies you dive with most. |
| **Species seen lately** | The marine life you have seen most on your recent dives. |
| **Recent media** | Your latest photos and videos. |
| **Recent sites** | A map of the sites you dived most recently. |
| **On this day** | A dive you made on today's date in an earlier year. |
| **Checklists**, **Courses in progress**, **Waiting for download** | Your pre-dive and trip checklists, courses under way, and logged dives waiting for your dive computer. |
| **Quick Actions** | Large buttons for **Log Dive**, **Dive Planner**, **Swap with a buddy** (not in a web browser), **Insights**, **Tracks**, the **Emergency card** and the **Diver passport**. On in every layout, at the top right; hide or move it under **Panels**. |
| **Diver passport** | The certifications and specialties in your [diver passport](diver-profile.md#diver-passport), each with its agency's logo, card numbers and issue date, and its expiry date once it has passed or is within 90 days. Tap one to open it, or the title to open the passport. It grows to show every card. Off until you turn it on under **Panels**. |

**Next trip**, **Species seen lately**, **Recent media**, **Recent sites**, **On this day**, **Diver passport**, **Checklists**, **Courses in progress** and **Waiting for download** appear only when they have something to show, so a layout never has empty boxes.

<!-- screenshot: images/dashboard/empty-state.png: first-run empty dashboard -->

Before you have logged any dives, a panel under the key numbers offers to **Log Dive** or **Import** your dives: the quickest way to get started.

## Layouts

There are four ready-made layouts:

| Layout | Leads with |
|--------|------------|
| **Balanced** (the default) | Key numbers, your activity and gear, your latest dive, then charts and memories. |
| **Ready** | What is coming up: gear service, things coming due, your next trip. |
| **Trends** | How your diving is going: activity, gas consumption, depth and rankings. |
| **Logbook** | Your latest dive in detail, then recent dives, photos and species. |

## Customizing the Dashboard

Open **Settings > Appearance > Home**:

- **Layout**: pick one of the four layouts. If you have changed the panels yourself, you are asked before your arrangement is replaced.
- **Panels**: show or hide each panel, and drag to reorder them. Changing them makes the layout your own. Tap **Key numbers** to choose which numbers it shows. **Reset to default** returns to the Balanced layout.
- **Status chips**: turn each status light on or off.

These choices are kept on each device, so your phone and your computer can use different layouts. If you hide every panel, the Dashboard says so and offers **Customize Home** to bring them back.

> [!TIP]
> Keep your equipment service dates and insurance expiry up to date in [Equipment](equipment.md) and [Diver Profile](diver-profile.md), so the lights can warn you before a deadline passes.

## See also

- [Logging Dives](dive-logging.md)
- [Insights](statistics.md)
- [Planning](planning.md)
- [Equipment](equipment.md)
- [Diver Profile](diver-profile.md)
