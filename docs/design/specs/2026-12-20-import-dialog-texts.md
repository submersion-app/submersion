# Import dialog: name app databases, translate step labels

Issue: #5945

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
   of MacDive, Diving Log, DiveMate and Shearwater Cloud. All 12 languages get
   a fresh translation of the new English text.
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
- **`displayName` stays English.** It is stored as the change log label and
  as the rule source label. A translated name stored at import time would
  stay in that language after the diver switches the app's language, so only
  the screens translate it. Rejected: adding a member to
  `ImportSourceAdapter`, which more than a dozen test fakes implement.
- **No mention of the browser limit in these texts.** The databases cannot be
  read in the web app (`DeviceCapabilities.web.sqliteImport`). The web app
  already says so when such a file is picked; repeating it in a one-line
  subtitle would crowd it. The user guide (#5946) explains it.

## Tests

- Import wizard step indicator shows the translated label (German locale).
- `UniversalAdapter.localizedTitle` returns the translated title for the
  default name and the given name otherwise.
- Detection text helper: format only, app plus format, app already in the
  format name.
