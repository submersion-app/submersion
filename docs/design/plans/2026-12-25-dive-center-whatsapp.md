# Dive Center WhatsApp Number Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A dive center holds a WhatsApp number, and tapping it opens a chat.

**Architecture:** One nullable synced column, `dive_centers.whatsapp`, carried
everywhere `phone` is. One pure function turns the stored text into a link, on
top of the existing `phoneUri`. The page opens it through the link launcher the
dive site page already uses.

**Tech Stack:** Flutter, Drift, Riverpod, url_launcher.

**Spec:** [design](../specs/2026-12-25-dive-center-whatsapp-design.md)

## Global Constraints

- Schema v650; the sync floor moves to 650.
- A number is stored as typed; nothing typed in the field blocks a save.
- Links open over https, on `wa.me` or `whatsapp.com` only.
- Every string is translated into all 11 other locales.
- Run only the test files written or changed, by path.

## Review Focus

1. A number pasted with invisible direction marks or no-break spaces still opens (Task 1).
2. Two numbers in the field ("+62 812... / +62 813...") must not run together into a stranger's number (Task 1).
3. A look-alike host (`wa.me.example.com`, `user@wa.me`) is not opened as a WhatsApp link (Task 1).
4. The button and note fit a 360 px phone at 2x text, in a long language (Task 3).
5. An older peer's edit arriving without the column leaves the number alone (Task 2).

---

### Task 1: The link

**Files:** Create `lib/core/util/whatsapp_uri.dart`; test `test/core/util/whatsapp_uri_test.dart`.

**Interfaces:** Consumes `Uri phoneUri(String)`. Produces `Uri? whatsAppUri(String text)`.

- [ ] Write the failing test, one case per row:

| Input | Expected |
| --- | --- |
| `+62 812-3456-7890`, `0062 812 3456 7890`, `(+62) 812 3456 7890` | `https://wa.me/6281234567890` |
| `+49 (0) 171 1234567` | `https://wa.me/491711234567` |
| `U+202A` + `+62 812` + `U+00A0` + `3456 7890` + `U+202C` | `https://wa.me/6281234567890` |
| `https://wa.me/6281234567890`, `http://wa.me/6281234567890`, `wa.me/6281234567890` | `https://wa.me/6281234567890` |
| `https://api.whatsapp.com/send?phone=6281234567890` | the same |
| `0812 3456 7890`, `6281234567890`, `+0812 3456 7890`, `+62 81`, blank, `ask at the desk` | null |
| `+62 812 3456 7890 / +62 813 3456 7890` | null |
| `https://wa.me.example.com/1`, `https://x@evil.example/wa.me`, `https://u:p@wa.me/1` | null |

- [ ] Run it: fails to compile.
- [ ] Implement. A link is text whose host, once parsed with an https scheme, is `wa.me`, `whatsapp.com` or a subdomain, with no user info. Anything else goes through `phoneUri`: the digits after `+` or `00`, 7 to 15 of them (E.164), not starting with 0.
- [ ] Run it: passes. Commit `feat(dive-centers): build a WhatsApp link from a number`.

### Task 2: Storage

**Files:** Modify `site_tables.dart`, `database.dart` (version, floor, ladder list), `rungs_v454_onward.dart`, `before_open_child_columns.dart`, `helpers/site_migrations.dart`, `dive_center.dart`, `dive_center_repository.dart`, `dive_center_edit_fields.dart`, `dive_repository_impl.dart` (both center reads), `sql_column_notes.generated.dart` (via `dart run tool/generate_sql_column_notes.dart`). Tests: create `test/core/database/migration_v650_dive_center_whatsapp_test.dart`; extend the entity, repository, edit-field, edit-save census and `cross_version_roundtrip_test.dart` tests.

**Interfaces:** Produces `DiveCenter.whatsapp` (`String?`, in the constructor, `copyWith` and `props`), `diveCenterWhatsappField` (id `whatsapp`, Contact card), `_assertDiveCenterWhatsappColumn()`.

- [ ] Failing tests: v650 in the ladder; upgrade adds a null column and keeps `phone`; the column comes back in `beforeOpen` on a database stamped 650 without it; upgraded equals fresh; repository create and update round trip the number and clear it; the field trims and stores blank as none; a peer edit without the key keeps it.
- [ ] Run: fail. Implement, run codegen and the notes generator. Run: pass.
- [ ] Commit `feat(dive-centers): store a WhatsApp number`.

### Task 3: Editor and page

**Files:** Modify `dive_center_contact_card_editor.dart`, `dive_center_edit_cards.dart` (`isEmpty`), `dive_center_detail_page.dart`, `mdi_icons.dart` (`whatsapp`, `0xf05a3`), all `app_*.arb`. Tests: create `dive_center_contact_card_editor_test.dart` and `dive_center_detail_page_whatsapp_test.dart`.

**Interfaces:** Consumes Tasks 1 and 2, `openSiteLink`, `siteLinkLauncherProvider`. Strings, in English:

| Key | Value |
| --- | --- |
| `diveCenters_label_whatsapp` | WhatsApp |
| `diveCenters_whatsapp_hint` | Include the country code, such as +62 |
| `diveCenters_whatsapp_sameAsPhone` | Same as phone |
| `diveCenters_whatsapp_needsCountryCode` | WhatsApp needs the full number with its country code, such as +62 812 3456 7890 |

- [ ] Failing editor tests: typing sets the field; **Same as phone** shows only while WhatsApp is blank and Phone is not, and copies the phone; a number without a country code does not block the card; everything fits at 360 px and 2x text in German.
- [ ] Failing page tests: a tile only when there is a number; a tap hands the launcher `https://wa.me/...`; a number with no country code opens nothing and shows the message; a refused launch says so; a long press copies; the phone tile still dials; a center with only a WhatsApp number shows the Contact card.
- [ ] Run: fail. Implement. Run: pass. Commit `feat(dive-centers): edit and open a WhatsApp number`.

### Task 4: Autofill and tables

**Files:** Modify `osm_place.dart`, `osm_place_reader.dart` (`contact:whatsapp`, then `whatsapp`), `dive_center_autofill.dart`, `dive_center_search_sheet.dart`, `dive_center_field.dart` (`whatsapp` after `phone`, width 130, min 80, not sortable, category `contact`), `center_table_editor_entity.dart`, `app_*.arb` (`enum_diveCenterField_whatsapp`, `..._short`). Tests: extend the matching files.

- [ ] Failing tests: tag order and first of a list; fills only when blank, and undo; the sheet names WhatsApp; the field's value, labels and category; the table editor edits, clears and keeps it.
- [ ] Run: fail. Implement. Run: pass. Commit `feat(dive-centers): WhatsApp in search and tables`.

### Task 5: UDDF, agents, conflicts, docs

**Files:** Modify `uddf_export_builders.dart` and `uddf_import_parsers.dart` (`<whatsapp>` after `<phone>`), `uddf_entity_importer.dart`, `site_documents.dart`, `center_writes.dart` (`whatsapp`, text, nullable, 200), `site_trip_fields.dart`, `docs/user/buddies-and-dive-centers.md`, `docs/developer/database.md`, `docs/developer/reference/entities.md`. Tests: create `uddf_dive_center_whatsapp_round_trip_test.dart`; extend `center_writes_test.dart`.

- [ ] Failing tests: a UDDF round trip keeps the number; an agent sets, clears, and otherwise keeps it.
- [ ] Run: fail. Implement. Run: pass. Commit `feat(dive-centers): WhatsApp in UDDF, agents and sync conflicts`.

### Task 6: Checks

- [ ] `dart format .`, `flutter analyze`, every changed test file by path, `python3.14 scripts/checks/check_docs_links.py`.
