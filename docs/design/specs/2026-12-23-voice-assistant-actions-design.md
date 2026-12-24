# Voice assistant actions: show the last dive, and answer two questions

Issue: #5935 (its phase 1). Release: v1.8.9.

## Intent

A diver holding a phone can ask Siri or an Android assistant about their
logbook and get an answer, without finding and opening the app. Today neither
assistant can do anything in Submersion, because assistants only run actions an
app exposes and Submersion exposes none.

For any diver with the app on a phone, from 5 dives to 15,000.

## What the diver gets

| Asked | Result |
| --- | --- |
| "Show my last dive in Submersion" | The app opens on that dive's detail page |
| "When did I last dive in Submersion" | Spoken and shown: "3 days ago at Blue Hole, 18.3 m, 42 minutes." |
| "How many dives this year in Submersion" | Spoken and shown: "You've logged 24 dives this year." |

On iOS the three actions also appear in the Shortcuts app and Spotlight. On
Android they are AppFunctions, which an assistant finds and calls by itself.

## Decided with the maintainer

- Both phones, read actions only.
- Two spoken questions: the last dive and this year's count.
- Answers come from Submersion's own Dart code, run in the background.
- A throwaway prototype came first. Its results are below.

## Goals

- The answers match the app: same dive, same count, same units, same language.
- The answer comes without opening the app.
- One implementation of the answers. The native code only passes them on.

## Non-goals

- Changing anything by voice ("add a buddy"). That is phase 2 of the issue.
- Surface interval and no-fly time. No-fly is safety advice: a short spoken
  form needs its own wording work and must agree with the no-fly page. #5255
  is the place for it.
- Upgrading the Android Gradle Plugin.
- macOS, Windows, Linux, web and watch. An iPad gets what an iPhone gets.
- Spoken answers on iOS when the logbook is in a folder the diver chose. "Show"
  still works there. See "When it cannot answer".
- A settings page or switch. iOS already lets the diver turn off Siri and
  Shortcuts per app.

## Anti-goals

- Telling a diver they have no dives because the log could not be read.
- Reading dive details aloud when the diver has App Lock on.
- Creating or upgrading a database, or changing what the diver logged, from a
  voice request.

## What the prototype showed

Run on an iOS 27.3 simulator (debug build) and an Android 16 (36.1) emulator
(profile build), with 5,000 dives and the app closed before each run.

| | Time to answer | Of which Dart |
| --- | --- | --- |
| iOS, 3 runs | 1.9 to 2.1 s, not counting process start | 1.3 to 1.5 s |
| Android, 3 runs | 1.1 to 1.8 s, counting process start | 0.15 to 0.4 s |

- iOS starts the app process with no screen and runs the intent there.
- Android 16 accepts a hand-written function description file, so Google's
  AppFunctions library, which needs Android Gradle Plugin 9.1 (this project is
  on 8.11.1), is not needed.
- Android 16 reads the function's name from `<function_id>`. The Android 17
  documentation names the same tag `<id>`. A file holding both worked on 16.
- Android also answered with the app open on screen.

Not covered by the prototype: real phones, speaking to Siri, an encrypted
database, Android 17.

## Approaches

How the answer is produced while the app is closed:

1. **Run the Dart code in the background (picked).** One implementation of
   units, languages and what counts as the last dive, and phase 2's writes can
   use it. Costs one to two seconds on a cold start.
2. **A saved answer.** The app would write a small summary after each change
   and native code would read it. Instant, but it keeps dive details outside
   the encrypted database, needs the wording written twice more, and cannot
   carry writes.
3. **Native code reads the database.** Ruled out: it repeats the queries and
   the encryption key handling in Swift and in Kotlin.

How the native side is built:

1. **Our own small adapters (picked).** App Intents in Swift, the platform's
   `AppFunctionService` in Kotlin.
2. **The `app_intents` plugin.** Needs iOS 17 (the app supports 15) and the
   Gradle upgrade.
3. **Google's AppFunctions library.** Needs the Gradle upgrade.

## Design

### The core, in Dart

A new feature folder, `lib/features/voice_actions/`, holds:

- **The questions**, a fixed list: last dive, dives this year.
- **The answerer**, which takes a question and an open database and returns a
  result: a sentence, plus which case it was. It has no platform code and is
  tested like any other class.
- **The background entry point**, a separate Dart `main` the native side
  starts. It opens the database, asks the answerer, sends the result over a
  method channel, and closes the database.

The database is opened the way scheduled background tasks open it
(`openHeadlessDatabase`). That open is not strictly read-only: it runs the same
housekeeping as every launch, but never the version upgrade, and it changes no
dive. A separate read-only way in would be a second opening path to keep right,
for no gain to the diver.

**Which diver:** the active diver, falling back to the default diver, as
`DiverContextLoader.resolveDiverId` does. Units and language come from that
diver's settings; "system" language follows the phone. The replies below that
are given without opening the database use the phone's language, because the
diver's choice is stored inside it.

**Last dive:** `getMostRecentDiveTimes`, which leaves out plans nobody dived
and dives dated in the future. This is the last dive the diver has done. Home's
recent list can differ in one case, a logged dive with a future date, which it
shows and this skips. A draft (a dive marked at the site, still waiting for its
computer data) counts as the last dive, with only the parts it has. "Show"
opens the same dive the spoken answer names. The sentence holds:

- when, in calendar days by the dive's own wall clock: "today", "yesterday",
  "3 days ago". From 31 days on, the date in the diver's date format instead
- the site name
- the maximum depth in the diver's unit
- the runtime in whole minutes, from `Dive.measuredRuntime`, which is what the
  dive page shows. A dive with only a bottom time has no runtime to report

Any part the dive does not have is left out; the sentence must still read
naturally with only the day. A dive's name is not used.

**Dives this year:** the number Home shows, from the same query
(`getYearStats`). Dives the diver excluded from statistics, and drafts, are not
counted. Insights shows the same number while it has no filter on.

Text goes in the ARB files, all 12 languages, with plural forms.

### When it cannot answer

The checks `background_service.dart` makes for scheduled tasks (demo mode,
database location, encryption key, pending upgrade) are reused, not copied. App
Lock and a restore in progress are new checks, for voice only. App Lock comes
first. Each case has its own sentence:

| Case | Reply |
| --- | --- |
| App Lock is on | "Submersion is locked. Open the app to see your dives." |
| Encrypted, and the key is not available | the same |
| Demo mode is on | "Submersion is showing the sample logbook. Open the app to see your dives." |
| No database, one that cannot be read, or a restore in progress | "Submersion can't read your logbook right now. Open the app and try again." |
| iOS, logbook in a chosen folder that cannot be reached | "Siri can't read a logbook kept in a folder you chose. Open the app to see your dives." |
| Upgrade pending | "Open Submersion once to finish updating, then ask again." |
| No diver profile, or no dives | "You haven't logged any dives yet." |
| Anything else, or no answer after 10 seconds | the "can't read" sentence, and the error in the debug log |

App Lock counts as on whenever the diver has enabled it, whether or not the app
is unlocked at that moment: a background run cannot tell.

"No dives" is said only after a database was opened and read successfully.

The phone itself being locked is separate. iOS asks for Face ID or the passcode
first (`requiresAuthentication`). On Android the function refuses with the
"locked" sentence while the device is locked, and checks again just before it
gives an answer, because the phone can lock while the question is read.

A restore, and turning encryption on or off, replaces the database file. Each
takes a turn on a lock file beside the database (`inDatabaseFileTurn`), and so
does a voice question from its first look at the file until the database is
closed. The restore marker alone is not enough: a question already past that
check could open the path while the file is missing and create an empty logbook.

### Showing the last dive

The assistant opens the app with the link `submersion://last-dive`. A small
dispatcher of its own listens on the shared link stream
(`SharedIncomingLinks`) and is told when the app is ready by
`_updateNavigationReady` in `lib/app.dart`, as the passport one is. It then
opens `/dives/<id>`. With no dives it opens the dive list. App Lock covers the page as it covers any other.

The link carries no data and changes nothing, so it is safe that another app
could open it too. It is not added to Android's manifest as a public link.

### iOS

- Three App Intents and one `AppShortcutsProvider`, in the Runner target,
  available from iOS 16. The app still installs on iOS 15, without them.
- The two questions run without opening the app: a `FlutterEngine` with no
  screen, the storage plugins registered, the background entry point, then the
  engine is destroyed. One question at a time; a second waits for the first.
  The other plugins stay out: some keep static state that the open app needs.
- "Show" opens the app.
- Phrases contain the app's name, as Apple requires, with two or three wordings
  each. Titles and phrases are translated for the languages Siri supports among
  the app's 12.

### Android

- One service, a subclass of `android.app.appfunctions.AppFunctionService`, and
  a description file in `assets/` with three functions. It is switched on only
  from Android 16, through a resource value, so older phones never see it.
- The questions run like on iOS and return the sentence as text.
- "Show" returns a `PendingIntent` that opens the app on the link.
- The function descriptions are for the assistant to choose by, and are in
  English. The answers are in the diver's language.
- Only assistants the system trusts can call it: the service requires
  `BIND_APP_FUNCTION_SERVICE`.

## What regular users can reach

Siri, Shortcuts and Spotlight work as soon as this ships. On Android, Google
still limits which apps Gemini may call to a developer preview, so the
functions are in place but most divers cannot use them yet. The user guide says
so.

## Testing

- **Dart:** the answerer against a real in-memory database: 0, 1 and many
  dives; a dive with only a date; metric and imperial; a plan and a future dive
  that must be skipped; a dive excluded from statistics; every language builds
  every sentence. Each "cannot answer" case, including that no database file is
  created. The link: before and after the app is ready, and with no dives.
- **Swift and Kotlin:** what each does with a sentence, an error and a timeout.
- **By hand before the PR:** all three actions on an iOS simulator through
  Shortcuts and on an Android 16 emulator through `adb`, with the app closed
  and open, with App Lock on, and with an encrypted database.
- **Needs the maintainer:** speaking to Siri on a real iPhone.

## Documentation

A user guide page, `docs/user/voice-assistants.md`, with the phrases, what App
Lock does, and the state of Gemini.

## Left to the builder

- Class and file names, and how the shared background checks are split out.
- How a restore in progress is detected (`RestoreJournal` records one).
- The exact wording of each language's phrases.

## Risks to settle early in the build

- **Opening the link on a cold start on iOS.** The prototype did not cover
  "show". If the link does not arrive when the app is started by an intent, the
  intent hands the request to the app over a channel instead.
- **Adding languages to the Xcode project.** It lists only English today. The
  translated phrases add others, which must not change which language the app
  itself uses.
- **An encrypted database in the background on iOS.** The code exists for
  scheduled backups, but `backup-task` is missing from the task names
  `Info.plist` permits, so it has probably never run on an iPhone. Prove it
  early, on the simulator and then on a real phone.
