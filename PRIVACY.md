# Privacy Policy

**App:** Submersion
**Last Updated:** 2026-12-25

## Data Collection

Submersion is a local-first dive logging application. All data you enter is stored on your device. The app may collect and store the following types of information based on your usage:

- **Dive logs** — date, time, depth, duration, temperature, notes, and other dive parameters
- **Dive sites** — location names, GPS coordinates, descriptions, and conditions
- **Diver profile** — name, certification information, and dive preferences
- **Gear inventory** — equipment names, serial numbers, purchase dates, and service records
- **Buddies** — names and contact information for dive partners
- **Photos and videos** — media attached to dive entries, selected from your device library
- **Dive computer data** — depth profiles, tank information, and telemetry downloaded via Bluetooth

## Data Storage

Your dive log is stored locally on your device in a SQLite database. It is never
sent to a server operated by Submersion.

Submersion operates one small online service, and it handles only problem
reports. In versions of the app that offer the "Report a problem" form, a
report you write and choose to send passes through it, with an encrypted debug
log if you add one. See
[Problem Reports](#problem-reports).

**Encrypting that database is optional and is off unless you turn it on.**
You can enable encryption at rest in Settings, under Security, which protects
the database with a passphrase and can unlock it with your fingerprint or
face. Until you do, the database is an ordinary unencrypted file on your
device, protected by your device's own lock screen and storage encryption but
not by Submersion.

Data can leave your device only to storage you already own, and only when you
choose to set that up. There are two separate features that do this, and they
protect your data differently. The difference matters, so it is spelled out
below.

## Backup and Sync

Optional. Off until you configure it.

Backup and sync write your dive log to cloud storage you control: Google
Drive, Dropbox, iCloud, or S3-compatible storage. You choose the provider and
connect your own account.

Whatever you choose, the data is stored in your own account, under your own
control, and is transmitted over HTTPS. Submersion has no access to your cloud
storage beyond the files the app itself creates there.

### Encryption is optional here too, and off by default

Sync offers end-to-end encryption, which you turn on in Settings by setting a
passphrase. You are given a recovery code at that point, because without the
passphrase or the recovery code the data cannot be recovered by anyone,
including us.

**With end-to-end encryption on:** the dive log is sealed with AES-256-GCM
before it leaves your device, using a key derived from your passphrase. The
key is never uploaded and is never sent to Submersion or to your storage
provider. Google, Dropbox, Apple and any S3 operator see only encrypted files
and cannot read your dive log, your notes or your locations.

**With end-to-end encryption off, which is the default:** your dive log is
uploaded as ordinary readable files. It is protected in transit by HTTPS and
by whatever security your storage provider applies, but your storage provider
can access its contents in the same way it can access any other file you keep
there.

If your dive log matters to you, turning on end-to-end encryption before you
enable sync is worth the minute it takes.

## Photo and Video Upload

Optional. Off until you attach a media store.

Separately from backup and sync, Submersion can upload the photos and videos
you attach to dives, so that your media is available on your other devices.
This uses the same providers: Google Drive, Dropbox, iCloud or S3-compatible
storage, in an account you connect.

**Photos and videos uploaded this way are not encrypted by Submersion.** They
are transmitted over HTTPS and stored as ordinary files in your cloud account,
which means your storage provider can access them in the same way it can
access any other photo you keep there. Turning on end-to-end encryption for
sync does not cover them: media upload has no encryption option.

If you do not attach a media store, your photos and videos are never uploaded.
Dive media is otherwise referenced in place: Submersion points at the photo in
your device's own photo library rather than copying it into the app.

## Information About Other People

Some of what Submersion stores is not about you. A dive log naturally records
the people you dive with, and Submersion may hold the following about them:

- **Name**, for dive buddies, instructors and divemasters
- **Email address and phone number**, if you add them to a buddy record
- **Profile photo**, if you add one to a buddy record
- **Handwritten signature**, if an instructor or buddy signs a dive in the app
- **Certification details**, if you record them for a buddy
- **Their presence in your photos and videos**

You may have imported some of this from your device's contacts.

**If you enable backup and sync, this information leaves your device along
with the rest of your dive log.** It goes only to storage you control. If you
have also turned on end-to-end encryption, your storage provider cannot read
it; if you have not, which is the default, it is uploaded in readable form.
Either way it does leave your device, and the people it describes have not
agreed to that, because they were never asked.

This is the strongest reason to turn on end-to-end encryption. The data you
are uploading is not all yours to expose.

**If you attach a media store, photos and videos containing other people are
uploaded without encryption,** as described above, and your storage provider
can access them.

Certification card images deserve a specific mention. If you photograph a
certification card, yours or someone else's, that image carries a full name, a
certification number, an issuing agency and a date. It is stored in your dive
log and is included in backup and sync like any other part of it.

Submersion never transmits any of this to Submersion, to any other user, or to
any third party for their own purposes. It travels only to the storage account
you have connected. Even so, you are the one deciding to record another
person's details and to sync them, so please consider:

- Ask before you store someone's contact details, photograph or signature
- Ask before you record certification details that belong to them
- Delete a buddy record, which deletes what it holds about them, if they ask
  you to

## Online Features and Third-Party Services

Several Submersion features answer questions that cannot be answered on your
device: what a place is called, what the weather was on the day you dived,
what lives on a reef, how deep the seafloor is. These features work by asking
a public service, which means sending it a question.

### What happens without you doing anything

Submersion checks GitHub for a newer version of the app. This sends nothing
about you or your diving. GitHub sees a request from your IP address asking
what the latest version is.

After you download dives from a dive computer, Submersion looks up the weather
for the new dives whose position is known. It sends Open-Meteo the coordinates
of the dive site, or of the dive computer's GPS fix, and the date of the dive,
and nothing else. To stop this, turn off **Assign dive site automatically** in
**Settings > Data > Advanced > Import options**. A lookup that is already
running then sends nothing further.

Some things you do in your dive log also start a lookup, without you opening a
weather or tide feature:

- Saving a new dive at a site whose position is known, moving a dive to such a
  site, or giving a dive's site its position, asks Open-Meteo for the weather
  there on the day of the dive, and for the elevation of a site that got its
  position. The tide is worked out as well, which can ask NOAA for tide data
  near that position.
- A draft dive whose entry position your phone recorded gets its weather and
  tide the same way, from that position. This is tried when the draft appears
  and again when you next open the app.
- Opening a trip asks Open-Meteo for the weather of its days that have none yet.

These send the same as the features below: a position and, for weather, a date.
The switch above does not affect them. Where no position is recorded there is
nothing to look up, and nothing is sent.

### Features that send a dive site's coordinates

If you open one of the features below, Submersion sends the relevant
coordinates to the service listed beside it. Nothing else is sent: no name, no
account, no device identifier, and nothing that identifies you or links one
request to another. The service sees a location and the IP address the request
came from.

| What the feature does | Services it asks |
|---|---|
| Turn coordinates into a place name, or a place name into coordinates | OpenStreetMap Nominatim |
| Draw maps and satellite imagery | OpenStreetMap, OpenTopoMap, Esri ArcGIS, swisstopo |
| Look up the weather on the day of a dive, and a site's elevation | Open-Meteo |
| Show the weather and sea forecast on a dive site's page | Open-Meteo |
| Find tide stations near a site | NOAA |
| Identify and suggest marine species | iNaturalist, GBIF |
| Show reef health, habitat and marine protected areas | NOAA Coral Reef Watch, PacIOOS, UNEP-WCMC, Esri ArcGIS |
| Show seafloor depth and 3D terrain | EMODnet, NOAA NGDC, GMRT, swisstopo |

These are independent organisations with their own privacy policies. They are
not partners of Submersion, receive no payment from us and send us nothing.
We ask them a question on your behalf and show you the answer.

If you would rather not contact them, do not open those features, and turn off
the weather lookup after a download as described above. The lookups that
follow from saving a dive happen only where a position is recorded. Maps can
also be used offline by downloading a region in advance, which avoids further
tile requests for that area.

### Searching for a dive center's details

When you add or edit a dive center, **Search for details** looks it up by name
on OpenStreetMap Nominatim. Tapping it sends the text in its search box: the
center's name, with its city and country if you have filled them in, or
whatever you type there instead. It also sends the language you want place
names in. Nothing about you or your dives is sent, and nothing is sent while
you type. OpenStreetMap sees that text and the IP address the request came
from.

### Filling a dive site from SSI

When you add or edit a dive site, **From SSI** on its Location card asks
scubago.com, SSI's dive site locator, for one dive site's public page. Each
time you start a read, with Fill, Enter or Try again, it sends that site's
number, taken from the link or number you entered, and nothing else: nothing
about you or your dives, and nothing while you type. scubago.com sees that
number and the IP address the request came from. If your site has no position
yet, it takes the one SSI gives, and that position is then sent to
OpenStreetMap Nominatim for its place names and to Open-Meteo for its
altitude, as any position you give a site is. From SSI is not in the web app.

### Where place lookups are sent

Before it looks up a place or a dive center, Submersion asks GitHub which
server to use, at most about once an hour. OpenStreetMap requires that we can
move the app off its service without an update, and this is how we do it. Like
the update check, it sends nothing about you or your diving; GitHub sees a
request from your IP address. If the server ever changes, we will name the
new one here.

### Downloading the marine life identification model

On iPhone, iPad and Mac, opening Marine life identification in Settings asks
GitHub whether a species model is available, and choosing Download fetches it
(about 633 MB) from GitHub. Like the update check, this sends nothing about
you or your diving; GitHub sees a request from your IP address. Identifying
species in your photos and videos then happens on your device, and they are
not sent anywhere for it.

### Marine life identification on Windows

On Windows, marine life identification runs through Microsoft's Windows ML,
which comes with the app and lets your PC's graphics card or NPU do the work.
When you download the model, Windows may also download an engine for your
graphics card or NPU from Microsoft; the download's confirmation says so.
Microsoft's terms for Windows ML say it may collect information about its use
and send it to Microsoft, as described in
[Microsoft's privacy statement](https://aka.ms/privacy). Submersion sends
Microsoft nothing itself, and your photos and videos stay on your PC.

### Services you connect yourself

If you choose to connect one of these accounts, Submersion communicates with
that provider using credentials you supply, and only then:

| Service | What it is for |
|---|---|
| Garmin Connect | Downloading your dives from Garmin |
| Suunto (Sports Tracker) | Downloading your dives from Suunto |
| Adobe Lightroom | Reading photos from your Lightroom library |
| A network drive or server you name | Reading media you keep on your own storage |

Each is optional, off until you set it up, and can be disconnected at any
time. Your credentials for these services are held in your device's secure
keychain and are never sent to Submersion.

## Problem Reports

Optional. Nothing is sent until you have seen a preview, ticked the box that
agrees to publication and pressed Send. A debug log needs a second box. This section applies to versions of the
app that offer the "Report a problem" form in Settings, under About.

**A report is public.** Its text is published as an issue, or as a comment on one, in
Submersion's repository on GitHub, where anyone can read, copy and index it.
Please leave out anything private.

What becomes public:

- The text you write: a title, a description and, for a bug, the steps to
  reproduce it and what you expected
- The app version, your platform and its version (in a browser, the browser's
  name and version)
- A short random reference for the report
- Your GitHub username, only if you enter it

Before it publishes anything, the service searches GitHub for similar issues
using your title, and checks that the username exists if you entered one.

What the service receives and does not publish:

- **A random installation ID** and a random key for the report. Neither is
  derived from your device, your diver profile or your dive log.
- **Your IP address**, which it turns into a keyed hash to limit how many
  reports one address can send. The hash is deleted within 24 hours.

**The debug log, only if you add it.** With a bug report you can also send the
app's debug log. It is off unless you switch it on, and it is not public:

- **What it holds:** what the app did and which errors it met, with the time of
  each entry, the app version and your system. It is not your dive log, but its
  entries can mention things the app was working on.
- **What is masked:** the app replaces names, places, positions, addresses,
  serial numbers, account details and passwords that it recognizes, including
  the names in your logbook. This cannot catch everything. A very short name,
  for example, can remain, so read the log in the preview before you agree. You
  see exactly the text that is sent.
- **Who can read it:** only Submersion's maintainers. Your device encrypts it
  for their keys before sending. Neither our service nor its host Cloudflare can
  read it, and it never goes to GitHub. The public report says only that a log
  was sent.
- **How long it is kept:** 90 days at most. It is deleted earlier if you remove
  the report, and together with the report's record described below. A maintainer
  who saves a copy to work on the problem deletes it when the problem is solved.

What the service keeps, for as long as it keeps it:

- For each report: its ID, hashes of the key, of the installation ID and of the
  published text, the issue or comment number, the time and whether the issue is open. It never
  stores your text. This record is deleted 30 days after the issue is closed or
  deleted. If a report never reached GitHub, its record is deleted 30 days after
  you sent it.
- The encrypted debug log, if you sent one, as described above.
- If you remove a report: a hash of its key, so that a send that is still on its
  way cannot arrive after the removal. It is deleted within 24 hours.
- If an installation is blocked for abuse: the hash of its installation ID and
  the number of the issue or comment that led to the block, until the block is
  lifted.

Cloudflare can restore the service's database to an earlier time. What has been
deleted, including an encrypted debug log, can remain in those recovery copies
for up to 30 more days.

Your dive log is never attached. Drafts and the list of reports you have
sent stay on your device, are not synced and are not included in Submersion's
backups.

**Who processes this.** The service runs on Cloudflare, and the published
report is held by GitHub. Both are companies based in the United States, so a
report may be processed outside your country and outside the European Union.
Their own privacy policies apply to what they handle.

**Removing a report.** "Remove" under "My reports" deletes the report from your
device, and its key and its debug log from the service at once. A hash of the key
stays for up to 24 hours, only to stop a send that is still on its way. To stop
abuse, the service keeps the link between the issue and the installation ID's
hash for up to 30 more days. The public text stays on GitHub. To have it removed,
write to privacy@submersion.app and include the issue number.

**Children.** If you are under 16, you may need a parent's consent to send a
report. The age depends on your country. See also [Children](#children).

## Health Data

On iOS, Submersion can optionally read dive workout data from Apple HealthKit
and write Submersion-created dive workouts with active energy. This data is:

- **Scoped** — Submersion reads existing dive workouts and, when the diver
  enables export, writes only its own underwater-diving workout and active
  energy records
- **Never transmitted off device** — HealthKit data stays on your device
- **Never shared with third parties**

This feature is not currently available on Android.

## Data Sharing

Submersion does not sell your data, trade it, or hand it to anyone for their
own purposes. Specifically:

- No analytics or tracking services
- No advertising networks
- No account creation required
- No third-party SDKs that collect user data
- No dive data transmitted to any Submersion server

Your dive log leaves your device only through the optional backup, sync and
media upload features described above, and only to a storage account you
connect and control.

A problem report is the one thing Submersion publishes for you, and only when
you agree to it. Its public text never contains data from your dive log unless
you type it in yourself. A debug log goes along only if you agree to that too,
encrypted for Submersion's maintainers and never published.

Separately from that, the online features described above send coordinates to
public map, weather, tide and marine data services in order to answer a
question you asked. That is a real transfer and we would rather name it than
hide it behind the word "never". It is limited to coordinates, to the date of
a dive when its weather is looked up, and to the text of a dive center search,
and it carries nothing that identifies you. It happens when you open the
feature that needs it, and also on its own after a dive computer download,
when you save certain dives, for a draft your phone gave a position, and when
you open a trip. Each of these is described under
[What happens without you doing anything](#what-happens-without-you-doing-anything).

## Device Permissions

Submersion requests the following permissions only as needed for specific features:

| Permission | Purpose |
|---|---|
| **Bluetooth** | Discover and communicate with BLE dive computers |
| **Location** | Tag dive sites with GPS coordinates; required for BLE scanning on Android 11 and below |
| **Photos and media** | Attach photos and videos to dive entries |
| **Media location** | Read GPS data from photo EXIF metadata to suggest dive site locations |
| **Contacts** | Select dive buddies from your device contacts |
| **Notifications** | Send gear maintenance service reminders |
| **Exact alarms** | Schedule precise gear maintenance reminders |

All permissions are optional. The app will function without them, though related features will be unavailable.

## Data Deletion

- You can delete any or all of your data from within the app at any time.
- Uninstalling Submersion removes all locally stored data from your device.
- Deleting a buddy deletes what Submersion holds about that person, including
  their photo and contact details.
- Backups, synced data and uploaded media can be deleted directly from the
  cloud storage account you connected, whichever provider it is.
- Problem reports you have sent can be removed as described under
  [Problem Reports](#problem-reports).

## Children

Submersion is not directed at children under the age of 13. We do not knowingly collect personal information from children under 13. If you believe a child under 13 has provided data through the app, please contact us so we can take appropriate action.

## Changes to This Policy

This privacy policy may be updated from time to time. Changes will be reflected by updating the "Last Updated" date at the top of this document.

## Contact

If you have questions or concerns about this privacy policy, you can reach us at:

- **Email:** privacy@submersion.app
- **GitHub:** Open an issue at [github.com/submersion-app/submersion](https://github.com/submersion-app/submersion)

## Open Source

Submersion is open-source software. The full source code is available at:

[https://github.com/submersion-app/submersion](https://github.com/submersion-app/submersion)
