import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/documents/domain/document_reminder_plan.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_reminder_plan.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';

import '../../../helpers/fill_cards.dart';

/// When a fill card reminds the diver that it expires (issue #6093).
void main() {
  const nine = TimeOfDay(hour: 9, minute: 0);
  List<DocumentReminder> plan(EquipmentItem card, {int used = 0}) =>
      fillCardReminders(card, FillCardUsage.of(card, usedOnDives: used), nine);

  test('thirty days before and on the day, at the reminder time', () {
    expect(plan(fillCard(expires: DateTime(2027, 3, 12))), [
      (
        stage: DocumentReminderStage.lead,
        fireAt: DateTime(2027, 2, 10, 9),
        daysLeft: 30,
      ),
      (
        stage: DocumentReminderStage.expiryDay,
        fireAt: DateTime(2027, 3, 12, 9),
        daysLeft: 0,
      ),
    ]);
  });

  test('a clock change in between does not move the day or the hour', () {
    // Europe changes on 28 March 2027 and Sydney on 4 April.
    final lead = plan(fillCard(expires: DateTime(2027, 4, 20))).first.fireAt;
    expect(lead, DateTime(2027, 3, 21, 9));
  });

  test('only a card in use, with an expiry and a fill left, reminds', () {
    final expires = DateTime(2027, 3, 12);
    expect(plan(fillCard()), isEmpty);
    expect(plan(fillCard(capacity: 2, expires: expires), used: 2), isEmpty);
    for (final status in [
      EquipmentStatus.retired,
      EquipmentStatus.sold,
      EquipmentStatus.lost,
      EquipmentStatus.wanted,
    ]) {
      expect(plan(fillCard(expires: expires, status: status)), isEmpty);
    }
    // With no capacity there may always be a fill left.
    expect(
      plan(fillCard(capacity: null, expires: expires), used: 40),
      hasLength(2),
    );
  });
}
