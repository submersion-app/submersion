# Apple Watch Ultra dive computer app

Date: 2026-11-30
Issue: #5256
Related: #2931 (sync dives to Apple Fitness), #5255 (surface interval and no-fly time on the Lock Screen and Apple Watch)
Mockup: [assets/2026-11-30-apple-watch-dive-computer-mockup.html](assets/2026-11-30-apple-watch-dive-computer-mockup.html) (screen sketches)
Entitlement plan: [../plans/2026-11-30-apple-watch-depth-entitlement-plan.md](../plans/2026-11-30-apple-watch-depth-entitlement-plan.md) (how to apply for full-depth access)

Status: proposal. Nothing here is built. The decisions below are the ones this document asks reviewers to agree or argue with before any code is written.

## Intent

Give Submersion users a free, open source dive computer on the Apple Watch Ultra that can replace Oceanic+ for recreational open circuit diving, uses the decompression model and settings the diver already keeps in Submersion, and delivers every dive to the log complete, without going through Apple Health.

## Goals

- During a dive: depth, dive time, water temperature, no-decompression limit (NDL), and the ceiling, stops and time to surface (TTS) once the NDL is exceeded, from Bühlmann ZH-L16C with the diver's gradient factors.
- Air and nitrox, up to the gases the diver set up, with on-watch gas switching and ppO2/MOD limits enforced.
- Ascent rate, safety stop, CNS and OTU, and alarms that are felt (haptics) as well as seen.
- Auto-start on submersion; full function with the phone out of range.
- Tissue loading carried between dives, so repetitive dives, surface interval and no-fly time are right.
- Settings (gases, gradient factors, ppO2 limits, ascent rate thresholds, last stop depth, CNS method, no-fly preset, units) edited in Submersion and sent to the watch. The watch shows the diver's units.
- Each dive lands in the log with full profile, gas, settings used, events and the watch's computed NDL/ceiling series, attributed to its own dive computer row, and merges cleanly with other computers worn on the same dive.
- The dive also appears in Apple Health and Fitness as an Underwater Diving workout.

## Non-goals

- Trimix, CCR/SCR, sidemount or multi-tank gas management. The Dart engine supports some of these; the watch does not, at first.
- Air integration. The watch cannot pair with tank transmitters.
- Freediving and snorkel modes.
- VPM-B on the watch. Bühlmann only.
- Planning on the watch. The planner stays in the phone app.
- Watches other than Apple Watch Ultra (the only Apple Watch rated and permitted for dive computer apps).
- Replacing Submersion's Apple Health import. It stays for dives from Apple's Depth app, Oceanic+ and others.

## Anti-goals

- The watch must never show a decompression number it cannot stand behind. If tissue state is unknown (lost, reset, or the app was not running for a dive), the watch says so and falls back to a gauge (depth and time only) until the desaturation window has passed; it never assumes clean tissues.
- The watch engine must never drift from the phone's: the same golden vectors must pass in both, in CI.
- A dive recorded by the watch must never be logged twice (once from the direct transfer, once from Apple Health), and never re-exported to Health as a second workout by #2931.
- No feature that encourages diving beyond the Ultra's 40 m rating or outside recreational limits.
- No telemetry or account requirement. The watch talks only to the diver's own phone.

## Constraints

- **Flutter does not run on watchOS.** The watch app is native Swift and SwiftUI. The iPhone app remains Flutter and talks to the watch through a small native bridge.
- **Depth access is gated by Apple.** `CMWaterSubmersionManager` reads depth to about 6 m with the shallow entitlement; full depth needs the Submerged Depth and Pressure entitlement, granted by request. Developer reports suggest Apple expects dive-computer testing experience and a credible process for critical updates. This project can develop and pool-test under the shallow entitlement, but cannot ship without the full one.
- **Safety-critical code in an open source project.** Every change to the watch engine or dive state machine needs a review bar above the rest of the codebase (see Release gate).
- **Wall clock vs instants.** Submersion stores dive times as wall clock flagged UTC. The watch records real instants plus the watch's UTC offset at dive start, and the phone converts on import, as the Apple Health importer does today.
- Apple states the Ultra is designed to EN 13319 and allows third-party dive computer apps for recreational scuba to 40 m.

## Architecture

```text
 iPhone (Flutter app)                          Apple Watch Ultra (Swift app)
 ------------------------------                ---------------------------------
 Diver settings, gases  --- WatchBridge --->   SettingsStore
 Residual tissue (opt.) --- (WCSession) --->   TissueStore (persisted)
                                                    |
                                               DiveSession
                                               (HKWorkoutSession +
                                                CMWaterSubmersionManager)
                                                    |
                                               SubmersionDecoKit (Swift)
                                                    |
 WatchDiveReceiver <-- transferFile (record) -- DiveRecorder
        |                                           |
   dive log (Drift)                            HealthKit workout
        ^                                      (sync id = watch dive id)
        |                                           |
 HealthKitService import -- skips/merges --------- Apple Health
```

### 1. Decompression engine: a Swift port, held to the same vectors

`lib/core/deco` is pure Dart (about 5,500 lines across Bühlmann, VPM-B, CCR, gas switching, CNS/OTU). The watch needs a subset: ZH-L16C with gradient factors, tissue state, NDL, ceiling, stop schedule and TTS for open circuit air and nitrox, CNS/OTU, MOD and ppO2.

Decision: port that subset to a Swift package, `SubmersionDecoKit`, used by the watch app (and testable on macOS).

Drift is controlled by what already exists: `scripts/deco_golden/generate_vectors.py` is an independent Python implementation that generates `test/core/deco/golden/vectors.json`, which the Dart engine already replays. The Swift package replays the same file, filtered to the cases within its scope, and its test fails on any case it skips that it claims to support. Three independent implementations agreeing is a stronger guarantee than one shared one.

New vectors are needed for what a live computer does and the planner does not: a stream of one-second samples with expected NDL, ceiling and TTS at checkpoints, including surface intervals between dives. They are added to the Python generator so the Dart engine replays them too.

Alternatives considered:

- One native core (C or Rust) used by both Dart (FFI) and Swift. One implementation, but it means rewriting a validated engine, adds FFI to every platform, and breaks the web build. Rejected.
- Dart on the watch. Not supported by Flutter or Dart AOT on watchOS. Rejected.

### 2. The dive session on the watch

- `HKWorkoutSession` with activity type underwater diving keeps the app running and in front for the dive, and gives water lock and wrist-down behaviour expected of a workout.
- `CMWaterSubmersionManager` delivers submersion state, depth, pressure and water temperature. The app declares the underwater-depth background mode so it can be chosen under Settings > General > Auto-Launch > When Submerged. Whether the shallow entitlement alone is enough for auto-launch is unclear from developer reports and is a spike item.
- A small state machine: surface (idle), pre-dive (session running, waiting for submersion), diving, surfaced-in-dive (short surfacing does not end the dive), post-dive (surface interval). Thresholds for start and end of a dive follow Apple's Depth app conventions unless testing shows a reason to differ.
- Every sample advances the engine and is appended to the dive record. Tissue state and the in-progress record are written to disk atomically at short intervals, so a crash or relaunch mid-dive resumes with correct tissues and no lost profile.
- Pre-dive checks: battery above a threshold, settings received, tissue state known. Each failed check is shown and must be acknowledged; a dive with unknown tissue state runs as a gauge.

### 3. Display and controls

- Few screens, large digits, high contrast. Primary screen: depth, time, NDL or ceiling/TTS, ascent rate. Secondary screens via the Digital Crown: gas and oxygen (ppO2, MOD, CNS, OTU, TTS, gas list) and a live profile with the ceiling drawn in. Every dive screen has a fixed top band (active gas, depth, dive time) and a bottom half that changes with the Crown page, a gas switch or an alarm; off the main page the header shows the NDL, or the next stop in deco, in place of the clock. The mockup sketches sixteen screens and the layout rules behind them: a fixed decision panel that changes content and colour (no-stop, safety stop, deco), one meaning per colour from the app's palette, an ascent rate rail, red alarms in the bottom half only for violations, and an explicit gauge mode.
- Alarms by haptic pattern plus colour and text. Alarm set: ascent rate (warning and critical), ppO2 above working limit, MOD exceeded, NDL low, deco entered, missed stop, CNS threshold, max depth (diver setting and the 40 m rating), low battery.
- Crown pages: main, gas and oxygen, live profile, compass. The compass shows a set bearing and its reciprocal under the same top band.
- Underwater, Water Lock turns touch off; only the Action button and the Digital Crown work, so every in-dive control uses one of them, never a tap.
- Action button: the first press runs `StartDiveIntent` (launches the app and starts the dive session). Later presses run a single "next action" the app donates and can change at any time; dive sessions cannot be paused from it, and press and hold belongs to the system. Proposed: the next action follows the screen (Mark by default, Switch Gas while a switch is offered, Set bearing on the compass page), always shown as a label on screen; the fallback is a fixed Mark. To be settled in pool testing.
- Gas switching on the watch from the gases sent from the phone, always confirmed with the Action button and cancelled with the Crown.
- Strings localized with a String Catalog in the watch target. How to keep them in step with the app's ARB files is an open question.

### 4. Phone to watch: settings and residual tissue

- A `WatchBridge` on the phone: a native iOS module in `ios/Runner` exposing a method channel to Dart, wrapping `WCSession`.
- The phone pushes a versioned settings payload with `updateApplicationContext` whenever the active diver's relevant settings or gases change: diver id, gradient factors, ppO2 limits and bands, last stop depth, ascent rate thresholds, CNS method, no-fly preset, units, alarm preferences, gas list. The watch keeps the last payload and shows its age; it never dives without one.
- Residual tissue (phase 4): if the diver logged a dive with another computer since the watch's last dive, the phone can compute residual tissue loading from the log (it already does for the tissue loading card) and send a snapshot with its instant. The watch combines it with its own by taking the higher pressure per compartment at the same instant. Always conservative; never lowers the watch's own loading.

### 5. Watch to phone: the dive record

- At the end of a dive the watch writes a versioned JSON dive record and sends it with `WCSession.transferFile`, which queues until the phone is reachable. Contents: watch dive id, start instant and UTC offset, app and engine versions, settings snapshot, gases and switch times, samples (time, depth, temperature, heart rate when available, NDL, ceiling, TTS, CNS), events (alarms, safety stop, gas switches, ascent violations), and end-of-dive tissue state.
- On the phone, `WatchDiveReceiver` (new, in `lib/features/dive_import/`) validates the record and writes the dive through the same writer the Apple Health import uses, attributed to a "Submersion for Apple Watch" dive computer row (distinct from the existing "Apple Watch" row for Health imports). The dive id is derived from the watch dive id (uuid v5, as `healthDiveId` does), so two phones or a re-delivered file converge on one dive.
- Records stay on the watch until the phone acknowledges them, then are pruned after a retention period.

### 6. Apple Health

- The watch saves an Underwater Diving workout with depth and temperature samples and `HKMetadataKeySyncIdentifier` set to the watch dive id, so Fitness and Health show the dive and its rings and heart rate context.
- The phone's Health import (`HealthKitService.fetchDives`, automatic import and the wizard) recognises workouts from the watch app's bundle id. If a dive with that watch dive id exists, the workout is skipped; if the direct transfer never arrived, the workout is imported as a fallback and later enriched when the record arrives.
- #2931's export must skip dives whose computer is the watch app, since the watch has already written the workout; and its own-source filter must target the phone app's bundle id only.

### 7. Project layout and build

- Watch app target in `ios/Runner.xcodeproj`, embedded in the iOS app, bundle id `app.submersion.watchkitapp`, with HealthKit and the submersion entitlements.
- `SubmersionDecoKit` as a local Swift package under `ios/Packages/`, consumed by the watch target; its tests run on macOS with `swift test`.
- CI: a job on the existing macOS runner workflow runs `swift test` for the package (including the golden vectors) and builds the watch target. `flutter build ios` embeds the watch app as today's build does with Runner.
- Fastlane: new app id, provisioning profiles and match entries for the watch bundle.

## Testing

- Engine: golden vectors (shared with Dart), live-stream vectors, property tests mirroring `deco_property_test.dart` (monotonic NDL with depth, ceiling never above surface, TTS non-negative).
- State machine: unit tests driven by a simulated depth source behind the same protocol as `CMWaterSubmersionManager`, covering start and end detection, brief surfacing, crash and resume, unknown tissue state, low battery.
- Replay: real profiles from Apple Watch and other computers already in Submersion logs (exported as fixtures) replayed through the Swift engine and compared with the Dart engine's NDL/ceiling for the same profile.
- Bridge and receiver: Dart tests for `WatchDiveReceiver` with record fixtures, including duplicates, partial records, an unknown future record version, and the Health fallback path.
- Field: pool testing under the shallow entitlement; open water only after the full entitlement, with a reference dive computer worn on the same wrist and both dives compared in Submersion.

## Release gate

- Engine port reviewed line by line against the Dart engine by someone other than its author.
- All vectors green in CI on both engines.
- Field test log of a minimum number of dives (to be set), across repetitive days, with no unexplained divergence from the reference computer.
- First-run acknowledgement of the app's limits and the diver's responsibility, reviewed for wording.
- Shipped first through TestFlight to a closed group, then as a public beta, before a stable release.

## Phasing

0. Spike and application: confirm `CMWaterSubmersionManager`, auto-launch and workout behaviour on a real Ultra under the shallow entitlement; apply to Apple for the full entitlement following the entitlement plan, which runs alongside phases 1 to 5.
1. `SubmersionDecoKit` with golden and live-stream vectors in CI.
2. Watch app as a gauge: dive session, recording, transfer to Submersion, Health workout, import deduplication. Useful on its own and testable in a pool.
3. Decompression display and alarms.
4. Settings sync from the phone, gas switching, residual tissue from other computers.
5. TestFlight beta and field testing; release once the gate is met. Surface interval and no-fly on the watch face can reuse the #5255 work.

Phase 0 decides whether the rest goes ahead: if Apple refuses the full entitlement, phases 2 and later stop at a shallow gauge or are not pursued.

## Open questions

- Does the project accept the responsibility of shipping a dive computer at all? A maintainer decision, needed before phase 1.
- Minimum watchOS version: the oldest that every Ultra model supports and that has the APIs needed, likely watchOS 11.
- Sampling rate actually delivered by `CMWaterSubmersionManager`, and whether heart rate is worth recording at dive rate.
- Whether the shallow entitlement is enough for auto-launch during development.
- Localization pipeline for watch strings.
- Name of the watch app on the watch and in the Dive Computers list.
- Dive site position on entry and exit (the watch has GPS at the surface): useful, but not needed to replace a dive computer, so left for later.
- Compass accuracy underwater on the Ultra, near steel tanks and regulators.
