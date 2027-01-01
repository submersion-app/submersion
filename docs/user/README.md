# Submersion User Guide

**Dive safe. Log everything.**

Submersion is a free, open-source dive log for scuba divers: one app for iOS, Android, macOS, Windows, and Linux, and any modern web browser. Your logbook lives on your own device, no account and no subscription required, and you can export all of it to open standards at any time.

> [!NOTE]
> New here? Jump straight to [Installation](installation.md) to get the app, then log your first dive with [Your First Dive](first-dive.md). Want to get one thing done, step by step? The [How-To Guides](how-to-guides.md) walk you through setting up sync, moving from another app, and more.

<!-- screenshot: images/home/dashboard-hero.png: the Dashboard on first open -->

## Why Submersion

- **You own your data.** Every dive is stored locally on your device in a standard SQLite database. The app works fully offline, and there is no Submersion server in the middle.
- **No account, no lock-in.** Use the app the moment you install it: no sign-up, no email, no tracking. Export your entire logbook to UDDF or CSV whenever you want and take it elsewhere.
- **Truly cross-platform.** The same logbook, with the same details and analytics, runs on iOS, Android, macOS, Windows, and Linux, and in a web browser at <https://web.submersion.app> or on a copy you host yourself (see [Submersion in a Browser](web-app.md)). Optional, opt-in sync keeps your devices in step using cloud storage you control (see [Multi-Device Sync](multi-device-sync.md)).
- **Free and open-source, forever.** Released under GPL-3.0. No premium tiers for core features, no ads.

## The app at a glance

When you open Submersion you land on the **Dashboard**, your home screen, with a snapshot of your recent dives and quick ways into the rest of the app. From there, everything is organized into a few groups:

| Group | What lives here |
|-------|-----------------|
| **Logging your dives** | The [Dashboard](dashboard.md), your [dive log](dive-logging.md), [dive profiles and decompression](dive-profiles.md), [dive computer downloads](dive-computer.md), and [import and export](import-export.md). |
| **Your dive world** | [Dive sites](dive-sites.md) and maps, [trips](trips.md), [buddies and dive centers](buddies-and-dive-centers.md), and [marine life and photos](marine-life-and-photos.md), with their own **Media** and **Species** destinations. |
| **Diver and gear** | Your [certifications and courses](certifications-and-courses.md), your [equipment](equipment.md) and service reminders, and your [diver profile](diver-profile.md). |
| **Insights and planning** | [Insights](statistics.md): statistics, records and trends across your diving, plus the [dive planner and calculators](planning.md). |
| **Setup and data** | [Settings](settings.md), [backup and restore](backup-and-restore.md), the [change log](change-log.md), [multi-device sync](multi-device-sync.md), [shared site libraries](shared-site-libraries.md), and [debug mode](debug-mode.md). |

> [!TIP]
> "Home" in the navigation always takes you back to the [Dashboard](dashboard.md).

## Finding your way around

Submersion adapts its navigation to your screen size.

**On a desktop or tablet** (a window at least 800 px wide), a **navigation rail** runs down the left edge with every destination:

> Home · Dives · Sites · Trips · Equipment · Buddies · Dive Centers · Certifications · Media · Documents · Courses · Species · Insights · Planning · Transfer · Tracks · Settings

On a wide enough window the rail shows a label next to each icon. **Home** always stays at the top.

Lists such as **Dives** and **Sites** share the window with the entry you open. Drag the divider between the two to make the list wider or narrower. The width applies to all these lists and is remembered on this device; double-click the divider to go back to the default.

**On a phone** (a window under 800 px wide), the rail is replaced by a **bottom navigation bar**: **Home**, at least three destinations of your choosing (more on a wider screen), and a **More** menu that holds everything else. By default the middle slots start with **Dives**, **Sites**, and **Trips**. Rotating the phone does not change how many slots you get.

> [!TIP]
> To reorder the rail or choose what sits in your phone's bottom bar, open **Settings > Appearance > Navigation layout**. It keeps separate **Phone** and **Desktop** orders, and **Always hide labels** shows icons only.

> [!NOTE]
> **Transfer** is the hub for moving dives in and out: it covers [dive computer downloads](dive-computer.md) and [import and export](import-export.md). On the navigation rail it appears as a single "Transfer" destination.

## Start here

1. **[Install Submersion](installation.md)** on your platform of choice.
2. **[Log your first dive](first-dive.md)**: a five-minute walkthrough that sets up your diver profile and records a dive.
3. Already have a logbook elsewhere? Bring it across with [import and export](import-export.md).
4. **[Set up this device](set-up-this-device.md)**: choose where your data is kept, then turn on sync, backups and photo copies in four short steps.

## Help and source

- **Found a bug or have a request?** [Report a problem](report-a-problem.md) from inside the app, or [open an issue on GitHub](https://github.com/submersion-app/submersion/issues).
- **Want to read or contribute to the code?** [Browse the repository](https://github.com/submersion-app/submersion). Submersion is built by divers, for divers, and contributions are welcome.
- **Looking for a release?** Downloads for every platform are on the [releases page](https://github.com/submersion-app/submersion/releases).

## See also

- [Installation](installation.md)
- [Your First Dive](first-dive.md)
- [The Dashboard](dashboard.md)
- [Settings](settings.md)
