# Log a service on an unlocked page Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** While an item page is unlocked, the closed Service history card offers Add and each clock row on the closed Service clocks card offers Log, both holding the new service record in the page's sitting.

**Architecture:** Both closed cards already receive the page's sitting as `shown:` (non-null only while unlocked). They gain a button that opens the existing dialog and calls `holdServiceRecord(sitting, record)`, gated on the sitting being live and having read its service records.

**Tech Stack:** Flutter, Riverpod, the unified editing `EditSession` held lists.

**Spec:** `docs/design/specs/2026-12-05-log-service-on-unlocked-page-design.md`

## Global Constraints

- Nothing is written until the page's Save; the closed card stays closed.
- No action on a locked page (`shown == null`), a disposed or frozen sitting, or before `gearItemServiceRecordsList.current(sitting) != null`.
- Editing and deleting records, and editing, pausing, resuming and removing clocks, stay in the open editors.
- New strings in all 12 ARB files; UI colours and spacing from `docs/developer/ui-conventions.md`.

## Review Focus

- A sitting that is frozen (Save in progress): no button, so a record cannot be held mid-write.
- Locking after an Add on the closed card: the button and the held row go with the sitting.
- Records not yet read (sitting just started): no button rather than a dead tap.
- Paused and unconfigured clock rows get Log too (the open editor offers it on every row).
- Narrow phone width: the Log button must not squeeze a long kind name or trigger lines off the row.

---

### Task 1: Add on the closed Service history card

**Files:**
- Modify: `lib/features/equipment/presentation/widgets/service_history_section.dart` (`_canAct`, `_showAddServiceDialog`, class doc)
- Test: `test/features/equipment/presentation/widgets/service_history_section_test.dart`

**Interfaces:**
- Produces: `bool canHoldServiceRecord(EditSession<EquipmentItem>? sitting)` in `lib/features/equipment/presentation/editing/gear_item_service_sitting.dart`: true when sitting is non-null, not disposed, not frozen, and its service records are read.

- [ ] **Step 1: Write failing tests**
  - `closed card in a live sitting shows Add, and its Save holds the record`: pump with `shown: session` (records loaded), tap `equipment_service_addButton`, fill and save the dialog; expect the new row shown, `gearItemServiceRecordsList.isChanged(session)` true, and no row in the `service_records` table.
  - `closed card with no sitting shows no Add` (`shown: null`).
  - `closed card in a frozen sitting shows no Add` (`session.freeze()`).
  - `closed card before records are read shows no Add`.
- [ ] **Step 2: Run them, expect the Add-visible tests to FAIL**
  Run: `flutter test test/features/equipment/presentation/widgets/service_history_section_test.dart`
- [ ] **Step 3: Implement** `canHoldServiceRecord`; `_canAct` becomes `canHoldServiceRecord(widget.editing ?? widget.shown)`; the add dialog holds into that same sitting. Edit and delete stay gated on `widget.editing`.
- [ ] **Step 4: Run the test file, expect PASS**
- [ ] **Step 5: Commit** `feat(equipment): add a service from the closed Service history card`

### Task 2: Log on each clock row of the closed Service clocks card

**Files:**
- Modify: `lib/features/equipment/presentation/widgets/service_clocks_card.dart`
- Modify: all 12 `lib/l10n/arb/app_*.arb` (key `equipment_serviceClocks_logButton`, next to `equipment_serviceClocks_logService`), then regenerate l10n
- Test: `test/features/equipment/presentation/widgets/service_clocks_card_sitting_test.dart`

**Interfaces:**
- Consumes: `canHoldServiceRecord` (Task 1), `showLogServiceDialog(context, ref, equipmentId:, serviceKindId:, onHold:)`, `holdServiceRecord`.

- [ ] **Step 1: Write failing tests**
  - `a live sitting gives every clock row a Log button that holds a record of that clock's kind`: rows evaluated, paused and unconfigured each find a button keyed `ValueKey('service-clock-log-<scheduleId>')`; tapping the evaluated row's opens the dialog with the kind preselected; saving holds one record with `serviceKindId == 'k-annual'` and writes nothing.
  - `no sitting, or a frozen one, shows no Log button`.
- [ ] **Step 2: Run, expect FAIL**
- [ ] **Step 3: Implement** a compact `TextButton.icon` under each row's subtitle lines (not `trailing`: it squeezed long German names) (icon `Icons.build_outlined`, label `equipment_serviceClocks_logButton`, tooltip `equipment_serviceClocks_logService`) on each `ListTile`, shown when `canHoldServiceRecord(shown)`. Strings: en Log, ar تسجيل, de Erfassen, es Registrar, fr Enregistrer, he רישום, hu Rögzítés, it Registra, ja 記録, nl Registreren, pt Registrar, zh 记录. Update the class doc (it no longer "offers no action").
- [ ] **Step 4: Run the test file and the clocks card tests that pump this widget, expect PASS**
- [ ] **Step 5: Commit** `feat(equipment): log a service from a closed Service clocks row`
