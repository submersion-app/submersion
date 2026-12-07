# Medical Clearance Doctor Label and Home Light Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, in this session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Label a medical clearance's issuer "Doctor", and add a Medical light to the home status row that speaks for the diver's own current clearance and opens it.

**Architecture:** A pure selector in `clearance_supersession.dart` picks the diver's own current clearance; a `currentMedicalClearanceProvider` feeds it into `DashboardGauges`; `buildHomeStatusLights` turns it into one light (new `HomeChipType.medical`) and drops the diver's own clearances from the Documents light. Presentation only: no schema, sync or migration change.

**Tech Stack:** Flutter, Riverpod, Drift (read only), ARB l10n (12 locales).

**Spec:** `docs/design/specs/2026-12-06-medical-clearance-home-light-design.md`

## Global Constraints

- No em-dashes in any code, comment, string or doc.
- Every new ARB key goes into all 12 locales (`app_en` plus ar, de, es, fr, he, hu, it, ja, nl, pt, zh), inserted beside its group's neighbouring key, never appended at the end. Run `flutter gen-l10n` after.
- `HomeChipType.medical` is appended last, after `nearby`, so stored hide keys never shift.
- Dates on the light go through `units.formatDate(...)` (the diver's date format).
- Run only the test files this plan touches, by path. Never a folder.
- `dart format .` and `flutter analyze` before each commit.

## Review Focus

1. A clearance filed under a buddy (owner kind `buddy`) must never drive the Medical light, and must still reach the Documents light. Task 1 and Task 3 test it.
2. An own clearance filed under a trip or dive (owner kind not personal, not buddy) is still the diver's own. Task 1 tests it.
3. A hidden Medical light must still show "Medical expired" as a safety light, and nothing else. Task 3 tests it.
4. The expiry day itself is "due", not expired (shared `documentExpiryStatus` rule): the light is amber on that day. Task 3 tests it.
5. A diver with only undated clearances still gets "Medical clearance on file" opening the newest created. Task 1 tests the selector.

---

### Task 1: Own current clearance selector and provider

**Files:**
- Modify: `lib/features/documents/domain/clearance_supersession.dart`
- Modify: `lib/features/documents/presentation/providers/document_providers.dart` (beside `attentionDocumentsProvider`)
- Test: `test/features/documents/domain/clearance_supersession_test.dart`

**Interfaces:**
- Produces: `Document? ownCurrentClearance(Iterable<Document> documents)` and `final currentMedicalClearanceProvider = FutureProvider<Document?>`.

- [ ] **Step 1: Write the failing tests** in a new `group('ownCurrentClearance', ...)`, using the file's `doc(...)` helper:
  - `'the latest own clearance, by expiry'`: `[doc('old', expiry: 2024-03), doc('new', expiry: 2027-03)]` gives id `'new'`.
  - `'a buddy clearance never counts'`: `[doc('mine', expiry: 2025-01), doc('theirs', expiry: 2030-01, owner: DocumentOwner(DocumentOwnerKind.buddy, 'b1'))]` gives `'mine'`; with only the buddy one it gives `null`.
  - `'a clearance filed under a trip is still the diver own'`: owner `DocumentOwner(DocumentOwnerKind.trip, 't1')`, expiry 2027, gives that id.
  - `'undated clearances fall back to the newest created'`: two clearances with no dates, created 2025 and 2026, give the 2026 one.
  - `'other document types and an empty list give null'`.
- [ ] **Step 2: Run** `flutter test test/features/documents/domain/clearance_supersession_test.dart`. Expected: FAIL, `ownCurrentClearance` undefined.
- [ ] **Step 3: Implement `ownCurrentClearance`**: keep medical clearances whose `clearanceHolder(d).buddyId == null`; return the `currentClearances(...)` value for that holder if any (there is one diver per call, so the map has at most one own entry); else the one with the latest `createdAt` (tie: higher id); else null.
- [ ] **Step 4: Add `currentMedicalClearanceProvider`** in `document_providers.dart`, shaped like `attentionDocumentsProvider`: watch `documentRepositoryProvider`, `ref.invalidateSelfWhen(repo.watchChanges())`, await `validatedCurrentDiverIdProvider.future`, null diver gives null, else `ownCurrentClearance(await repo.getMedicalClearancesForDiver(diverId))`.
- [ ] **Step 5: Run** the test file. Expected: PASS.
- [ ] **Step 6: Commit** `feat(documents): pick the diver's own current medical clearance`.

### Task 2: Doctor label

**Files:**
- Modify: `lib/features/documents/presentation/widgets/document_form_fields.dart:138-143`
- Modify: `lib/features/documents/presentation/widgets/document_details_panel.dart:212-219`
- Modify: all 12 `lib/l10n/arb/app_*.arb` (key after `documents_field_issuerInsurance`)
- Test: `test/features/documents/presentation/widgets/document_widgets_test.dart`

**Interfaces:**
- Produces: l10n key `documents_field_issuerMedical` = "Doctor" (fr "Médecin", de "Arzt", es "Médico", it "Medico", nl "Arts", pt "Médico", hu "Orvos", ja "医師", zh "医生", ar "الطبيب", he "רופא").

- [ ] **Step 1: Write the failing tests**:
  - In the form test file, `'a medical clearance names its issuer the doctor'`: pump `DocumentFormFields` with `DocumentType.medicalClearance` (same args as the insurance test); expect `find.text(l.documents_field_issuerMedical)` once and `find.text(l.documents_field_issuer)` nothing.
  - A details panel test: a medical clearance with `issuer: 'Dr Martin'` shows the `documents_field_issuerMedical` label and `'Dr Martin'`; follow how the file already pumps `DocumentDetailsPanel` (find it with grep), or add the smallest harness that matches its constructor.
- [ ] **Step 2: Add the ARB key** to all 12 locales, run `flutter gen-l10n`, then run the test file. Expected: FAIL on the label.
- [ ] **Step 3: Implement**: both widgets choose the label with a `switch (type)`: insurance gives `documents_field_issuerInsurance`, medicalClearance gives `documents_field_issuerMedical`, everything else `documents_field_issuer`.
- [ ] **Step 4: Run** the test file. Expected: PASS.
- [ ] **Step 5: Commit** `feat(documents): a medical clearance names its issuer the doctor`.

### Task 3: Medical home light

**Files:**
- Modify: `lib/features/dashboard/presentation/providers/gauge_providers.dart` (enum, `DashboardGauges`, `dashboardGaugesProvider`)
- Modify: `lib/features/dashboard/presentation/widgets/home_status_lights.dart` (after the insurance block; documents block filter)
- Modify: `lib/features/settings/presentation/pages/home_appearance_page.dart:111-127` (`chipName`)
- Modify: all 12 ARB files (dashboard keys after `dashboard_gauges_noInsurance`; settings key after `settings_homeChips_documents`)
- Modify: `test/features/dashboard/presentation/providers/dashboard_gauges_provider_test.dart` (override the new provider in `makeContainer`)
- Create: `test/features/dashboard/presentation/widgets/home_medical_light_test.dart`

**Interfaces:**
- Consumes: `currentMedicalClearanceProvider` (Task 1), `documentExpiryStatus`, `clearanceHolder`.
- Produces: `HomeChipType.medical`; `DashboardGauges.medicalClearance` (`Document?`, default null); l10n keys:
  - `dashboard_gauges_medicalOk`: "Medical valid to {date}"
  - `dashboard_gauges_medicalExpires`: "Medical expires {date}"
  - `dashboard_gauges_medicalExpired`: "Medical expired"
  - `dashboard_gauges_medicalOnFile`: "Medical clearance on file"
  - `settings_homeChips_medical`: "Medical clearance"

- [ ] **Step 1: Write the failing tests** in `home_medical_light_test.dart`, reusing the `_lights(tester, gauges, hidden:)` harness shape from `home_status_lights_test.dart`. Build clearances with expiry dates relative to `DateTime.now()` so the suite never dates out. Each test finds the light with `type == HomeChipType.medical`:
  - `'no clearance, no light'`: `medicalClearance: null` gives no medical light.
  - `'a valid clearance is green and names its expiry'`: expiry now + 400 days gives tone `ok` and label `l10n.dashboard_gauges_medicalOk(formatted)` (format through the same `UnitFormatter` the harness provides, or compare with `contains` on the year).
  - `'inside its reminder lead it turns amber'`: expiry now + 10 days (default lead 30) gives tone `warn`, label starts with the `medicalExpires` text.
  - `'the expiry day itself is amber, not red'`: expiry today gives `warn`.
  - `'an expired clearance is red and a safety light'`: expiry now - 1 day gives `alert`, `safety` true, label `medicalExpired`.
  - `'an undated clearance is on file'`: no expiry gives `ok`, label `medicalOnFile`.
  - `'hidden: only the expired light survives'`: `hidden: {'medical'}` gives no light for the valid one, and the safety light for the expired one.
  - `'tapping opens the clearance'`: invoke `onTap` inside a `MaterialApp.router` with a `GoRouter` that records the pushed location, expect `/documents/<id>`. (If a router harness is heavy, assert through a test `GoRouter` with routes `/` and `/documents/:id`.)
  - `'own clearances leave the Documents light, a buddy one stays'`: `attentionDocuments` holding an expired own clearance and nothing else gives no `HomeChipType.documents` light; holding an expired buddy clearance gives the documents light.
- [ ] **Step 2: Add the ARB keys** to all 12 locales (translations: fr "Médical valide jusqu'au {date}", "Médical expire le {date}", "Médical expiré", "Certificat médical enregistré", "Certificat médical"; other locales by the same pattern), run `flutter gen-l10n`, run the new test file. Expected: FAIL (no `medical` chip type).
- [ ] **Step 3: Implement**:
  - Append `medical` to `HomeChipType` with a doc comment citing #4994.
  - Add `medicalClearance` to `DashboardGauges`; in `dashboardGaugesProvider` read `ref.watch(currentMedicalClearanceProvider).valueOrNull` (not awaited, like documents).
  - In `buildHomeStatusLights`, after insurance: compute `documentExpiryStatus(clearance, DateTime.now())`; expired adds the alert safety light regardless of hide; otherwise only when `shown(HomeChipType.medical)`: dueSoon warn `medicalExpires`, ok `medicalOk`, none `medicalOnFile`. Icon `Icons.medical_information_outlined`; `onTap` pushes `/documents/${clearance.id}`.
  - Documents block: skip entries where `e.$1.type == DocumentType.medicalClearance && clearanceHolder(e.$1).buddyId == null`.
  - `chipName` in `home_appearance_page.dart`: `HomeChipType.medical => l10n.settings_homeChips_medical`.
  - `makeContainer` in the gauges provider test: `currentMedicalClearanceProvider.overrideWith((ref) async => null)`.
- [ ] **Step 4: Run** `flutter test test/features/dashboard/presentation/widgets/home_medical_light_test.dart test/features/dashboard/presentation/widgets/home_status_lights_test.dart test/features/dashboard/presentation/providers/dashboard_gauges_provider_test.dart test/features/settings/presentation/pages/home_appearance_page_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dashboard): a Medical light opens the diver's current clearance`.

### Task 4: Verify and screenshots

- [ ] `dart format .`, `flutter analyze` (no issues).
- [ ] Capture after-screenshots of the home header (valid and expired clearance, phone and desktop) and the clearance edit form with the Doctor label.
