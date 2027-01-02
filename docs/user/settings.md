# Settings

Settings is where you tune Submersion to how you dive: the units you read, the
decompression defaults, how screens look, and where your data lives.

> [!NOTE]
> **Where to find it:** **Settings** in the navigation. The page is a list of
> sections; on a tablet or computer the selected section opens beside the list.

Most settings belong to the active diver profile: each profile keeps its own
units, decompression defaults, and Home screen and section layouts, and they sync
with the profile to your other devices. A few stay with each device, such as the
light or dark mode, the navigation layout, and service reminders.

<!-- screenshot: images/settings/settings-home.png: settings home -->

| Section | What it covers |
|---------|----------------|
| **Diver Profile** | The active diver and profiles; see [Diver Profile](diver-profile.md) |
| **Units** | Units, gas consumption, date and time formats |
| **Decompression** | Gradient factors, oxygen limits, data sources, narcosis, ascent-rate thresholds |
| **Appearance** | Theme, language, maps, navigation, Home screen and section layouts |
| **Notifications** | Service reminders, firmware update checks and, on iPhone and Android, haptic feedback; see [Equipment](equipment.md#service-reminders) |
| **Manage** | Dive types, presets, catalogs and other reusable lists |
| **Data** | Backup, sync, storage, import preferences and data tools |
| **Safety** | The post-dive review, flying after diving, the iPhone and iPad Live Activity after a dive, and equipment condition; see [Safety](safety.md) |
| **App Security** | App lock and database encryption |
| **Shared data** | Sharing sites, trips and gear between profiles (with two or more profiles) |
| **Apple HealthKit** | Importing dives from Apple Health, and saving dives to it (iPhone and iPad only) |
| **Debug** | Logs and diagnostics (when debug mode is on); see [Debug Mode](debug-mode.md) |
| **About** | Version, updates, licences and diagnostics |

## Units

Changing a unit only changes how things are shown: dives are stored in metric,
so you can switch back and forth without altering any data.

**Quick Select** sets the seven units in its card at once to **Metric** or
**Imperial**. Change any one of them on its own and Quick Select shows
**Custom**:

| Setting | Options | Default |
|---------|---------|---------|
| **Depth** | Meters, Feet | Meters |
| **Temperature** | Celsius, Fahrenheit | Celsius |
| **Pressure** | Bar, PSI | Bar |
| **Volume** | Liters, Cubic Feet | Liters |
| **Weight** | Kilograms, Pounds | Kilograms |
| **Altitude** | Meters, Feet | Meters |
| **Distance** | Kilometers, Miles | Kilometers |

The rest of the section is grouped under **Gas & Planning**, **Display &
Formats** and **Time & Date**. Quick Select changes none of it:

| Setting | What it does | Default |
|---------|--------------|---------|
| **Gas consumption** | Show **SAC** (pressure drop per minute, works with any logged pressures), **RMV** (volume per minute at the surface, needs a cylinder volume), or **Both**. The unit follows your pressure and volume units. | Both |
| **Gas calculations** | **Real gas** accounts for compressibility (a 12 L cylinder at 200 bar holds about 2317 L); **Ideal gas** matches hand calculation and dive tables (2400 L). Affects RMV, gas used, gas statistics, the planner and the gas calculators. | Real gas |
| **Water type** | The default water type for the planner | Salt water |
| **Currencies** | One page for your currencies. The enabled ones are listed first in every currency picker, in the order you drag them into; switch any ISO 4217 currency on or off, found by code or by name (for example "real" finds BRL). The star marks the default currency for new prices and costs. Each diver profile keeps its own. | Default USD; enabled USD, EUR, GBP, CHF, AUD, CAD, NZD, JPY, SEK, NOK, DKK, PLN, THB, EGP, MXN, IDR, PHP, ZAR |
| **Visibility scale** | How visibility you measured is described: **Tropical**, **Temperate**, **Cold water / Inland**, or **Custom** | Tropical |
| **Coordinate format** | **Decimal degrees**, **Degrees and decimal minutes**, **Degrees, minutes, seconds**, **UTM** or **MGRS** | Decimal degrees |
| **Place name language** | The language used when a site's country, region and town are looked up from its coordinates. Existing sites are not changed. | |
| **Time Format** | 12-hour or 24-hour | 12-hour |
| **Date Format** | MMM D, YYYY, D MMM YYYY, MM/DD/YYYY, DD/MM/YYYY, DD.MM.YYYY or YYYY-MM-DD | MMM D, YYYY |
| **First day of week** | **Monday**, **Sunday** or **Saturday**, or **Automatic** to follow your device's region. Orders the Day of Week chart, the weekday filter and the date picker calendars, and starts the weeks of weekly trend charts. | Automatic |

<!-- screenshot: images/settings/units.png: units settings -->

## Decompression

The defaults for Submersion's Bühlmann ZH-L16C decompression model and how
figures from your dive computer are treated.

### Gradient Factors

Tap **Current Settings** to choose a preset or set **GF Low** and **GF High**
yourself (each 15 to 100):

| Preset | GF Low / High | Character |
|--------|---------------|-----------|
| **High** | 50/75 | Most conservative, longer deco stops |
| **Medium** | 50/85 | Balanced approach |
| **Low** | 50/95 | Least conservative, shorter deco |
| **Custom** | Your values | Set your own values |

A lower gradient factor is more conservative. New profiles start on **Medium**
(50/85). The [planner](planning.md), profile analysis and safety
review all use these values.

**GF for bailout** sets the gradient factors for the open-circuit bailout of a
CCR, SCR or pSCR plan: **Same as the normal GF** (the default), or **Own GF for
bailout** with a pair of its own, starting at 100/100. A plan can set its own
values over it. The dive on the loop keeps its own GF. The bailout pair never
goes below your normal GF Low: raise that above it and the bailout is raised
with it, which a note says; lower it again and your own pair is back. On a plan
with a GF Low of its own, that one is the limit instead.

> [!WARNING]
> A higher bailout GF shortens the emergency ascent but leaves less margin
> against decompression sickness. 100/100 is plain Bühlmann with no added
> conservatism: a schedule for an emergency, not one to plan a dive on.

### Oxygen Toxicity

| Setting | What it does | Default |
|---------|--------------|---------|
| **ppO2 limits OC** | The working and maximum partial pressure of oxygen for open circuit, used for MOD, gas warnings and planning | Working 1.4 bar, max 1.6 bar |
| **CNS calculation** | How CNS oxygen toxicity is counted: **NOAA table, stepped (classic)**, **Linear interpolation (Shearwater-style)** or **Exponential fit (as Subsurface)**. All three are built on the NOAA oxygen exposure limits. | |

### Data Source Preferences

When a dive computer records its own figures, choose whether Submersion shows
those or its own calculation. Each has its own **Calculated** or
**Dive Computer** choice: **NDL Source**, **Deco Stop Source**, **TTS Source**,
**GTR Source** and **CNS Source**. With **Dive Computer**, Submersion uses the
computer's figure where there is one and calculates it where there is not. You
can still switch a single dive from its profile legend; see
[Dive Profiles & Deco](dive-profiles.md).

**GTR reserve pressure** sets the cylinder pressure the calculated gas time
remaining counts down to.

### Ascent planning

**Plan ascent with** decides which cylinders the simulated ascent (TTS, ceiling
and stops) may switch to: **All carried cylinders**, or only
**Deco/stage + back gas**.

### Narcosis

| Setting | What it does | Default |
|---------|--------------|---------|
| **O2 is narcotic** | Counts oxygen as well as nitrogen when working out narcosis (more conservative) | On |
| **END Limit** | The deepest equivalent narcotic depth you accept, from 20 to 50 m | 30 m |

### Ascent rate

**Ascent rate thresholds** set the **Warning** and **Critical** rates the
profile's ascent-rate colours and events use, shown in your depth unit per
minute. Warning runs from 3 to 18 m/min and critical from 6 to 20 m/min, and
critical never sits below warning. The defaults are 9 and 12 m/min (about 30
and 40 ft/min). See [Ascent-rate thresholds](dive-profiles.md#ascent-rate-thresholds).

The [safety review](safety.md) does not use these: its rapid-ascent rule keeps
fixed limits, so changing them never alters dives you have already reviewed.

## Appearance

<!-- screenshot: images/settings/appearance.png: appearance settings -->

### General

| Setting | What it does |
|---------|--------------|
| **Color Theme** | Opens the theme gallery: **Submersion**, **Console**, **Tropical**, **Minimalist** or **Deep**, each a colour palette and typography |
| Light and dark | **System default**, **Light** or **Dark** |
| **Display size** | Scales the whole app from 70% to 140%; **Reset** returns to 100% |
| **Language** | The app's language, or **System Default** |
| **Map Style** | **Street Map**, **Topographic**, **Satellite** or **Nautical** |
| **Seamarks** | Draws buoys, lights and wrecks on every map |
| **NOAA charts** | Draws official US nautical charts on every map, in US waters |
| **Depth contours** | Draws depth shading and labelled contour lines on every map, zoomed in near the coast |
| **Navigation layout** | Which destinations appear where (see below) |
| **Color accents** | **Colored navigation icons**, **Colored section headers** and **Colored list icons** |
| **Gear arrangement** | How equipment is grouped and sorted on a dive |

**Navigation layout** has a **Phone** and a **Desktop** tab. On a phone, drag
destinations to reorder them: the ones at the top appear in the bottom bar, as
many as your screen width allows. On a desktop, drag to reorder the
sidebar; Home always stays at the top. **Always hide labels** shows icons only.
The layout is saved on each device and does not sync, so arrange it on every
phone and computer you use (see [Multi-Device Sync](multi-device-sync.md)).

### Home

**Home** under **Sections** sets up the Dashboard: a **Layout** to start from
(Balanced, Ready, Trends or Logbook), which **Panels** appear and in what order
(drag to reorder), the numbers in **Key numbers**, and which **Status chips**
show in the header. **Reset to default** returns to the Balanced layout. See
[The Dashboard](dashboard.md).

### Sections

Each main area (**Dives**, **Sites**, **Buddies**, **Trips**, **Equipment**,
**Dive Centers**, **Certifications** and **Courses**) has its own appearance
page. What you can set depends on the area:

- **List View:** the default layout for that list: **Detailed**, **Compact** or **Table** (**Detailed** or **Table** for Certifications and Courses).
- **List Fields:** which fields or columns appear and in what order. In table
  view you can also pin columns and save named presets.
- **Color cards by** (Dives): tint dive cards by depth, duration or temperature
  with a choice of gradients.
- **Map background** (Dives, Sites): a faint map behind each card.
- **Table Mode:** **Show Details Pane** beside the table, and for dives
  **Show Profile Panel in Table View** and **Show data source badges**.
- **Dive Profile** (Dives): the chart's right-hand axis and markers, and which
  overlays are on for new profiles. See [Dive Profiles & Deco](dive-profiles.md).
- **Dive Details** and **Site Details:** reorder and hide the sections of those
  pages.

## Notifications

Service reminders for your gear, on iOS and Android: whether they are on, how
many days before service is due, the time of day, and how long before a trip to
warn about gear that falls due. See
[Equipment](equipment.md#service-reminders).

### Haptics

**Haptic feedback** turns off the short vibrations Submersion gives on a
phone: at the top and bottom of a list, per slider step, on pull to refresh
and reordering, and when a download, import, backup or sync you started
finishes or fails. It is on by default, shows only on iPhone and Android, and
stays on this device. Your phone's own vibration settings still apply.

## Manage

The reusable lists and rules Submersion offers throughout the app, grouped by
where you'll run into them:

**Equipment**

| Item | What it manages |
|------|-----------------|
| **Cylinder Presets** | Cylinder configurations and the default cylinder; see [Equipment](equipment.md#cylinder-presets) |
| **Transmitters** | Air-integration transmitters linked to cylinders |
| **Weight Presets** | Reusable sets of weights for a dive |
| **Service types** | The maintenance your gear needs, and how often |
| **Locations** | Where your gear is kept, serviced or lent |
| **Default equipment view** | Which statuses the Equipment list shows when no filter is set |

**Dives**

| Item | What it manages |
|------|-----------------|
| **Dive Types** | Your own dive types |
| **Site Types** | Built-in and custom dive site types |
| **Dive Roles** | Your own roles for buddies on a dive |
| **Species** | The species catalog; see [Marine Life & Photos](marine-life-and-photos.md) |

**Planning**

| Item | What it manages |
|------|-----------------|
| **Trimix Mixer** | Fill gases, conditions and billing defaults for the trimix blender |

**Training**

| Item | What it manages |
|------|-----------------|
| **Certification Agencies** | Your own agencies and certifications; see [Certifications and Courses](certifications-and-courses.md) |
| **Certification currency** | Refresher and renewal rules |

**Checklists**

| Item | What it manages |
|------|-----------------|
| **Trip Checklist Templates** | Reusable to-do lists for trip planning |
| **Pre-Dive Checklists** | Buddy checks, CCR build lists, gear packing. A required item that records a value cannot be ticked without one, unless you turn on **No value required** for it. |
| **Re-check after a pause** | How long a strict-order checklist can sit before you are asked whether the last step was really done: **Off**, 5, 10, 15 or 30 minutes. Default 10 minutes. |

**Organization**

| Item | What it manages |
|------|-----------------|
| **Saved Queries** | Rename, reorder and delete saved dive searches |
| **Tags** | Manage, merge and delete tags |

**Setup**

| Item | What it manages |
|------|-----------------|
| **Setup assistant** | Revisit units, backups, sync and photos: the units step, then the four steps of [Set Up This Device](set-up-this-device.md) |

## Data

The top of the page shows four status marks (Backups, Sync, Libraries and
Photos) with a line for anything that needs attention. Under them, until you
hide it or finish it, is the **Set up this device** card, which walks through
an account, sync, backups and photo copies; see
[Set Up This Device](set-up-this-device.md). Then comes a count of your dives,
sites and photos.

### Your data

Each row says in one sentence where things stand, for example "Backed up
3 hours ago, copy in Google Drive" or "In step with Eric's iPhone, 12m ago".
A feature that is not set up shows a **Set up** action under its status,
which opens that step of Set up this device.

| Item | What it does |
|------|--------------|
| **Backups** | Back up and restore your whole log; see [Backups](backup-and-restore.md) |
| **Sync between devices** | Keep your devices in step through cloud storage; see [Multi-Device Sync](multi-device-sync.md) |
| **Photos & videos** | Where photos come from, and where copies are kept; see [Media Sync](media-sync.md) |
| **Shared site libraries** | Dive sites kept together with other divers; see [Shared site libraries](shared-site-libraries.md) |
| **Connected accounts** | The sign-ins used by sync, photo copies, backup copies and shared site libraries |

### Advanced

| Item | What it does |
|------|--------------|
| **Database storage** | Where the database file lives: the app's default location or a folder you choose |
| **Offline maps** | Map tiles and 3D terrain data for use without a connection |
| **Import options** | How incoming dive data is read (see below) |
| **Data tools** | One-off repairs for imported data (see below) |
| **Set up this device again** | Shown once the setup card is hidden or finished: reopens it from the first step |

**Import options**

| Setting | What it does |
|---------|--------------|
| **Auto site matching** | How readily downloaded dives are matched to your existing sites: **Strict** (100 m), **Balanced** (150 m) or **Relaxed** (300 m). The distance is how far a site may lie for the automatic link below |
| **Assign dive site automatically** | After a dive computer download, link each new dive without a site to your nearest own site within that distance |
| **Use phone location** | Android and iOS: for that link, use the phone's location for the newest dive of a download when it ended in the last 3 hours and the dive computer recorded no position |
| **Cylinder pressure at surfacing** | Read the end pressure from when you reached the surface, not from when the computer stopped recording |
| **Tag imports automatically** | Start every new import with a tag naming its source and date |

**Data tools**

| Tool | What it does |
|------|--------------|
| **Fix dive times** | Shift the times of imported dives, for example a batch that came in an hour out because the computer's clock was wrong. If a moved dive holds weather that was looked up for its old time, Submersion asks whether to replace it |
| **Link buddy names** | Turn buddy names on imported dives into buddy records |
| **Retype gear marked Other** | Give imported gear the type its name states |
| **Data quality** | Choose which checks the [Data Quality Assistant](data-quality-assistant.md) runs |
| **Raw dive computer data** | How much download data is kept so dives can be re-parsed after a parser update, in total and per dive computer. **Discard all**, or **Discard** one computer's, once you trust the parsed dives: they can no longer be re-parsed, and your other synced devices drop the data too |
| **Repair database** | Check your dive log and fix problems left by older versions, imports or sync, after making a backup. Dives, notes and photos are not deleted. It then says what it fixed; **Change log** lists the corrections |
| **Agent access** | Let an AI agent on this computer read and change your logbook (desktop only; see [Agent Access](agent-access.md)) |

## App Security

| Setting | What it does |
|---------|--------------|
| **App Lock** | Require your password or biometrics to open the app. Setting it up gives you a recovery code: write it down, because it is the only way in if you forget your password. |
| **Unlock with biometrics** | Use Face ID, Touch ID or your fingerprint |
| **Auto-lock** | Lock **Immediately**, after a number of minutes, or **Never** |
| **Change password** / **New recovery code** | Manage the password and recovery code |
| **Encrypt database** | Encrypt your dive log file on disk. A safety backup is made first, then the file is re-encrypted in place, which can take a while for a large log. Encryption may affect performance. |

## Shared data

With two or more diver profiles on the device:

- **Share new sites and trips by default** shares every new site and trip with
  everyone.
- **Share all my sites...** and **Share all my trips...** ask who should see
  everything you own: **Everyone**, or the profiles you tick. They only add
  profiles; to change one site or trip later, edit it and tap **Shared with**.
- **Share all my equipment...** shares your gear with the profiles you choose.
- **Hidden from this profile** lists the shared sites and trips you removed from
  your profile, with **Unhide** to bring each one back.

See [Diver Profile & Multi-Diver](diver-profile.md) and
[Sharing a trip with other profiles](trips.md#sharing-a-trip-with-other-profiles).

## Apple HealthKit

On iPhone and iPad, Submersion can import dives that an Apple Watch recorded in Apple
Health, with **Import from Apple Watch** under **Transfer**. This section shows
whether HealthKit access is granted and what is read; access itself is managed
in the Health app. See [Dive Computers](dive-computer.md).

### Saving dives to Apple Health

On iPhone and iPad with iOS or iPadOS 17 or later, turn on **Save dives to Apple
Health** in this section to save your dives to Apple Health as Underwater Diving
workouts, with their depth, water temperature, heart rate and estimated active
energy, so they show in Fitness alongside dives an Apple Watch recorded. Turning
it on asks for permission to save workouts, then saves your dives from that day
on, a little after you save or edit one, when you come back to the app, and
after a sync brings dives in from another device. Saving a dive again after an
edit replaces its workout rather than adding a second. Like the other switches
it belongs to the diver who turned it on. **Also save earlier dives** saves the
dives from a date you choose, with progress and a count of what was saved and
skipped.

Planned dives, drafts, and dives that came from Apple Health (or that an Apple
Watch also recorded) are not saved, since Health has them already or they did
not happen yet. Submersion never imports the workouts it saved itself.

The active energy is an estimate from the dive's length and your body weight,
and it counts toward the Move ring. It uses the last weight you logged on or
before the day of the dive, so a dive with no weight that early, or with only a
bottom time, is saved without it. Correcting a weight updates the dives it
covers. If you turn on saving without allowing Active Energy, dives are still
saved, without calories: **Allow active energy** in this section asks for it,
and adds the calories to the dives already saved.

When you delete a dive that was saved to Apple Health, here or on another
device, its workout is deleted from Health too, even after the switch is turned
off. So is the workout of a saved dive that later becomes a planned dive or a
draft, is merged with your Apple Watch's recording of it, or is moved to
another diver (merging two of your own diver profiles keeps the workouts). Only workouts Submersion saved are ever deleted; a dive your Apple Watch
recorded stays in Health. To remove one saved dive and keep it in your log,
delete its workout in the Health app; editing the dive later saves it again.

### Body composition from Apple Health

The optional **Body composition from Apple Health** switch imports dated
**weight**, **height**, **body fat** and **lean body mass** measurements for the
currently selected diver. It reads HealthKit only; Submersion never writes or
deletes Apple Health data. Enabling the switch imports the available history and
later refreshes recent measurements when the app runs. Each measurement keeps
its source, device, original unit and timestamps, so repeated imports are
deduplicated and a measurement can be traced back to Health.

The four measurement types are independent. A missing body-fat or lean-mass
sample does not discard a weight or height sample. Manual profile measurements
remain editable and take precedence over an imported value at the same time;
newer imported values are used when they are the latest available. If HealthKit
cannot establish whether access is granted, existing imported history is kept
unchanged rather than being treated as deleted. Turning the switch off stops
future imports but does not alter the diver's existing manual records.

## About

| Item | What it does |
|------|--------------|
| **About Submersion** | The app's version and description |
| **Open Source Licenses** | Licences for the libraries Submersion uses |
| **Report a problem** or **Report an Issue** | Opens the report form in versions that offer it, and the project's issue tracker in the others; see [Report a Problem](report-a-problem.md) |
| **My reports** | The reports sent from this device and whether they are still open. Shown once you have sent one |
| **Join the Beta** | On App Store and Google Play builds: get new features early through the beta program |
| **Updates** | On builds that update themselves: **Check for Updates**, **Automatic updates**, and the **Update channel**; see [Update Channels](update-channels.md) |
| **Diagnostics** | **View log**, **Copy diagnostics** (version, device and recent log lines for a bug report) and **Open log folder** |

> [!TIP]
> Tapping the version number five times turns on debug mode, which adds a
> **Debug** section to Settings. See [Debug Mode](debug-mode.md).

## See also

- [Diver Profile & Multi-Diver](diver-profile.md): the profiles these settings belong to
- [Dive Profiles & Deco](dive-profiles.md): how the decompression and overlay settings shape the chart
- [Backups](backup-and-restore.md): protect your dive log
- [Multi-Device Sync](multi-device-sync.md): keep every device in step
