import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// How long before [now] a sync at [at] was, or its date from a week on.
String syncTimeText(
  AppLocalizations l10n,
  UnitFormatter units,
  DateTime at, {
  required DateTime now,
}) {
  final ago = now.difference(at);
  if (ago.inMinutes < 1) return l10n.settings_cloudSync_time_justNow;
  if (ago.inHours < 1) {
    return l10n.settings_cloudSync_time_minutesAgo(ago.inMinutes);
  }
  if (ago.inDays < 1) return l10n.settings_cloudSync_time_hoursAgo(ago.inHours);
  if (ago.inDays < 7) return l10n.settings_cloudSync_time_daysAgo(ago.inDays);
  return units.formatDate(at);
}
