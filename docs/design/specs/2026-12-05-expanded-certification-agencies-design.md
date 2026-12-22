# Expanded certification agencies with groups (issue #1648)

## Intent

Divers certified by an agency the app does not know (IDDA, VDST, NOB, ISE,
UTD and many more) see their card filed under "Other", which reads as
dismissive of a credential they are proud of. Custom agencies (#3011) let a
diver type one in by hand, but the names are not ready to pick and nobody
finds that path first. This change grows the built-in list from 15 agencies
to roughly 80 and adds the five groups the issue proposes so the longer list
stays easy to search.

## Goals

- Every agency in the issue that can be confirmed is a real built-in: a
  stable id, synced, matched by UDDF and CSV import, usable in currency rules
  and agent access, exactly like FFESSM today.
- Agencies carry one or more groups: Recreational, Technical, CMAS, Other
  agencies, Legacy. IANTD is Recreational and Technical; FFESSM is CMAS.
- The agency field opens a searchable sheet with group chips.
- A diver who already made a custom agency with a new built-in's name can
  merge it into the built-in in one tap.

## Non-goals

- Logos for the new agencies. Sourcing and licensing about 65 trademarks is
  separate work; new agencies get a monogram plate.
- Per-agency certification ladders for the new agencies. Each borrows its
  group's list (below).
- Dive-centre affiliation chips. They are a separate list of short brand
  strings (`diveCenterAffiliationChoices`, including "SDI/TDI"), not agency
  ids, and 80 chips would not fit. Unchanged.
- Storing a group on a certification. The group is a property of the agency.

## Anti-goals

- Rewriting a diver's data without asking. No migration rung merges custom
  agencies automatically; a custom agency that shares a name may be a
  different organisation.
- Listing an agency that does not exist or never issued certifications.
- Translating agency names. Acronyms and full names are proper nouns and stay
  in their original language (Verband Deutscher Höhlentaucher).

## Constraints

- Ids are enum names stored as text, so a new value needs no migration. An
  older build shows a new id through `AgencyEntry.isSlugFallback`.
- `certification_enums.dart` is 425 lines and must stay under the 800-line
  guard; `certification_levels.dart` is 380.
- Colour, logo and ladder `switch`es over `CertificationAgency` are
  exhaustive today.
- UI colours, spacing and type come from `docs/developer/ui-conventions.md`.
- Every merge write is recorded for sync (`SyncRepository.markRecordPending`
  and `logDeletion`), or another device puts the old id back.
- Works for a diver with one certification and one with 60, on a phone and a
  desktop window.

## Approaches considered

1. **Grow the enum, details in a side file (chosen).** About 65 new
   `CertificationAgency` values; full name, groups and colour in a new
   `certification_agency_directory.dart`. Every consumer treats them as
   built-ins with no new branches. Cost: a long enum, and a later addition
   touches two files.
2. **A separate data table, enum unchanged.** `AgencyEntry` would gain a third
   kind; currency rules, conflict labels, agent access, the import resolver
   and the merge would each need a new branch. Rejected: two kinds of
   built-in forever.
3. **Seed shared custom agency rows.** Reuses custom machinery but puts about
   65 synced rows with random ids in every database; two devices upgrading
   apart would duplicate them, and the merge would have nothing to merge
   into. Rejected.

## Design

### Data

- `CertificationAgency` gains one value per confirmed agency, `lowerCamel`
  slug of the acronym (`idda`, `vdst`, `nssCds`, `kdpCmas`, `ymcaScuba`).
  `displayName` is the acronym as the agency writes it (`ProTec`,
  `NSS-CDS`, `TSVÖ`). Existing values keep their ids and order; new values go
  before `other`.
- `enum AgencyGroup { recreational, technical, cmas, otherAgencies, legacy }`
  with localised labels.
- `certification_agency_directory.dart` holds, per agency (existing ones
  included): full name, country or base (display only), and `Set<AgencyGroup>`.
  Exposed as extension getters on `CertificationAgency` (`fullName`,
  `groups`). DAN goes under Other agencies; existing agencies get groups per
  the issue's tables.
- Colour: agencies with their own brand colours keep them; new ones use a
  per-group colour pair through a default case, chosen from the theme
  conventions.
- `logoAsset` and `logoSize` return null for any agency without a bundled
  file, as they do for `other` today. Every place that shows a logo already
  handles null with the swatch or plate.
- Ladder: `CertificationLevelCatalog.ladderFor` keeps its explicit cases and
  gains a default by group: CMAS group gives `_cmasLadder`; Technical without
  Recreational gives `_techLadder`; anything else gives `_genericLadder`.
  `specialtiesFor` defaults the same way it does for `other`.

### List checking

The builder checks each issue entry against the agency's own site or a
reliable reference and leaves out any it cannot confirm currently issues, or
once issued, diving certifications. Duplicates across the issue's tables
become one agency with several groups. Every dropped entry is listed in the
PR description with the reason. Entries flagged for a closer look: ADS
(Japan), SCD (Swiss Cave Diving), ACDC.

### Picker sheet

`CertificationAgencyDropdown` keeps its signature and its look as a form
field (label, business icon, selected name). Tapping it opens a sheet, a
modal bottom sheet on a phone and a centred dialog on a wide window:

- Search field, matching acronym and full name, accent- and case-insensitive
  (reuse the app's text folding from `text_sort.dart`).
- Group chips: All, Recreational, Technical, CMAS, Other agencies, Legacy. One
  at a time; All is the default. Search and chip combine.
- Sections: "Your agencies" (visible custom agencies) first, then built-ins
  A to Z by display name, each row the acronym with the full name beneath.
  "Other" and "Add custom agency" stay last. An agency in two groups is one
  row under All and appears under each of its chips.
- The selected agency is marked. A stored agency the catalog does not offer
  still renders as the field's value, as today.
- Empty search result: a line saying nothing matches, with "Add custom
  agency" still reachable.

Users: the certification editor and the course editor (both already use
`CertificationAgencyDropdown`), and the currency rule editor in a
multi-select mode (below).

### Settings > Manage > Certification Agencies

The built-in section grows to about 80 rows, so the page gets the same
search field and group chips above the list. Custom agencies keep their own
section at the top.

### Merge into a built-in

- A custom agency "matches" a built-in when its trimmed name equals the
  built-in's `displayName` or enum name, case-insensitive (the rule
  `agencyNameTaken` already uses).
- Its page shows a "Now built in" banner naming the built-in. The owner sees
  "Switch to <name>"; a diver who sees a shared agency they do not own sees
  the banner without the action.
- The confirmation states how many certifications and courses move and that
  the custom agency is removed.
- One transaction in `CustomCertificationRepository`:
  1. Re-point every stored reference from the custom id to the built-in id:
     `certifications.agency`, `courses.agency`, buddy certification agency,
     currency rule agency sets, and any other column or JSON that holds an
     agency id (the builder enumerates them from the schema).
  2. Re-parent the agency's custom levels to the built-in id, so they stay
     available as custom certifications of the built-in.
  3. Delete the custom agency.
  4. Mark every changed row pending and log the deletion, then notify the
     sync event bus.
- Only the owner can merge (`CertificationNotOwnerException` otherwise).
- A shared agency moves every diver's records, not only the owner's: it is
  the same organisation, and the owner shared it. The confirmation names the
  other divers whose records move (decided with the maintainer). The custom
  agency is then deleted, so nothing is left dangling.
- A custom level whose name now clashes with a built-in level of the target
  agency is still moved; the builder picks how it is shown and says so.
- Until merged, the custom agency keeps appearing under "Your agencies".
- Renaming a matching custom agency keeps working: the name check skips the
  agency's own current name.

### Currency rule editor

`currency_rule_edit_dialog.dart` shows one `FilterChip` per agency today,
which becomes about 80. Instead it shows chips only for agencies the diver
holds a certification with, plus any the rule already includes, then an
"Add agency" chip that opens the picker sheet in a multi-select mode
(checkboxes, same search and group chips). Agencies added there join the
chip row. The "any agency" choice stays as it is.

### Known limits (accepted)

- An older build drops agency names it does not know when it re-saves a
  currency rule (`CurrencyScope.decodeAgencies`, `FieldCodec.enumSet`). This
  is true already for every agency added since that build, and released
  builds cannot be changed.
- A device that is offline during a merge can still write a certification
  under the deleted custom id; it then shows as "Unknown agency" through the
  existing fallback. No alias table is kept for this rare case.

### Import and export

- UDDF and CSV import already match any built-in by enum name or display
  name in `CertificationImportResolver`, so new names resolve without new
  code. A test pins one new agency.
- Export writes the enum name for built-ins, unchanged.

### Localisation

New strings: the five group labels, picker search hint, empty result line,
"Your agencies" (reuse the existing key if present), banner text, merge
action and confirmation. Agency names and full names are not localised.

## Left to the builder

- Exact per-group colours, within the UI conventions.
- Monogram plate styling, reusing the existing swatch or plate widget.
- Whether the sheet's sections are sticky headers.
- How a clashing custom level name is shown after a merge.
- File split so no file passes 800 lines.
