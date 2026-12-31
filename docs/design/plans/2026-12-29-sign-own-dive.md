# Sign Your Own Dive Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A diver can sign any of their dives from the Signatures card, and the signature is shown and printed as the diver's own.

**Architecture:** A self-signature is a third `SignatureType` in the existing `media` rows. The Signatures card gains a first row for the dive's owner, built from the row and the drawing pad the buddies already use, both pulled out into shared widgets. The sitting that holds buddy and instructor signatures until Save holds this one too.

**Tech Stack:** Flutter, Riverpod, Drift, `pdf`, flutter_test.

**Spec:** `docs/design/specs/2026-12-29-sign-own-dive-design.md`. Issue #6303, release v1.9.0.

## Global Constraints

- No schema migration. A self row is `file_type = 'buddy_signature'`, `source_type = 'signature'`, `signature_type = 'self'`, `signer_id` null.
- No certification check, no reuse of an earlier signature, no bulk signing. Buddies and instructors sign as before.
- The diver is the dive's owner (`diveOwnerProvider(dive.diverId)`), named by `diveOwnerLabel`.
- New strings in all 12 `lib/l10n/arb/app_*.arb` files. Spacing and radii from `lib/core/theme/spacing.dart`, dates through `unitFormatterProvider`.
- Run only the test files a task names. Never a folder.

## Review Focus

1. A training dive with no buddy: the diver's row shows above the training signature, and the closed card has one pencil (Task 4).
2. A new dive signed before its first Save: the signature lands on the stored dive (Task 5).
3. The diver's only signature deleted on a solo dive and the card closed: the card goes back to the Add strip and leaves no blank half beside Buddies (Task 5).
4. A long diver name at 360 wide, both with Sign and with a signature and its delete button: no overflow (Task 3).
5. A dive that kept an instructor's signature after its course was unlinked, with no buddy: Signatures is still offered, so the diver can sign (Task 5).

---

### Task 1: Store and read a self-signature

**Files:**
- Modify: `lib/features/signatures/domain/entities/signature.dart`, `lib/features/signatures/data/services/signature_storage_service.dart`, `lib/features/signatures/presentation/providers/signature_providers.dart`, `lib/core/database/tables/media_tables.dart` (comments), `lib/features/agent_access/data/resources/sql_column_notes.generated.dart` (by `dart run tool/generate_sql_column_notes.dart`)
- Test: `test/features/signatures/data/services/signature_storage_self_test.dart` (new), `signature_storage_service_test.dart`, `signature_storage_service_error_test.dart`

**Interfaces:**
- Produces: `SignatureType.self` (value `'self'`); `bool Signature.isSelfSignature`; `Future<Signature> saveSelfSignature({required String diveId, required Uint8List imageBytes, required String signerName, DateTime? signedAt})`; `Future<List<Signature>> getSelfSignaturesForDive(String diveId)`, newest first; `selfSignaturesForDiveProvider`, a `FutureProvider.family<List<Signature>, String>`.

- [ ] **Step 1: Failing tests**, against the test database:
  1. `'a self-signature is stored as one'`: the raw row has the four column values from Global Constraints and `file_path == ''`; the returned entity has `isSelfSignature`, and neither `isBuddySignature` nor `isInstructorSignature`.
  2. `'every read that lists all signatures includes it'`: `getAllSignaturesForDive` and `getSignaturesForDives` each return it beside a buddy's and an instructor's.
  3. `'the buddy and instructor reads leave it out'`: `getBuddySignaturesForDive`, `getSignatureForDive`, `hasSignature`.
  4. `'getSelfSignaturesForDive returns the newest first'`: two saved with `signedAt` a day apart.
  5. `'it is not listed as a dive photo'`: `MediaRepository().getMediaForDive` has no row for which `isSignature` is false.
- [ ] **Step 2: Run them; they fail to compile.**
- [ ] **Step 3: Implement.** `fromString('self')` gives `self`. Both "all" reads filter on `signatureType.isIn(['buddy', 'self'])`.
- [ ] **Step 4: Run them, and `test/tool/generate_sql_column_notes_test.dart`; they pass.**
- [ ] **Step 5: Commit** `feat(signatures): store a diver's own signature`.

### Task 2: Hold it in the sitting

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/dive_detail/editing/dive_signatures_sitting.dart`, `lib/features/dive_log/presentation/pages/dive_sitting_follow_up.dart` (invalidate `selfSignaturesForDiveProvider`)
- Test: `test/features/dive_log/presentation/widgets/dive_detail/editing/dive_signatures_sitting_test.dart`

**Interfaces:**
- Consumes: Task 1.
- Produces: `addCapturedSignature` accepts a self-signature; `void removeSelfSignatures(EditSession<Dive> session)`.

- [ ] **Step 1: Failing tests:** `'a self-signature is written as one at Save'` (with its bytes, name and `signedAt`), `'signing again replaces every earlier self-signature and no one else\'s'` (two stored self rows, a buddy's and an instructor's), `'removeSelfSignatures drops them all'`, `'removing every buddy keeps the diver\'s signature'`.
- [ ] **Step 2: Run; they fail.** A self-signature is written as an instructor's.
- [ ] **Step 3: Implement.** The write asks `isSelfSignature` before it falls through to `saveSignature`.
- [ ] **Step 4: Run; they pass.**
- [ ] **Step 5: Commit** `feat(signatures): hold a diver's own signature until Save`.

### Task 3: The diver's row and the drawing sheet

**Files:**
- Create in `lib/features/signatures/presentation/widgets/`: `signer_card.dart`, `signature_pad.dart`, `self_signature_sheet.dart`, `signature_delete_dialog.dart`
- Modify: `buddy_signature_card.dart`, `buddy_signature_request_sheet.dart`, `buddy_signatures_section.dart`, `signature_display_widget.dart`, all 12 `app_*.arb`
- Test: `test/features/signatures/presentation/widgets/buddy_signatures_section_test.dart`, `self_signature_row_test.dart` (new), `signature_display_widget_test.dart`

**Interfaces:**
- Produces:
  - `SignerCard({required Widget name, required String semanticName, required String subtitle, Signature? signature, required String actionLabel, VoidCallback? onAction, bool actionShown = true, VoidCallback? onView, VoidCallback? onDelete})`: the row's layout as `BuddySignatureCard` has it today, which becomes a wrapper around it.
  - `SignatureSheetShell({required List<Widget> children})` and `SignHereStep({required String signerName, required void Function(List<List<Offset>>, Size) onSave})`, the request sheet's shell and second step.
  - `Future<void> showSelfSignatureSheet({required BuildContext context, required String signerName, required void Function(List<List<Offset>>, Size) onSave})`.
  - `Future<void> confirmDeleteSignature(BuildContext context, {required String signerName, required VoidCallback onDelete})`, the present dialog.
  - `BuddySignaturesSection` gains `String? diveOwnerId`, `List<Signature>? selfSignatures` (held; null reads the provider), `bool showUnsignedDiver = false`, `void Function(String signerName, List<List<Offset>> strokes, Size size)? onSelfCaptured`, `VoidCallback? onSelfDeleted`.

New strings: `signatures_action_sign` "Sign", `signatures_diverSignature` "Diver Signature", `signatures_selfCard_you` "You", `pdf_signerDiver` "Diver". `signatures_signedCountSemantics` becomes "{signed} of {total} have signed".

- [ ] **Step 1: Failing tests:**
  1. `'the diver comes first, named, with You beneath, and counts in the badge'`: one signed buddy, unsigned diver: `1/2`, and the diver's row above the buddy's.
  2. `'a solo dive the diver has not signed draws nothing'`, and with `showUnsignedDiver` it draws the row.
  3. `'a solo dive the diver signed shows the signature and 1/1'`.
  4. `'Sign opens the pad at once'`: no "Hand your device to"; drawing and Done calls `onSelfCaptured` with the diver's name.
  5. `'the signature is deleted only once confirmed'`: Cancel keeps it, Delete calls `onSelfDeleted`; without the callback there is no delete button.
  6. `'the newest of several self-signatures shows'`.
  7. `'a long name fits at 360 wide'`, unsigned with Sign and signed with delete, and beside 12 buddies: no exception.
  8. `'the diver is the dive\'s owner, not the active profile'`.
  9. In `signature_display_widget_test.dart`: `'a diver\'s own signature is titled as one'`.
  10. `'the badge is read out without the word buddies'`.
- [ ] **Step 2: Run; they fail.**
- [ ] **Step 3: Implement**, adding the strings and running `flutter gen-l10n`. The section shows a placeholder while buddies or self-signatures first load, and nothing if either read fails. While the owner first loads, Sign is disabled.
- [ ] **Step 4: Run them, and `test/l10n/arb_parity_test.dart`, `untranslated_english_values_test.dart`, `german_informal_address_test.dart`; they pass.**
- [ ] **Step 5: Commit** `feat(signatures): the diver's own row in the Signatures card`.

### Task 4: The card on the dive page

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/dive_detail/dive_detail_signature_section.dart`, `dive_detail_section_list_content.dart`
- Test: `dive_detail_signature_section_test.dart`, `editing/dive_signatures_card_test.dart`, `dive_detail_page_paired_sections_test.dart`, and the page tests that answer `buddySignaturesForDiveProvider` themselves, which must answer the new provider too

**Interfaces:**
- Consumes: Tasks 1 to 3.
- Produces: `static bool DiveSignaturesSection.watchSignersShow(WidgetRef ref, Dive dive, EditSession<Dive>? session, {bool open = false})` in place of `watchBuddiesShow`: true when the card is open, or the dive has a buddy, a course or a self-signature, and no read it draws from failed.

- [ ] **Step 1: Failing tests:** `'a training dive without buddies shows the diver above the training signature'` (two cards a card gap apart; one pencil, on Signatures); `'a solo dive the diver signed shows the card'`; `'an unsigned solo dive shows none'`; `'a failed read of the diver\'s signature leaves the training card alone'`; in the open card `'the diver signs, and the capture shows at once'`; `'Buddies and Signatures pair on a solo dive the diver signed'`.
- [ ] **Step 2: Run; they fail.**
- [ ] **Step 3: Implement.** The pair forms for a buddy, a course or a stored self-signature.
- [ ] **Step 4: Run them; they pass.**
- [ ] **Step 5: Commit** `feat(dive-log): show the diver's signature on the dive page`.

### Task 5: Offer it on a solo dive

**Files:**
- Modify: `editing/dive_edit_cards.dart`, `dive_detail_section_list_content.dart` (the pair comes apart once its Signatures half is emptied and neither half is open)
- Test: `dive_detail_page_unlock_strip_test.dart`, `dive_signatures_card_test.dart`, `dive_detail_page_self_signature_test.dart` (new)

- [ ] **Step 1: Failing tests:**
  1. The strip test for a dive with no buddy and no course now expects the Signatures chip, and no card while locked.
  2. The card test `'with neither a buddy nor a course...'` now expects empty and offered; a leftover instructor's signature does not change that.
  3. On the page: unlock, tap the chip, Sign, draw, Done, Save; `getSelfSignaturesForDive` has one row; the locked page shows it. At 600 and 1000 wide.
  4. On the page: delete the only signature and close the card; the chip is back and Buddies takes the full width; Cancel keeps the stored row.
  5. On a new dive's page: sign, Save; the row is on the created dive.
- [ ] **Step 2: Run; they fail.**
- [ ] **Step 3: Implement.** `isEmptyInSitting`: no buddy, no course, no self-signature. `offeredWhenEmpty` is dropped, so it is always offered.
- [ ] **Step 4: Run; they pass.**
- [ ] **Step 5: Commit** `feat(dive-log): offer Signatures on a solo dive`.

### Task 6: PDFs

**Files:**
- Modify: `lib/core/services/pdf_templates/pdf_shared_components.dart`, `pdf_template_detailed.dart`, `pdf_template_padi.dart`, `pdf_template_naui.dart`, `lib/core/services/export/pdf/pdf_course_export_service.dart`
- Test: `test/core/services/pdf_templates/pdf_self_signature_test.dart` (new), `test/core/services/export/pdf/pdf_course_export_service_test.dart`

- [ ] **Step 1: Failing tests**, reading `pdfVisibleText`:
  1. Detailed: "Diver" under the name, the section headed "Signatures", no "Verified By"; without a self-signature it is still "Verified By".
  2. PADI and NAUI: a "Diver" label only when the diver signed. With a self-signature alone the document holds one signature image; with an instructor's too, two.
  3. Course log: the line reads "Signatures:" instead of "Verified by:" when the diver signed.
- [ ] **Step 2: Run; they fail.**
- [ ] **Step 3: Implement.** Instructor slots take `isInstructorSignature`. The course log was not in the spec: it prints every signature of a dive after "Verified by:", so it needs the Detailed template's rule. Add it to the spec's PDFs section.
- [ ] **Step 4: Run them, and `pdf_detailed_language_fields_test.dart`, `pdf_padi_buddies_test.dart`; they pass.**
- [ ] **Step 5: Commit** `feat(export): label the diver's own signature in the logbook PDFs`.

### Task 7: User guide and checks

- [ ] **Step 1:** In `docs/user/buddies-and-dive-centers.md`, retitle "Buddy signatures on training dives" to "Signatures" and cover signing your own dive, the Add strip on a solo dive, and deleting and signing again. Update links to the old heading.
- [ ] **Step 2:** `dart format .`, `flutter analyze` and `python3.14 scripts/checks/check_docs_links.py` are clean; every test file changed on the branch passes.
- [ ] **Step 3: Commit** `docs(user): signing your own dive`.
