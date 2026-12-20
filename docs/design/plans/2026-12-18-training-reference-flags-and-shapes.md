# Training Reference: Flags and shapes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a Flags and shapes topic to Training > Reference, after Hand signals: 14 sourced entries in four groups, each a card with its artwork shown whole.

**Architecture:** Hand signals' card and grid become shared: a `ReferenceCard` takes a sealed `ReferencePicture` (an asset, how it fits, which fixed backing) and a frame ratio set by its group; an `EqualHeightGrid` lays cards out. A flag catalogue, strings and page mirror the Hand signals files one for one.

**Tech Stack:** Flutter, Riverpod (tests only), ARB l10n in 12 locales, PNG assets.

**Spec:** `docs/design/specs/2026-12-18-training-reference-flags-and-shapes-design.md`

## Global Constraints

- Branch `ericgriffin/training-reference-flags` from main; Hand signals (#5890) is already on main.
- Hand signals' existing tests pass unchanged: `test/features/training/presentation/pages/hand_signals_page_test.dart`, `widgets/signal_card_test.dart`, `domain/signal_catalogue_test.dart`, `signal_strings_test.dart`, `signal_illustration_attribution_test.dart`, `pages/reference_page_test.dart`.
- No colour literals in widgets (`docs/developer/ui-conventions.md`); fixed artwork backings live in `AppColors` beside `logoPlate`, with a doc comment saying why they ignore the theme.
- All 12 locales (ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh) get every key; no English left in a translated file; regenerate with `flutter gen-l10n`.
- No figure with a unit in any copy (regex `\d\s*(m|ft|min|bar|h)\b` matches nothing).
- Code flag names keep their Latin letter in every locale (A, O, V, W, N and C).
- Every picture not taken from a licensed source is shown to the user before it is committed.
- Downloading artwork needs the user's go-ahead first (filename, source, size).
- Run only the test files you wrote or changed, by literal path; never a folder.
- No em-dashes anywhere; no mention of the tool or its maker in commits or PR text.
- `dart format .` before each commit.

## Review Focus

1. A white flag (Victor, Alpha's white half, the chequered beach flag) on a dark-mode card: its edge must stay visible. Pinned in Task 1 (`a light backing stays light in dark mode`).
2. A tall picture (the day shape, N over C) beside wide ones in one row: text must start at the same height. Pinned in Task 4 (`cards in a row start their text level`).
3. A long German beach flag name at text scale 2 on a phone: no overflow. Pinned in Task 4.
4. Arabic: the "where" line and code letters render right to left without the Latin letter being dropped. Pinned in Task 3 (Latin letter test) and Task 4 (RTL test).
5. An asset that fails to load: the frame keeps its ratio so the text never jumps. Pinned in Task 1 (`a picture that fails keeps its frame`).

## File structure

| File | Responsibility |
|---|---|
| `lib/features/training/presentation/reference_picture.dart` (new) | Sealed `ReferencePicture`, `AssetPicture`, `PictureBacking` |
| `lib/features/training/presentation/widgets/reference_card.dart` (new) | The shared card |
| `lib/features/training/presentation/widgets/equal_height_grid.dart` (new) | Equal-height rows of cells |
| `lib/features/training/presentation/widgets/reference_briefing_note.dart` (new) | The note box both pages open with |
| `signal_card.dart`, `signal_group_grid.dart`, `hand_signals_page.dart` (modify) | Thin wrappers over the shared pieces |
| `lib/core/theme/app_colors.dart` (modify) | `artworkPlate`, `nightArtworkPlate` |
| `lib/features/training/domain/flag_catalogue.dart` (new) | `FlagGroup`, `FlagEntry`, `kFlagCatalogue`, `flagsIn` |
| `assets/flags/*.png`, `assets/licenses/flag_illustrations.txt` (new) | Artwork and its credits |
| `lib/features/training/presentation/flag_illustration_attribution.dart` (new) | Registers the credits |
| `lib/features/training/presentation/flag_strings.dart` (new) | `flagText`, `flagGroupTitle` |
| `lib/features/training/presentation/flag_pictures.dart` (new) | `flagPicture`, `flagFrameAspectRatio` |
| `lib/features/training/presentation/pages/flags_page.dart` (new) | The topic page |
| `lib/features/training/presentation/reference_topics.dart` (modify) | `ReferenceTopic.flags` |

---

### Task 1: Shared picture, card, grid and note

**Files:**
- Create: `reference_picture.dart`, `widgets/reference_card.dart`, `widgets/equal_height_grid.dart`, `widgets/reference_briefing_note.dart` (all under `lib/features/training/presentation/`)
- Modify: `lib/core/theme/app_colors.dart`, `widgets/signal_card.dart`, `widgets/signal_group_grid.dart`, `pages/hand_signals_page.dart`
- Test: `test/features/training/presentation/widgets/reference_card_test.dart`, `test/features/training/presentation/widgets/equal_height_grid_test.dart`

**Interfaces:**
- Produces:
  - `enum PictureBacking { none, light, dark }`
  - `sealed class ReferencePicture` with `final class AssetPicture extends ReferencePicture { const AssetPicture(String path, {BoxFit fit = BoxFit.contain, PictureBacking backing = PictureBacking.none}); }`
  - `ReferenceCard({Key? key, required ReferencePicture picture, required double frameAspectRatio, required String title, required List<String> lines})`. Title in `titleSmall`; first line `bodySmall` on surface; later lines `bodySmall` in `onSurfaceVariant`. Backing box keyed `ValueKey('reference_picture_backing')`.
  - `EqualHeightGrid({Key? key, required List<Widget> children, double maxChildWidth = 220})`
  - `ReferenceBriefingNote({Key? key, required String text})`
  - `AppColors.artworkPlate` (white) and `AppColors.nightArtworkPlate` (near black)

- [ ] **Step 1: Write the failing tests.** Take the grid tests from the parked branch (`git show ericgriffin/training-reference-ideas-5964a5:test/features/training/presentation/widgets/procedure_widgets_test.dart`, the `tiles in a row share the tallest one's height` and `the grid puts two in a row on a phone, more on desktop` cases) into `equal_height_grid_test.dart`, using plain `Text` cells. In `reference_card_test.dart`:
  - `a 3:2 frame shows the whole picture`: `AspectRatio` under the card has `aspectRatio == 1.5`; its `Image` has `fit == BoxFit.contain`.
  - `a light backing stays light in dark mode`: under `ThemeData.dark()`, the `reference_picture_backing` box's colour is `AppColors.artworkPlate`, with an outline from `colorScheme.outlineVariant`.
  - `a dark backing is the night plate`: colour `AppColors.nightArtworkPlate`.
  - `no backing draws no plate`: no `reference_picture_backing` box.
  - `a picture that fails keeps its frame`: an unknown asset path leaves the `AspectRatio` at its ratio with a `surfaceContainerHighest` fill.
  - `reads as one node`: `getSemantics(find.byType(ReferenceCard)).getSemanticsData().label` contains the title and each line in order, and the image adds nothing.
- [ ] **Step 2: Run them; expect compile failure (types missing).** `flutter test test/features/training/presentation/widgets/reference_card_test.dart test/features/training/presentation/widgets/equal_height_grid_test.dart`
- [ ] **Step 3: Implement.** Grid: the parked branch's `equal_height_grid.dart` without `minChildWidth`. Card: `SignalCard`'s layout, generalised. `SignalCard` becomes `ReferenceCard(picture: AssetPicture(entry.assetPath, fit: BoxFit.cover), frameAspectRatio: 1, title: name, lines: [how, means])`; `SignalGroupGrid` wraps `EqualHeightGrid(maxChildWidth: kSignalCardMaxWidth, ...)` with the existing card keys; `HandSignalsPage` uses `ReferenceBriefingNote` and drops `_BriefingNote`.
- [ ] **Step 4: Run the two new files plus every Hand signals file in Global Constraints; expect all pass.**
- [ ] **Step 5: Commit** `feat(training): shared reference card, picture and grid`.

### Task 2: Flag catalogue, artwork and credits

**Files:**
- Create: `lib/features/training/domain/flag_catalogue.dart`, `assets/flags/<id>.png` (14), `assets/licenses/flag_illustrations.txt`, `lib/features/training/presentation/flag_illustration_attribution.dart`
- Modify: `pubspec.yaml` (add `- assets/flags/` after `- assets/signals/`), `lib/core/bootstrap/bootstrap_shared.dart` (register beside `SignalIllustrationAttribution`)
- Test: `test/features/training/domain/flag_catalogue_test.dart`, `test/features/training/presentation/flag_illustration_attribution_test.dart`

**Interfaces:**
- Produces:
  - `enum FlagGroup { diveFlags, boatSignals, codeFlags, beachFlags }`
  - `class FlagEntry { const FlagEntry(this.id, this.group, {this.regional = false, this.seenAtNight = false}); String get assetPath => 'assets/flags/$id.png'; }`
  - `kFlagCatalogue`, in this order: `alpha`, `diver_down` (regional); `day_shape`, `night_lights` (seenAtNight); `oscar`, `victor`, `whiskey`, `november_charlie`; `beach_red_yellow`, `beach_red`, `beach_double_red`, `beach_yellow`, `beach_chequered`, `beach_purple` (all six regional)
  - `List<FlagEntry> flagsIn(FlagGroup group)`
  - `FlagIllustrationAttribution.packageName` and `.registerLicense()`, as `SignalIllustrationAttribution`

- [ ] **Step 1: Write the failing tests.**
  - `catalogue lists 14 entries in group order with unique ids`.
  - `regional is exactly diver_down and the six beach flags`.
  - `seenAtNight is exactly night_lights`.
  - `every entry has a registered PNG at least 300 px on its long side` (reuse the `_pngSize` reader from `signal_catalogue_test.dart`).
  - Attribution: `registers the credits for the flag artwork` (text contains `Training > Reference > Flags and shapes` and each source file's licence).
- [ ] **Step 2: Run; expect compile failure.**
- [ ] **Step 3: Source the artwork. Stop: ask the user before downloading**, listing each file, its Commons page and size. Code flags from Commons' `ICS Alpha.svg`, `ICS Oscar.svg`, `ICS Victor.svg`, `ICS Whiskey.svg`, `ICS November.svg` and `ICS Charlie.svg`. Take Commons' rendered PNG thumbnail of each (the app has no SVG support). Check each file page's licence and compare against the ICS construction (Alpha's swallowtail, November's 4 by 4 checks). `november_charlie.png` is N stacked above C. Find the diver-down flag, beach flags, the day shape and the night lights on Commons. **Stop: any picture not from a licensed file, or composed beyond stacking, is shown to the user before it is committed.** Resize to 600 px on the long side and run pngquant. Write the credit file in `signal_illustrations.txt`'s format.
- [ ] **Step 4: Implement the catalogue and attribution; run the two test files; expect pass.**
- [ ] **Step 5: Commit** `feat(training): flag catalogue, artwork and credits`.

### Task 3: Words for the flags

**Files:**
- Create: `lib/features/training/presentation/flag_strings.dart`
- Modify: all 12 `lib/l10n/arb/app_<locale>.arb`, then the generated `app_localizations*.dart`
- Test: `test/features/training/presentation/flag_strings_test.dart`

**Interfaces:**
- Consumes: `FlagEntry`, `FlagGroup` (Task 2)
- Produces:
  - `typedef FlagText = ({String name, String means, String? where});`
  - `FlagText flagText(AppLocalizations l10n, FlagEntry entry)`: record switch on `entry.id`; an unknown id throws `ArgumentError`
  - `String flagGroupTitle(AppLocalizations l10n, FlagGroup group)`
  - Keys:
    - Topic: `training_reference_flags_title`, `training_reference_flags_subtitle`
    - Page: `training_flags_briefingNote`, `training_flags_sources`
    - Groups: `training_flags_group_<diveFlags|boatSignals|codeFlags|beachFlags>`
    - Entries: `training_flags_<camelId>_name` and `_means`, plus `_where` for regional entries only

- [ ] **Step 1: Write the failing tests.**
  - `every flag and group has its words in <locale>` (loop over `supportedLocales`).
  - `where is set exactly for regional entries`.
  - `other languages are translated, not English fallbacks` (means and where).
  - `code flag names keep their Latin letter`: alpha contains `A`, oscar `O`, victor `V`, whiskey `W`, november_charlie both `N` and `C`, in every locale.
  - `no figure with a unit in any flag string`.
  - `an id the catalogue lacks is an error`.
  - `sources line names every source`: en contains `International Code of Signals`, `COLREGS`, `RNLI` and `United States Lifesaving Association`.
- [ ] **Step 2: Run; expect compile failure.**
- [ ] **Step 3: Add the English copy below to `app_en.arb`, each with an `@description`.** Translate into the other 11 locales. The credit half of `training_flags_sources` follows the licences found in Task 2. Run `flutter gen-l10n`.

| Key part | English |
|---|---|
| reference title / subtitle | Flags and shapes / Dive, boat and beach flags, and dive boat signals |
| briefingNote | Learn to recognise them here, but on the day follow local rules and the lifeguards. Beach flags differ by country. |
| sources | Sources: International Code of Signals, COLREGS Rule 27, RNLI and United States Lifesaving Association. Artwork: (per Task 2 licences). |
| groups | Dive flags / Dive boat signals / Code flags / Beach flags |
| alpha | Code flag A (Alpha) / I have a diver down; keep well clear at slow speed. A small dive boat flies a rigid copy. |
| diverDown | Diver-down flag / Divers in the water nearby; keep clear and slow down. / North America and some other countries, often on a float |
| dayShape | Ball, diamond, ball / By day: a vessel that cannot easily manoeuvre, such as one with divers down. Keep clear. |
| nightLights | Red, white, red lights / By night: the same as ball, diamond, ball. Keep clear. |
| oscar / victor / whiskey | O (Oscar) / Man overboard; V (Victor) / I require assistance (not distress); W (Whiskey) / I require medical assistance |
| novemberCharlie | N over C (November, Charlie) / I am in distress and require immediate assistance |
| beachRedYellow | Red and yellow / Lifeguarded area: the safest place to swim. Flown in pairs at its edges. / UK, Australia and the US |
| beachRed | Red / Danger: do not enter the water (UK). High hazard from surf or currents (US). / Meaning differs by country |
| beachDoubleRed | Double red / Water closed to the public / US |
| beachYellow | Yellow / Medium hazard: take care in the water / US and others |
| beachChequered | Black and white chequered / Zone for surfboards and other craft: swimmers stay out / UK and others |
| beachPurple | Purple / Dangerous marine life such as jellyfish or stingrays, not sharks / US |

If a free source disagrees with a row, narrow its where line (spec, Content). Note any entry dropped for the PR.

- [ ] **Step 4: Implement `flag_strings.dart`; run the test file; expect pass.**
- [ ] **Step 5: Commit** `feat(training): words for the flags and shapes topic`.

### Task 4: The Flags and shapes page

**Files:**
- Create: `lib/features/training/presentation/flag_pictures.dart`, `lib/features/training/presentation/pages/flags_page.dart`
- Modify: `lib/features/training/presentation/reference_topics.dart`
- Test: `test/features/training/presentation/pages/flags_page_test.dart`, and `reference_page_test.dart` (one new case)

**Interfaces:**
- Consumes: Tasks 1 to 3
- Produces:
  - `ReferencePicture flagPicture(FlagEntry e)`: `AssetPicture(e.assetPath, backing: e.seenAtNight ? PictureBacking.dark : PictureBacking.light)`
  - `double flagFrameAspectRatio(FlagGroup g)`: `boatSignals` gives 3 / 4; the others 3 / 2
  - `FlagsPage({Key? key, bool embedded = false})`, with scroll key `ValueKey('flags_list')` and cards keyed `ValueKey('flag_card_<id>')`
  - `ReferenceTopic.flags('flags-and-shapes', Icons.flag_outlined)`, after `handSignals`, with arms in the title, subtitle and page switches

- [ ] **Step 1: Write the failing tests** in `flags_page_test.dart` (pump helper as in `hand_signals_page_test.dart`):
  - `shows the note first, then the four groups in order, then the sources line`.
  - `a card for every entry with its name and meaning; a where line only on regional entries`.
  - `code and beach flags sit in a 3:2 frame, boat signals in a 3:4 frame`.
  - `night lights sit on the night plate, flags on the light plate, in dark mode`.
  - `cards in a row start their text level`: the top of each card's title `Text` in the boat signals row is equal.
  - `phone at text scale 2 in German lays out without overflow`.
  - `Arabic lays out right to left`: a card's text is right-aligned and the code letter is still found.
  - `on its own page: an app bar titled Flags and shapes`.
  - `in the desktop pane: a pane header titled Flags and shapes`.

  In `reference_page_test.dart`: `Flags and shapes is listed after Hand signals`.
- [ ] **Step 2: Run; expect compile failure.**
- [ ] **Step 3: Implement.** `FlagsPage` mirrors `HandSignalsPage`: `ReferenceBriefingNote`, a heading per group with `EqualHeightGrid` of `ReferenceCard` (lines: means, then where if set), and the sources line closing the list.
- [ ] **Step 4: Run `flags_page_test.dart`, `reference_page_test.dart` and `hand_signals_page_test.dart`; expect all pass.** Then `dart analyze lib/features/training test/features/training`.
- [ ] **Step 5: Commit** `feat(training): Flags and shapes topic page`.

### Task 5: Ship

- [ ] **Step 1: Stop: ask the user before opening anything.** Ask to open the issue "Training Reference: Flags and shapes" and the PR. The PR body says `Closes #<new>` and `Refs #5864`.
- [ ] **Step 2:** `dart format .`, then re-fetch main and rebase.
- [ ] **Step 3: Screenshots, new screen only.** Capture with headless widget renders using real fonts, never a dev build:
  - the Reference list with the new row
  - the page on a phone, in light and dark
  - the page in the desktop split

  Upload them to the project's current secret gist (re-list first).
- [ ] **Step 4:** Push, open the PR, embed the images, and bind the PR.
