import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// How many days before it expires a fill card starts saying so (issue
/// #6093), and when its first reminder comes.
const int kFillCardExpiryNoticeDays = 30;

/// What is left on a card: "5 of 8 left", "Used up", "Used up, 1 over", or
/// "3 used" for a card whose capacity is not known.
String fillCardLeftText(AppLocalizations l10n, FillCardUsage usage) {
  final left = usage.left;
  final capacity = usage.capacity;
  if (left == null || capacity == null) {
    return l10n.equipment_fillCard_used(usage.used);
  }
  if (usage.over > 0) return l10n.equipment_fillCard_usedUpOver(usage.over);
  if (usage.usedUp) return l10n.equipment_fillCard_usedUp;
  return l10n.equipment_fillCard_left(left, capacity);
}

/// The one thing a card's line in the gear list says: that it is used up,
/// else that it has expired or soon will, else what is left.
String fillCardStateText(
  AppLocalizations l10n,
  EquipmentItem card,
  FillCardUsage usage, {
  required DateTime today,
  required String Function(DateTime) formatDate,
}) {
  final expiry = usage.usedUp
      ? null
      : fillCardExpiryText(
          l10n,
          card.fillCardExpiresOn,
          today: today,
          formatDate: formatDate,
        );
  return expiry ?? fillCardLeftText(l10n, usage);
}

/// When a card expires, once that is near or past: "Expires in 12 days",
/// "Expires today", "Expired 12 Mar 2027". Null with no expiry, or one more
/// than [kFillCardExpiryNoticeDays] away.
String? fillCardExpiryText(
  AppLocalizations l10n,
  DateTime? expiresOn, {
  required DateTime today,
  required String Function(DateTime) formatDate,
}) {
  if (expiresOn == null) return null;
  final days = daysUntil(expiresOn, today);
  if (days < 0) return l10n.equipment_fillCard_expired(formatDate(expiresOn));
  if (days > kFillCardExpiryNoticeDays) return null;
  return l10n.documents_badge_expiresInDays(days);
}
