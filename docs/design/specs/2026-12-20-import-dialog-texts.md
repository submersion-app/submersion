# Import dialog and guide: make the DiveMate import findable

Issues: #5945 (import dialog texts), #5946 (user guide)

Submersion reads a DiveMate logbook database directly, but neither the app
nor the guide said so. Both issues ship in one pull request, so the guide can
quote the dialog's new wording.

## Problem

- The File Import entry, its About text and the hint on the file selection
  step list only file formats. Someone moving from MacDive, Diving Log or
  DiveMate does not learn that Submersion reads those apps' logbook databases
  directly. Several translations are older than the English text and list
  even fewer formats (German: "CSV, UDDF, FIT und mehr").
- The import wizard's step indicator shows English labels in every language:
  every adapter passes a literal `label` to `WizardStepDef` (Select File,
  Confirm Source, Map Fields, Divers, Photos, Scan, Confirm, Download, Sign In,
  Fetch, Permissions, Date Range, Files).
- The file import wizard's title is the adapter's `displayName`
  (`'File Import'`), also English in every language.
- The source confirmation step shows `DetectionResult.description`
  ("Detected MacDive SQLite file"), built in English in the data layer.

## Changes

1. **Format texts.** `transfer_import_fileImportSubtitle`,
   `transfer_import_aboutContent` and
   `universalImport_description_supportedFormats` name the logbook databases
   of MacDive, Diving Log, DiveMate and Shearwater Cloud. The File Import row
   on the Transfer page (`transfer_section_importSubtitle`, one short line)
   adds "logbooks from other apps". All 12 languages get a fresh translation
   of the new English text. The web app shows a `...Web` variant of each of
   the four that names no databases (see the decisions).
2. **Step labels.** `WizardStepDef` gains an optional
   `localizedLabel: String Function(AppLocalizations l10n)`. The import
   wizard's step indicator uses it when set and falls back to `label`. Every
   import adapter sets it; `label` stays as the English name for logs and
   tests.
3. **Wizard title.** A small interface `LocalizedImportTitle` with
   `String localizedTitle(AppLocalizations l10n)`. `UniversalAdapter`
   implements it: the default display name becomes `universalImport_title`;
   a subclass with its own name (divelogs.de) keeps that name. The wizard's
   app bar and the running-import gate use it when the adapter implements it.
4. **Detection text.** A presentation helper builds the same sentence from
   `universalImport_detected_format` ("Detected {format} file") and
   `universalImport_detected_appFormat` ("Detected {app} {format} file"), with
   the existing rule that skips the app name when the format name already
   starts with it. `DetectionResult.description` stays for logs.
5. **User guide.** A new page `docs/user/how-to-move-from-divemate.md`,
   built like the Diving Log guide, listed in the sidebar, in
   `how-to-guides.md` and in the formats table of `import-export.md`.

## Decisions

- **Optional callback instead of changing `label` to a function.** Question:
  how does a data-layer adapter without a `BuildContext` name a step in the
  diver's language? Chosen: an optional `localizedLabel` callback that the
  wizard resolves with its own `context.l10n`. Rejected: turning `label` into
  `String Function(BuildContext)`, which would touch the setup wizard and
  every test fake for no gain. The setup wizard already builds its steps with
  a context and stays as it is.
- **Translate the other adapters' steps too.** The issue names only the file
  import's steps, but the dive computer, cloud, HealthKit and Suunto wizards
  share the same indicator and the same gap. Leaving them English would keep
  the problem the issue describes in half the wizards; the change per adapter
  is one line.
- **Two detections get a sentence of their own.** Confirm Source splices
  the format's name into the translated sentence, which suits the formats
  named after a product or an app. An unrecognised file ("Unknown") and a
  SQLite database the device could not tell apart ("SQLite Database") have
  generic English names, so each has its own translated sentence instead.
- **`displayName` stays English.** It is stored as the change log label and
  as the rule source label. A translated name stored at import time would
  stay in that language after the diver switches the app's language, so only
  the screens translate it. Rejected: adding a member to
  `ImportSourceAdapter`, which more than a dozen test fakes implement.
- **The web app lists only the file formats.** The databases cannot be read
  in the web app (`DeviceCapabilities.web.sqliteImport`), and that includes
  Shearwater Cloud, which the texts named before this change. So each of the
  four texts (the Transfer list's Import row, the File Import row's
  subtitle, the About card, the file selection line) has a `...Web` variant
  without them, picked by `ImportFormatsText` from the same capability the
  importer checks. The Import row's variant is its old wording, "CSV, UDDF
  files". The variants do not explain
  the limit: the web app already says so when such a file is picked, and the
  user guide (#5946) explains it.

## Decisions on the guide

- **DiveMate format first, DivingLog 5/6 only as a fallback.** A comparison
  of the exports of one real logbook showed that `DiveMate.ddb` is the only
  one that carries gear, gear sets, dive types, site regions and site and gear
  pictures; the DivingLog 5/6 `.sql` lacks gear and dive types, Subsurface
  XML and UDDF lose more. The guide names the fallbacks and what they lose,
  but does not walk through them.
- **The table shows what main imports today.** Gear sets, site and gear
  pictures and the diver's personal data do not come across, so the guide
  says what to redo by hand. The open DiveMate import fixes (#5956, #5964)
  add ascent warnings, buddies and computers and dive centers each once, gear
  weight and sets, the Deco tag, the diver profile and site and gear
  pictures; each of them updates the table when it lands, so the guide never
  promises more than the release it ships in.
- **Only DiveMate's own wording that was seen on a device is quoted.** The
  export dialog was seen in German only, so the guide describes the option
  that syncs pictures instead of quoting an English label it cannot verify.
- **The web app is a troubleshooting entry, not a step.** In the browser the
  file is reported as not yet supported, which suggests exporting UDDF or
  CSV; the guide says to use the app instead, since those formats lose most
  of the logbook.
- **Screenshots come from the test fixture**
  (`test/fixtures/divemate/build_divemate_ddb.dart`), never from a real
  logbook.

## Tests

- Import wizard step indicator shows the translated label (German locale).
- `UniversalAdapter.localizedTitle` returns the translated title for the
  default name and the given name otherwise.
- Detection text helper: format only, app plus format, app already in the
  format name.
