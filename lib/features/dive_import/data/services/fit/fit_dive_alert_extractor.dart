import 'package:fit_tool/fit_tool.dart';

import 'package:submersion/features/dive_import/data/services/fit/fit_constants.dart';
import 'package:submersion/features/dive_import/data/services/fit/fit_message_access.dart';
import 'package:submersion/features/dive_log/domain/entities/fit_dive_alert.dart';

/// A dive alert from a FIT `event` message.
class FitDiveAlertEvent {
  const FitDiveAlertEvent({required this.timestampMs, required this.alert});

  /// Unix milliseconds of the alert.
  final int timestampMs;

  final FitDiveAlert alert;
}

/// Extracts the dive alerts the log shows from FIT `event` messages, sorted by
/// timestamp (issue #5447). One the watch wrote twice in a second counts once.
///
/// Raw field values, for the reason `FitGasSwitchExtractor` gives.
class FitDiveAlertExtractor {
  const FitDiveAlertExtractor._();

  static List<FitDiveAlertEvent> extract(List<Message> messages) {
    final alerts = <FitDiveAlertEvent>[];
    final seen = <(int, FitDiveAlert)>{};
    for (final message in messages.whereType<EventMessage>()) {
      final event = FitMessageAccess.rawNum(message, FitConstants.evEvent);
      if (event?.toInt() != fitDiveAlertEvent) continue;
      final timestamp = FitMessageAccess.rawNum(
        message,
        FitConstants.evTimestamp,
      )?.toInt();
      final code = FitMessageAccess.rawNum(message, FitConstants.evData);
      if (timestamp == null || code == null) continue;
      final alert = FitDiveAlert.fromCode(code.toInt());
      if (alert == null || !seen.add((timestamp ~/ 1000, alert))) continue;
      alerts.add(FitDiveAlertEvent(timestampMs: timestamp, alert: alert));
    }
    alerts.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    return alerts;
  }
}
