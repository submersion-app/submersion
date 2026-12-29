import 'package:flutter/material.dart' show TimeOfDay;

import 'package:submersion/features/documents/domain/document_reminder_plan.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';

/// When to remind that [card] expires (issue #6093): the days before that
/// its texts start to say so, and on the day, at the diver's reminder time.
/// Past or not. None for a card with no expiry, no longer in use or used
/// up, which has nothing left to lose.
List<DocumentReminder> fillCardReminders(
  EquipmentItem card,
  FillCardUsage usage,
  TimeOfDay at,
) {
  final expires = card.fillCardExpiresOn;
  if (expires == null || !isFillCardInUse(card) || usage.usedUp) {
    return const [];
  }
  return expiryReminders(expires, leadDays: kFillCardExpiryNoticeDays, at: at);
}
