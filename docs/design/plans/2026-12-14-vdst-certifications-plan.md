# VDST certifications and per-credential card numbers

## Goal

1. Give VDST (Verband Deutscher Sporttaucher) its own course list. Today
   `CertificationAgency.vdst` exists (name, CMAS group, logo), but it has no
   ladder and borrows the CMAS stars through `_borrowedLadder`.
2. Let a diver store the CMAS number of a VDST card. Every core VDST grade
   includes a CMAS brevet: one course gives two brevets (GDL and CMAS), and
   since 2025 the VDST app shows them as two digital brevets with their own
   numbers. The same need exists for FFESSM, the other CMAS federations, and
   any dual-agency card.

## What exists

- `Certification.additionalCredentials` (`List<CertificationCredential>`,
  JSON text column `additional_credentials`, v199) already models "one card,
  several agency + level pairs", for example FFESSM N1 + CMAS 1 star. The
  editor offers "Add recognition"; the detail page and the e-card show
  "Also recognized".
- `CertificationCredential` holds `agency` and `level` only. The only card
  number is `Certification.cardNumber`, the primary credential's number.
- Nothing adds a credential automatically from a level.

So the model already fits a VDST card. Two parts are missing: a number per
extra credential, and a default CMAS credential when the diver picks a VDST
grade.

## Design

### A. Per-credential card number (generic, PR 1)

Store the numbers of extra credentials in a new nullable column, not inside
the existing JSON.

- New column `credential_card_numbers` on `certifications`: JSON object keyed
  by agency id, for example `{"cmas":"GER/F00-123456"}`. Free text, no format
  validation (the CMAS and GDL number formats are not documented in public).
- Entity: `Certification.credentialCardNumbers` (`Map<String, String>`), a
  `cardNumberFor(agencyId)` helper that returns `cardNumber` for the primary
  agency, `copyWith`, `props`.

Why a separate column and not a `cardNumber` key inside
`additional_credentials`:

- Builds older than this change re-encode `additional_credentials` from
  entities on every save, so they drop an unknown key. Sync then publishes
  the stripped JSON, and `overlayOntoLocal` applies it on newer devices: the
  number is lost with no warning. Raising `minimumCompatibleSchemaVersion`
  does not stop this, because newer devices still apply payloads from older
  ones.
- An older build does not send a column it does not know, and
  `overlayOntoLocal` keeps the local value for a key the remote omits. The
  number survives.
- Keyed by agency id, not list index, so an older build that removes or
  reorders a credential cannot shift a number to the wrong credential. A
  number for an agency the card no longer lists is ignored on display and
  removed on the next save from a new build.

Rejected alternative: a JSON key plus a special merge rule in
`overlayOntoLocal`. It cannot tell "older build stripped the number" from
"user cleared the number" without an extra marker.

Touch points:

- Table `buddy_tables.dart`, migration rung, `currentSchemaVersion` +1,
  migration test.
- `certification_repository.dart`: metadata select list, create, update,
  both decode paths.
- Editor `certification_card_editors.dart`: an optional "Card number" field
  in each credential row after the first. The existing single field stays
  the primary number. When row 0 is removed and row 1 becomes primary, its
  number moves into `cardNumber`. `setCredentialAgency` moves the number to
  the new agency key.
- `certification_edit_fields.dart`: a field binding for the map, so the
  editor's change detection sees a number-only edit.
- Display: detail page "Also recognized" lines show the number (copyable),
  e-card front, `certification_title_l10n.dart` is unchanged (titles carry
  no numbers).
- Search (`certification_repository.dart` search): also match the extra
  numbers.
- Sync: column-level LWW as today; register the field in
  `people_planning_fields.dart` as `FieldKind.opaque`.
- Agent access: `training_documents.dart` read, `certification_writes.dart`
  write, `sql_column_notes`.
- Buddy card share codec, UDDF, CSV, PDF: out of scope (they carry the
  primary number only, as now). Note it in a follow-up issue.

### B. VDST course list (PR 2)

New `CertificationLevel` values, prefix `vdst`. Display names are VDST's own
names, kept untranslated (add them to `test/l10n/kept_english_values.dart`).
VDST prints both the DTSA and the GDL name; the display name shows both, for
example `DTSA* / GDL* Sports Diver`, because older cards show only DTSA.

Ladder (`_vdstLadder`, rank order), with the CMAS credential each implies:

| Value | Display name | Implied CMAS level |
|---|---|---|
| `vdstGrundtauchschein` | DTSA Grundtauchschein / GDL Pool Diver | none |
| `vdstBasic` | DTSA Basic / GDL Basic Diver | none (CMAS Introductory Scuba Experience has no built-in) |
| `vdstDtsa1` | DTSA* / GDL* Sports Diver | `cmas1StarDiver` |
| `vdstDtsa2` | DTSA** / GDL** Advanced Sports Diver | `cmas2StarDiver` |
| `vdstDtsa3` | DTSA*** / GDL*** Dive Leader | `cmas3StarDiver` |
| `vdstDtsa4` | DTSA**** / GDL**** Experienced Diver | `cmas4StarDiver` |
| `vdstAssistantInstructor` | VDST Assistenztauchlehrer / GDL Assistant Instructor | none |
| `vdstTl1` | VDST Tauchlehrer* (TL1) / GDL Instructor* | `cmas1StarInstructor` |
| `vdstTl2` | VDST Tauchlehrer** (TL2) / GDL Instructor** | `cmas2StarInstructor` |
| `vdstTl3` | VDST Tauchlehrer*** (TL3) / GDL Instructor Trainer | `cmas3StarInstructor` |
| `vdstTl4` | VDST Tauchlehrer**** (TL4) / GDL Course Director | none (CMAS M4 is a separate appointment) |

Flags: TL1-TL4 are `isInstructorLevel`; DTSA***, the assistant instructor
and TL1-TL4 are `isProfessionalLevel`.

Specialties (`_vdstSpecialties`, replace the shared pool as TDI and IART
do), grouped by a `VdstCourseCategory` (gas, rebreather, specialty courses):

- Gas and tec: Nitrox* (implies CMAS `nitrox`), Nitrox** (`advancedNitrox`),
  Nitrox*** / Accelerated Decompression, TEC Basic, Trimix* (`trimix`),
  Trimix** (`advancedTrimix`), Gasmischer* and **, Sidemount Taucher*
  (`sidemount`).
- Rebreather: SCR REC, CCR Basic, CCR REC, CCR Normoxic Trimix, CCR Advanced
  Trimix (each implies CMAS `rebreather`).
- Specialty courses (AK/SK): Orientierung, Tauchsicherheit und Rettung
  (`rescue`), Nachttauchen, Trockentauchen, Strömungstauchen, Wracktauchen
  (`wreck`), Meeresgrotten / Cavern (`cavern`), Eistauchen, Scooter,
  Gruppenführung, Tiefer Tauchen. Others stay out; a diver adds them as a
  custom level.

Implied CMAS credential:

- `CertificationLevel.impliedCredential` returns a
  `CertificationCredential(agency: cmas, level: ...)` or null. A static map
  in a new `vdst_cmas_equivalents.dart`, so the enum file stays under 800
  lines (it is at 540 and gains about 45 values).
- Editor: when the primary row is set to a VDST level with an implied CMAS
  level, the editor adds a CMAS row, or updates the level of a CMAS row it
  added before. It never changes a CMAS row the diver edited, and the diver
  can remove it. New certifications only: existing rows are not migrated.
- The mechanism is generic. Later, FFESSM N1-N3 and the other CMAS
  federations can declare their own equivalents.

Other changes in PR 2:

- `ladderFor` / `specialtiesFor` branches for `vdst`.
- Currency: a `vdst_refresher` rule over the DTSA ladder, and `vdst` leaves
  the `more_agencies_refresher` list (`certification_currency_tables.dart`).
  Update the built-in rule counts in the currency tests.
- `certification_level_display.dart`, `certification_agency_edit_page.dart`
  (category sections), `certification_level_dropdown_items.dart`.
- Tests: levels, implied credential, editor auto-add and no overwrite,
  category grouping, currency seed.

## Out of scope / open questions

- Youth grades (KTSA Bronze/Silber/Gold, Otter/Robbe). They map to CMAS
  Bronze/Silver/Gold Diver, which have no built-in CMAS level. Proposed as a
  follow-up with new CMAS junior levels.
- Adult legacy names Bronze/Silber/Gold for DTSA*-***: only indirect
  evidence (forums, old book titles). Not added until confirmed; the display
  name keeps the DTSA star form, which is on all cards since 2009.
- Freediving (Apnoe) grades: no other agency has them; out of scope.
- DOSB Trainer C/B licences: not diving certifications of VDST; out of scope.

## Sources

VDST rulebooks, status 01.01.2026, from https://www.vdst.de/ausbildung/ordnungen/:
DTSA-Ordnung, KTSA-Ordnung, Spezialkurs-Ordnung, Prüferordnung, and the
Änderungsspiegel zum 01.01.2026. GDL launch press release 01/2021.

## PRs and issues

Issue #5734 (PR 1, per-credential card numbers, no VDST content) and
issue #5735 (PR 2, the VDST course list with implied CMAS credentials).
