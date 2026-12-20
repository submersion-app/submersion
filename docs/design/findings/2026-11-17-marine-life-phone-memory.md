# Marine life identification: phone memory

How much memory marine life identification needs, measured on a Mac as a
stand-in for an iPhone and then on an iPhone. It answers the "Phone memory" open risk in
[the program overview](../specs/2026-11-17-marine-life-identification-program-design.md):
whether the 608 MB classifier is too much even for the 6 GB floor. Refs #4668.

Measured on 2026-11-17 on an Apple M5 Pro (64 GB, macOS 27.2), with pack
`2026.11.17.1617`: the Community Fish Detector (`cfd-rfdetr-nano-640-20260706`,
54 MB of weights) and BioCLIP 2 (`bioclip-2-vitl14-2957b32`, 608 MB), both
16-bit Core ML. On 2026-11-18 the same pack was run in the app on an iPhone
17 Pro Max (see "On an iPhone"), which settles how iOS counts the Neural
Engine's memory. On 2026-11-22 the ONNX engine was run on a 6 GB Android
phone, a Pixel 6a (see "On a Pixel 6a"). A 6 GB iPhone is still unmeasured;
what is left is at the end.

Sizes are MiB of **physical footprint**, the figure iOS compares with an
app's memory limit, unless a line says otherwise.

## The answers

1. **The classifier's weights do not count against the limit when Core ML
   runs it on the GPU,** which is where it runs on this Mac. Core ML reads the
   weights straight from the model files: once both models are loaded the
   process is 1.2 GB resident but its footprint is 17 to 35 MiB. Mapped file
   pages are clean, so the system can drop and re-read them instead of
   counting them.
2. **On the Mac's GPU path the feature's peaks come from the media, not
   the models:** 253 MiB analysing a 50 MP photo, 277 MiB in a video's
   pass 1 and 243 MiB in its pass 2. They are decoding the photo, the 4K
   decoder's buffers and full-size 4K frames. On an iPhone the models, at
   about 0.7 GiB, cost more than this decoding (answer 6).
3. **On the Neural Engine, 634 to 718 MiB goes to an account that is not
   counted.** Forcing the Neural Engine, the kernel puts the models' memory
   in the process's `ledger_tag_neural_nofootprint` ledger (what
   `ri_neural_footprint` reports), while the counted
   `ledger_tag_neural_footprint` stays at zero, read in the process with
   `task_info(TASK_VM_INFO)`. The physical footprint stays under 200 MiB.
   That is macOS. On an iPhone it is counted (answer 6).
4. **No first-load spike while the models load,** in the harness.
   Compiling them for the GPU took 2.7 s with a 37 MiB peak; for the Neural
   Engine it took 8.3 s, done by the system's compiler service, with a
   35 MiB peak in the harness process. The app was not measured while it
   loaded them (see "The app's own figure").
5. **Against an iPhone's limit.** Apple does not publish the per-app limit;
   developers commonly report about half the memory, roughly 3 GB on a 6 GB
   phone. The feature's own share is about 0.3 GB on the GPU path, and
   about 1 GB if the Neural Engine account counts, which on an iPhone it
   does. The Mac runs could not show the whole app's total; the iPhone run
   did (answer 6).
6. **On an iPhone the Neural Engine's memory counts, and the app still fits
   on a 12 GB phone.** On an iPhone 17 Pro Max (iOS 27.2.1, profile build)
   Core ML ran both models on the Neural Engine, and iOS put their memory
   in the counted ledger: 634 MiB once loaded, 712 to 718 MiB in use, none
   once unloaded. The app's limit there was 3,376 MiB. Identification's
   highest point was 2,432 MiB, with a 50 MP photo open, leaving 944 MiB.
   The app's own media handling, not the models, set its overall peak.
7. **A 6 GB Android phone does not hold the ONNX engine.** On a Pixel 6a
   (2026-11-22, see "On a Pixel 6a") the app sat at 3.0 to 3.3 GB with the
   models loaded, and Android's low memory killer stopped it twice, both
   times within a second of the camera opening. Android's floor stays at
   8 GB (the 6.5 GiB cut-off), as section 5 of
   [piece 3's design](../specs/2026-11-19-marine-life-identification-3-other-platforms-design.md)
   decided for a failed run.

## How it was measured

- **Harness.** A command-line tool compiled from the app's own
  `packages/submersion_vision/darwin/Classes/VisionPipeline.swift` and
  `VideoScanner.swift`, unchanged but for their Flutter import and a stand-in
  for `FlutterStandardTypedData` (as `tool/species_pack/vision_cli/` does).
  No Flutter, database or network. It goes through the app's stages: idle,
  load both models with `computeUnits = .all`, analyse a photo, then for each
  10 second chunk of a video run pass 1 (`detect`, a frame every 250 ms) and
  pass 2 (`embed`, in batches of 12 moments, as the app does), then unload.
  Pass 2 embedded up to three boxes from every other sampled frame, 58
  moments in all. For two more runs the copy's `computeUnits` was switched
  to `.cpuAndNeuralEngine` and `.cpuOnly`.
- **Sampling.** `proc_pid_rusage(RUSAGE_INFO_V6)` every 20 ms, with each
  stage's name written to a file the sampler reads. It reports the physical
  footprint, its lifetime and interval peaks, the neural footprint and the
  resident size. The `footprint` tool gave the breakdown by category. In
  one more Neural Engine run the harness also read
  `task_info(TASK_VM_INFO)` at each stage, which splits the neural
  footprint into its counted and not-counted ledgers.
- **Where Core ML runs the models.** `MLComputePlan` with `.all` on this Mac
  puts all 602 detector operations and all 563 classifier operations on the
  GPU (99.8% and 100% of the estimated cost).
- **Media.** A 50 MP JPEG (8192 by 6144) of a reef with a school of small
  fish, which the detector boxes 8 of, and a 27 second action camera clip of
  a reef wall with a school: HEVC, 3840 by 2160, 60 frames a second.
- **Cold and warm.** The first run of each path started from the model
  packages, so it includes compiling them; the others reused the compiled
  models.

## Results

Physical footprint by stage, MiB:

| Stage | GPU (`.all`, cold) | GPU (`.all`, warm) | Neural Engine (cold) | Neural Engine (warm) | CPU only |
| --- | --- | --- | --- | --- | --- |
| Idle, nothing loaded | 2 | 2 | 2 | 2 | 2 |
| Loading | 37 | 17 | 35 | 15 | 21 |
| Loaded, idle | 34 | 17 | 35 | 15 | 20 |
| Photo, peak | 253 | 253 | 181 | 161 | 167 |
| Video pass 1, peak | 277 | 274 | 177 | 165 | 192 |
| Video pass 2, peak | 243 | 241 | 149 | 132 | 124 |
| After unloading | 81 | 78 | 52 | 36 | 44 |

Neural footprint on the Neural Engine path: 634 MiB once loaded, 718 MiB
while analysing, none half a second after unloading, all of it in the
not-counted ledger. On the other paths it stays at zero.

Resident size, for contrast: 1.2 GB while loading on the GPU and CPU paths
and up to 1.0 GB in use, while the footprint stayed under 0.3 GB. The
difference is the mapped model files, which the system may drop when they
are not in use: loaded and idle, the GPU path was 0.66 GB resident and the
CPU path 30 MB.

Time, warm: a photo with 8 crops took 434 ms on the GPU, 329 ms on the Neural
Engine and 674 ms on the CPU. Pass 1 took 1.1 s per 10 seconds of 4K video on
the GPU, 1.9 s on the Neural Engine and 2.3 s on the CPU; pass 2 took about
40, 60 and 90 ms a moment.

## The app's own figure

The app itself was measured only briefly. A local macOS profile build is
killed at launch until App.framework is re-signed, so the one in-app run was
a debug build, for about a minute, before any model was loaded. It idled at
1.6 GiB, 1.3 GiB of it the debug Dart VM (JIT code and heap), which a
shipped build does not carry, and peaked at 3.2 GiB while starting. Those
figures say nothing about a shipped app's idle memory, so the model figures
above are reported on their own.

## The iOS Simulator

On an iPhone 17e Simulator (debug build, fresh install), downloading and
installing the pack, analysing the photo and scanning the video all work: 8
fish boxed in the photo, 21 tracks named in the video in about 90 seconds,
one suggestion shown. The Simulator runs Core ML on the Mac's CPU and, unlike
macOS, keeps about 1.3 GB of the weights in counted memory: 0.5 GiB idle,
2.2 GiB at the peak of the install's load check, 1.9 to 2.1 GiB with the
models loaded. Those figures stand for neither a Mac nor a phone, and have no
per-app limit to compare with.

## On an iPhone

Measured on 2026-11-18 on an iPhone 17 Pro Max (iPhone18,2, 12 GB, iOS
27.2.1), with the same pack, photo and clip. The figures are the app's own
memory readout ([the developer guide](../../developer/species-identification.md#memory-readout)),
one line after each stage, from a profile build with marine life
identification on. The test build had its own bundle id and no iCloud,
HealthKit or push, so it started empty and never saw the diver's log. A
build made with Xcode 27 is stopped at launch on iOS 27 unless the app
adopts the UIScene lifecycle (#4696), so the test build adopted it in a
scratch copy; that changes only the order the window and the engine start
in.

| Stage | Footprint | Peak so far | Left | Neural Engine, counted |
| --- | --- | --- | --- | --- |
| Models loaded, photo open | 2,237 | 2,348 | 1,139 | 634 |
| Photo analysed | 2,388 | 2,432 | 988 | 718 |
| Models unloaded, photo open | 1,700 | 2,432 | 1,676 | 0 |
| Models loaded, video open | 1,417 | 2,708 | 1,959 | 634 |
| Video, pass 1 of each chunk | 1,480 to 1,517 | 2,708 | 1,859 to 1,896 | 712 to 718 |
| Video, pass 2 of each chunk | 1,485 to 1,515 | 2,708 | 1,861 to 1,891 | 718 |
| Models unloaded, video open | 785 | 2,708 | 2,591 | 0 |

MiB throughout. What the run showed:

- **The limit was 3,376 MiB.** Footprint plus what is left came to that on
  every line, so the limit held still for the whole run.
- **iOS counts the Neural Engine's memory.** The not-counted ledger stayed
  at zero; the models' memory went into the counted ledger and so into the
  footprint. The models cost about 0.7 GiB of the limit while in use.
  Unloading frees it at once; on the Mac it was gone by the sample half a
  second after unloading.
- **The idle classifier is dropped and brought back.** At the start of
  later scans the counted figure fell to 131 MiB, most likely the
  detector alone, and rose to 718 MiB again when pass 2 used the
  classifier.
- **The app's own media cost more than the models.** With the 50 MP photo
  open in the viewer and no model loaded, the app was at 1,700 MiB; with
  the video open, 785 MiB. Its overall peak, 2,708 MiB with 668 MiB left,
  came while no model was loaded, in the minutes when about 20 photos and
  videos were being added to the dive.
- **Nothing was stopped.** No memory report was filed for the app during
  the run. Installing the pack did file a disk writes report: 1,074 MB
  written in 15 minutes, over iOS's 1 GB a day threshold. That is a report,
  not a stop, but a shipped build would show it to the developer.
- **Speed.** The photo took about 0.4 s. The 27 second clip was scanned in
  about 7 s: pass 1 took about 1.6 s per 10 seconds of video, and pass 2 up
  to 1.9 s a chunk.

## On a Pixel 6a

Task D2 of piece 3 (Refs #4801), run on 2026-11-22 on the maintainer's
Pixel 6a (Android 17, `MemTotal` 5,723,472 kB, which is 5.46 GiB, with
3 GiB of swap). The build was a release APK for arm64 made with
`MARINE_LIFE_ID_ONNX=true` and `MARINE_LIFE_ID_IGNORE_FLOOR=true`, from main
after the D1 speed-up (#4853), with pack `2026.11.20.0513` and its ONNX
files (published in D4). It was signed with the debug key, so it went on by
uninstalling the Play copy first; the maintainer chose that over waiting for
a testing-track build. The app then restored the diver's own log through
sync, so it ran with a real library.

ONNX Runtime opened the models on the processor (`Marine life models open
on cpu`). Recorded throughout: the phone's whole log (main, system, events
and crash buffers) and the app's memory every 4 seconds from
`dumpsys meminfo`. The app's readout lines came from its saved debug log.

### What happened

| Time | Event |
| --- | --- |
| 01:12:19 to 01:12:27 | A photo added from the file picker (by the timing, the 50 MP Display P3 test photo) |
| 01:12:46 to 01:13:13 | The models loaded: the app went from 0.75 to 3.0 GB (PSS) and the phone's available memory from 1.9 GB to 124 MB |
| 01:13:40 to 01:13:45 | A 4K video added |
| 01:15:15 to 01:16:37 | The video scanned: pass 1 twice and pass 2 once, all for `0:00 to 0:02` |
| 01:16:58 | Chrome opened over the app |
| 01:17:04.2 | The camera opened |
| 01:17:04.3 | **Killed** by `lowmemorykiller`, in the background (`oom_score_adj 900`) |
| 01:17:22 | The app relaunched; the models loaded again by 01:17:56 |
| 01:18:14.1 | The camera opened |
| 01:18:15.0 | **Killed** by `lowmemorykiller` (`oom_score_adj 200`, perceptible) |

The two kill lines:

```text
01:17:04.318 Kill 'app.submersion' (10660), oom_score_adj 900 to free 1643792kB rss, 1400840kB anon rss, 1464040kB swap; reason: low watermark is breached and swap is low (207892kB < 314572kB)
01:18:15.034 Kill 'app.submersion' (20985), oom_score_adj 200 to free 2463644kB rss, 2245624kB anon rss, 276824kB swap; reason: min watermark is breached and swap is low (103900kB < 314572kB)
```

The readout lines (MiB; "left" on Android is the phone's available memory,
not a limit for the app):

```text
01:15:15 Memory after pass 1 (0:00 to 0:02): 467 MiB left, footprint 1851 MiB (peak 2595 MiB), -276 MiB left at the peak
01:16:13 Memory after pass 1 (0:00 to 0:02): 324 MiB left, footprint 1793 MiB (peak 2595 MiB), -478 MiB left at the peak
01:16:37 Memory after pass 2 (0:00 to 0:02): 425 MiB left, footprint 1835 MiB (peak 2675 MiB), -414 MiB left at the peak
01:17:56 Memory after load: 985 MiB left, footprint 1934 MiB (peak 2516 MiB), 404 MiB left at the peak
```

### What the run showed

- **It failed the pass rule.** Section 5 passes the phone only if the app
  is never killed; it was killed twice. No readout line said `low memory`,
  but neither kill was preceded by one, so that check would not have caught
  it.
- **Identification holds about 2.4 GB on Android.** Loading the models took the app
  from about 0.6 to 0.75 GB to 3.0 to 3.3 GB (PSS), with up to 1.2 GB of
  that in swap. ONNX Runtime keeps the weights in the app's own memory,
  where Core ML maps them from disk; the design expected 1.5 to 2.5 GB.
- **The phone had almost nothing left while they were loaded.** Available
  memory stayed between 84 and 550 MB for the whole scan, so whatever the
  diver opens next decides whether the app survives.
- **The camera was what tipped it.** Chrome alone did not; both kills came
  within a second of the camera opening, the first while the app was in the
  background, the second while it was still perceptible. Opening the
  camera between dives, to check a shot, is ordinary.
- **Unconfirmed.** The readout has no line after the photo and none after
  the first load, so the photo's figures, and whether that photo was the
  one identified, rest on the timing above. The scanned video was about
  2 seconds long (one chunk, `0:00 to 0:02`), not the two chunks the plan
  asked for. The stage start times are not logged, so the 6a's times for a
  load, a photo and a chunk could not be read from this run.
- **The readout's "left at the peak" is wrong on Android.** It is worked out
  against an app limit, which iOS has and Android does not, so on Android
  it comes out negative. It should be left out there, as it is on a Mac.

## With the diver model (issue #5887)

Measured 2026-12-19 on the Mac (Apple M5 Pro) with the pack's vision tool,
which compiles the app's own `VisionPipeline.swift`: the published pack's
two detectors and classifier, 40 Commons diver photos, read by
`/usr/bin/time -l`, twice each way.

| Diver model | Peak footprint | Maximum resident | Divers found |
| --- | --- | --- | --- |
| Not loaded | 389 MiB | 1,386 MiB | none looked for |
| Loaded (384 px, the pack's block) | 413 MiB | 1,386 MiB | 62 |

The model adds about 24 MiB to the footprint on a Mac; its weights stay
file-mapped, as the animal models' do. The phone and the ONNX platforms
are measured with the app's own readout before diver finding is turned on
by default (slice 3's design, section 7).

### On an iPhone

Measured the same day on the iPhone 17 Pro Max (12 GB, iOS 27.2.1) with a
Memtest profile build made as in November (its own bundle id, no
entitlements), the pack served from the Mac with the diver model added to
the published manifest. One dive with 4 photos and several videos was
scanned twice: by Find species with diver finding on, then by Check again
from a build with it off, installed over the first so the same media were
read. A fresh install of a manifest with the diver model takes the model
with the rest, so the first run had it loaded.

| Stage | Diver model loaded | Not loaded |
| --- | --- | --- |
| Neural Engine, counted, models loaded | 800 | 697 |
| Neural Engine, counted, photos and video | 924 to 929 | 863 to 869 |
| Footprint, each photo analysed | 1,466 to 2,200 | 1,757 to 1,892 |
| Footprint, video chunks | 1,822 to 2,147 | 1,017 to 1,838 |
| Peak footprint of the run | 2,354 | 2,036 |
| **Left at the peak** | **1,022** | **1,340** |

MiB throughout; the limit was 3,376 MiB on every line, as in November.

- **The diver model costs about 100 MiB of the limit while loaded** and
  about 60 MiB more in use, both on the Neural Engine and counted, as the
  animal models are.
- **The run with it kept 1,022 MiB free at its peak**, twice the 512 MiB
  the design asks for. The rest of the gap between the two peaks is the
  app's media, since the first run followed straight after the media were
  added.
- **Divers were found and drawn.** The 4 photos were checked during the
  scan and gave 14 marks, and their person dots showed in the viewer.
  Opening the scanned photos afterwards made only the diver call and
  stayed under the same peak (2,183 MiB, 1,193 left).
- **Nothing was stopped.** The phone filed no JetsamEvent and no crash
  report for the app during either run.
- **Core ML passes; the ONNX engine is measured separately.** This run says
  nothing about Android, Windows or Linux, which run the ONNX engine.

### The ONNX engine

No Android phone above the floor was at hand (the Pixel 6a is under it),
so the model's cost was measured in ONNX Runtime 1.28 on the Mac's
processor: the published pack's two detectors and classifier from their
ONNX files, and the pack's diver model (the zip's `model.onnx`, 51 MiB),
each run on 40 Commons diver photos, read by `/usr/bin/time -l`, twice
each way with the same figures.

| Diver model | Peak footprint | Maximum resident |
| --- | --- | --- |
| Not loaded | 3,214 to 3,216 MiB | 3,237 to 3,239 MiB |
| Loaded | 3,398 to 3,399 MiB | 3,421 to 3,422 MiB |

The model adds about 184 MiB, three and a half times its file, since ONNX
Runtime keeps its weights in memory and its own buffers beside them:
about 6% on top of the animal models. The design's bar asked for about
the model's size; the maintainer turned diver finding on for every engine
anyway on 2026-12-19, since only devices above the 6.5 GiB floor run
identification, and an 8 GB phone has about 2.5 GB more than the Pixel 6a
that was stopped in November. An 8 GB Android phone has not run it.

## Still open

- **The diver model on an 8 GB Android phone.** Its cost is measured only
  in ONNX Runtime on a Mac (about 184 MiB); whether an 8 GB phone stays
  clear of the low-memory killer with it loaded is unmeasured.
- **A 6 GB iPhone.** Its limit is unmeasured. If it is about 3 GB, as
  developers commonly report, identification's highest point here (2.4 GiB
  with a 50 MP photo open) would leave about 0.5 GB, and the app's media
  peak much less. Its Neural Engine (the A15 or A16) may also place the
  models differently.
- **The app's own memory with large media.** The viewer holds the app at
  1.6 GiB with one 50 MP photo, and the minutes of adding many media at
  once reached 2.6 GiB. That is outside identification but sets the real
  ceiling. Traced in [the media memory findings](2026-11-18-media-memory.md)
  (#4699).
- **The Increased Memory Limit entitlement**
  (`com.apple.developer.kernel.increased-memory-limit`) was not tried; the
  app does not have it.

Until a 6 GB iPhone is measured, iPhones and iPads keep the 8 GB floor
(`MemoryFloor.minimumMemoryBytes` in `MemoryReading.swift`, 6.5 GiB as
reported). The Pixel 6a run says nothing about them, since it ran the ONNX
engine, not Core ML.
