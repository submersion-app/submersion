# Apple Watch full-depth entitlement: application plan

Date: 2026-11-30
Issue: #5256
Design: [../specs/2026-11-30-apple-watch-dive-computer-design.md](../specs/2026-11-30-apple-watch-dive-computer-design.md) (phase 0)

**Goal:** Apple grants Submersion the Submerged Depth and Pressure entitlement (depth to 40 m on Apple Watch Ultra), so the watch app can be a dive computer rather than a 6 m gauge.

**Approach:** Apple publishes no criteria, so this plan answers the questions any reviewer of a safety-critical app would ask, with evidence rather than promises, and gets the evidence in front of Apple before and with the formal request. Everything here is also worth doing for its own sake: a dive computer that could not pass this review should not ship.

## What we know and what we are inferring

Known, from Apple's documentation:

- The shallow capability (to 6 m) is self-service in Xcode. The full entitlement (to 40 m) needs a request through Apple's form, behind a developer sign-in.
- Depth data exists only on Apple Watch Ultra. Readings arrive three times a second.
- Below the shallow limit the app receives "approaching max depth", "past max depth" and then "sensor depth error" states; the documentation does not say depth readings continue.
- Apple describes the Ultra as designed to EN 13319 and allows third-party dive computer apps for recreational scuba to 40 m.

Reported by developers, not confirmed by Apple:

- Requests have waited five months or more without an answer, and Apple support once called the form an expression of interest rather than a request.
- At least one individual was refused. A second-hand account says the refusal pointed to experience in dive apps, dive computer testing and handling critical updates, and suggested partnering with a company.
- Every approved app we could identify has a business behind it (Huish for Oceanic+, Mares, DIVEROUT Tech Co., Ltd.); for Diving Standard, Marea Dive, DiveCore and Pro Dive we could not tell.

Inferred, and the basis of this plan: Apple is deciding whether to let software stand between a diver and decompression sickness. It will want to know who is accountable, whether the decompression model is right, what happens when the app or the watch fails, how fast a safety bug reaches every diver, and whether the team understands diving. A refusal does not appear to be final; a better-evidenced resubmission is possible.

## Where Submersion stands

| Question Apple is likely to ask | What we have | Gap |
|---|---|---|
| Who is accountable? | An established app on the App Store, maintained in the open | Possibly no legal entity; no named safety owner |
| Is the model right? | ZH-L16C with GF; golden vectors from an independent Python implementation already replayed by the Dart engine | No published comparison against commercial computers or external planners |
| Does it work on real dives? | Thousands of downloaded dives in users' logs that keep each computer's own NDL, ceiling, TTS and CNS per sample | Never used as a validation set |
| What happens on failure? | Failure behaviour designed (gauge fallback, persisted tissues) | No hazard analysis, no test evidence yet |
| How fast does a fix ship? | CI, betas, TestFlight, Fastlane release pipeline | No written safety-incident process or response time |
| Does the team know diving? | Detailed decompression, gas and safety features already in the app, and a diving user base | No external reviewer from the dive or hyperbaric world |

## Workstreams

### 1. Accountability (decide first; blocks the application)

- [ ] Decide who applies: the Apple Developer team that already publishes Submersion, as an organisation account. Confirm whether that account belongs to a legal entity or an individual.
- [ ] If an individual: decide between forming a small legal entity, using a fiscal host for open source projects, or applying through a partner (workstream 6). Take legal advice on product liability for a dive computer and on whether insurance is needed.
- [ ] Name a safety owner: the person who signs off every release of the watch app and is Apple's contact for safety questions. Name a deputy.
- [ ] Write the watch app's terms and first-run acknowledgement with legal review: recreational use, depth limit, not a substitute for training, no warranty, as the GPL already states for the code.

### 2. Safety case

A short document, written for an Apple reviewer, that makes the argument the design doc only sketches.

- [ ] Hazard analysis: for each failure (sensor error, depth jump, app crash mid-dive, watch reboot, battery exhaustion, clock change, lost tissue state, wrong settings synced, gas switch error, display unreadable), its effect on the diver, how the design prevents or detects it, and which test shows it.
- [ ] Map the software-relevant parts of EN 13319 (depth accuracy display, time, decompression information presentation, warnings) to the design and tests. Buy the standard; do not paraphrase it from memory.
- [ ] State the operating envelope: open circuit air and nitrox, recreational limits, 40 m, single diver profile, what the app refuses to do.
- [ ] Describe the independence of the verification: three implementations (Python reference, Dart, Swift) that must agree, and who reviewed the Swift port.

### 3. Verification evidence

- [ ] Golden and live-stream vectors passing in CI for Dart and Swift (design phase 1), with the report published from CI on every run.
- [ ] Cross-check against an external Bühlmann implementation: the planner's existing MultiDeco release check, plus Subsurface's open source planner, for a published set of profiles. Differences explained, not just listed.
- [ ] Real-dive replay: run downloaded dives from computers that use Bühlmann with known gradient factors (Shearwater, Garmin and others that record them) through the engine with the same GF and gas, and compare our NDL and ceiling to the computer's recorded values sample by sample. Only with each contributor's explicit consent; dives anonymised before they leave the device. Report agreement by computer model and explain systematic offsets (last stop depth, surface pressure, ascent assumptions).
- [ ] Repetitive-dive and surface-interval cases in the replay set, since carried tissue loading is where watch apps differ most.

### 4. Field evidence under the shallow entitlement

- [ ] Build the gauge (design phase 2) and the live engine under the shallow capability; it works to 6 m without approval.
- [ ] Pool and confined-water sessions on real Ultras: auto-launch, Water Lock, state machine, crash and relaunch mid-dive, battery warnings, gas switch by buttons, alarms by haptic. Each test logged with the watch record and a reference computer worn on the same wrist.
- [ ] Shallow open-water dives (to 6 m) comparing depth, time and temperature with the reference computer.
- [ ] A closed TestFlight group of experienced divers and instructors doing the same, with a structured report form.

### 5. Update and incident process

- [ ] Written safety-incident process: how a diver reports a problem (in the app and on GitHub), triage within one day, a fix or a mitigation within a stated time, and how divers are told.
- [ ] Release discipline for the watch app: separate approval by the safety owner, phased release, TestFlight before every engine change, the golden vectors as a merge gate.
- [ ] A safety switch that needs no telemetry: the watch app reads a small signed status file the project publishes (for example on its website) when the phone has a connection, and if its engine version is listed as unsafe it falls back to gauge mode and tells the diver to update. Document why this is not tracking.
- [ ] Show the existing pipeline's record: release cadence and time from fix to App Store for past urgent fixes.

### 6. People and partners

- [ ] An external reviewer for the safety case and the engine comparison: a dive physician, a hyperbaric specialist, or an instructor trainer, acknowledged in the application.
- [ ] Ask Subsurface's decompression maintainers to review the comparison method.
- [ ] Letters of support from a dive training agency, dive centres or instructors who took part in testing.
- [ ] Explore a partnership with a dive equipment maker or an already-approved developer as a fallback route to the entitlement, on terms compatible with the GPL.

### 7. The application

- [ ] Request the full entitlement early with a short note pointing to the design and saying the evidence will follow, so any queue starts now. Note the date.
- [ ] Seek a conversation before the formal submission: Apple developer relations, a WWDC lab, or an App Review appointment, asking what Apple wants to see for this entitlement.
- [ ] The package: cover letter (who we are, who is accountable, why an open source dive computer), the design, the safety case, the verification report, the field test log, the incident process, letters of support, and a TestFlight build running under the shallow capability.
- [ ] If refused: ask what was missing, close those gaps, resubmit. Do not resubmit without new evidence.

## Order and timeline

1. Accountability decisions and the early request. Weeks 1-4.
2. Engine port and vectors (design phase 1); replay study in parallel. Months 1-3.
3. Shallow gauge and live engine on the watch, pool and 6 m testing, closed beta. Months 3-6.
4. Safety case, incident process and external review. Months 4-6.
5. Full application package. Month 6, or sooner if Apple asks for it.

The timeline is an estimate for a volunteer project and moves with the maintainers' time; the order matters more than the dates.

## Fallbacks

- **Refused, with feedback:** close the gaps and resubmit.
- **Refused for not being a company:** apply through a partner or a legal entity (workstream 1 and 6).
- **No answer:** keep developing and testing under the shallow capability; the evidence is the same either way.
- **No route at all:** ship the watch app as a 6 m snorkelling and training gauge with full logging to Submersion, or not at all, and keep improving the Apple Health import for dives recorded with other apps.

## Decisions needed from the maintainers

- Whether the project wants to ship a dive computer at all (the design's first open question). This plan assumes yes.
- Which developer account applies, and whether a legal entity is formed or a partner is sought.
- Who is the safety owner.
- Whether users' dives may be used, with consent, for the replay study.
