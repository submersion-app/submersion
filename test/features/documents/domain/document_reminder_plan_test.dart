import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/documents/domain/document_reminder_plan.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';

Document _d(
  DateTime? expiry, {
  int? lead,
  DocumentType type = DocumentType.permit,
}) => Document(
  id: 'x',
  diverId: 'd',
  owner: const DocumentOwner.personal(),
  type: type,
  expiryDate: expiry,
  reminderLeadDays: lead,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  const at = TimeOfDay(hour: 9, minute: 0);
  final now = DateTime(2026, 10, 10, 12);

  test('lead day and expiry day, at the reminder time', () {
    final plan = documentReminderPlan(_d(DateTime(2026, 12, 31)), now, at);
    expect(plan.map((e) => e.fireAt), [
      DateTime(2026, 12, 1, 9),
      DateTime(2026, 12, 31, 9),
    ]);
    expect(plan.map((e) => e.stage), [
      DocumentReminderStage.lead,
      DocumentReminderStage.expiryDay,
    ]);
    expect(plan.first.daysLeft, 30);
    expect(plan.last.daysLeft, 0);
  });

  test('a lead day already past is skipped, the expiry day kept', () {
    final plan = documentReminderPlan(_d(DateTime(2026, 10, 20)), now, at);
    expect(plan.single.stage, DocumentReminderStage.expiryDay);
  });

  test('lead 0 keeps only the expiry day', () {
    final plan = documentReminderPlan(_d(DateTime(2027), lead: 0), now, at);
    expect(plan.single.stage, DocumentReminderStage.expiryDay);
  });

  test('no expiry, a card, or an expired document plan nothing', () {
    expect(documentReminderPlan(_d(null), now, at), isEmpty);
    expect(
      documentReminderPlan(
        _d(DateTime(2027), type: DocumentType.certificationCard),
        now,
        at,
      ),
      isEmpty,
    );
    expect(documentReminderPlan(_d(DateTime(2026, 1, 1)), now, at), isEmpty);
  });

  test('the lead day is a calendar day across a DST change', () {
    // 30 days before 2026-11-15 is 2026-10-16, whatever the clocks do.
    final plan = documentReminderPlan(
      _d(DateTime(2026, 11, 15)),
      DateTime(2026, 10, 1),
      at,
    );
    expect(plan.first.fireAt, DateTime(2026, 10, 16, 9));
  });

  group('reminders that have had their moment', () {
    test('are the stages past at the reminder time', () {
      expect(passedDocumentReminders(_d(DateTime(2026, 12, 31)), now, at), {});
      expect(passedDocumentReminders(_d(DateTime(2026, 10, 20)), now, at), {
        DocumentReminderStage.lead: DateTime(2026, 9, 20, 9),
      });
      expect(passedDocumentReminders(_d(DateTime(2026, 10, 10)), now, at), {
        DocumentReminderStage.lead: DateTime(2026, 9, 10, 9),
        DocumentReminderStage.expiryDay: DateTime(2026, 10, 10, 9),
      });
    });

    test('leave out a stage the document does not have', () {
      expect(
        passedDocumentReminders(_d(DateTime(2026, 10, 9), lead: 0), now, at),
        {DocumentReminderStage.expiryDay: DateTime(2026, 10, 9, 9)},
      );
      expect(passedDocumentReminders(_d(null), now, at), {});
    });

    Set<DocumentReminderStage> cancelled({
      Duration ago = const Duration(hours: 3),
      bool pending = false,
    }) => documentStagesToCancel(
      passed: {DocumentReminderStage.lead: now.subtract(ago)},
      pending: {if (pending) DocumentReminderStage.lead},
      now: now,
    );

    test('stay when shown: cancelling would take them from the tray', () {
      expect(cancelled(), {DocumentReminderStage.expiryDay});
    });

    test('stay while the system may still deliver them late', () {
      // Minutes for a batched alarm; hours for a phone that was off, in Doze,
      // or carried east since the reminder was set.
      for (final ago in const [Duration(minutes: 20), Duration(hours: 23)]) {
        expect(cancelled(ago: ago, pending: true), {
          DocumentReminderStage.expiryDay,
        }, reason: '$ago late');
      }
    });

    test('go when still pending long after, set for an older expiry', () {
      expect(
        cancelled(ago: const Duration(days: 1), pending: true),
        DocumentReminderStage.values.toSet(),
      );
    });
  });
}
