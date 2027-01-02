import 'package:fit_tool/fit_tool.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_import/data/services/fit/fit_constants.dart';
import 'package:submersion/features/dive_import/data/services/fit/fit_dive_alert_extractor.dart';
import 'package:submersion/features/dive_log/domain/entities/fit_dive_alert.dart';

/// Raw field values, since fit_tool's Event enum predates dive_alert.
EventMessage _event({int? event, int? timestampMs, int? data}) {
  final message = EventMessage();
  if (event != null) {
    message.getField(FitConstants.evEvent)!.setValue(0, event, null);
  }
  if (timestampMs != null) message.timestamp = timestampMs;
  if (data != null) {
    message.getField(FitConstants.evData)!.setValue(0, data, null);
  }
  return message;
}

void main() {
  test('reads the alerts the log shows, sorted by timestamp', () {
    final alerts = FitDiveAlertExtractor.extract([
      _event(event: 56, timestampMs: 9000, data: 12),
      _event(event: 56, timestampMs: 5000, data: 22),
    ]);

    expect(alerts.map((a) => (a.timestampMs, a.alert)), [
      (5000, FitDiveAlert.safetyStopStarted),
      (9000, FitDiveAlert.safetyStopComplete),
    ]);
  });

  test('leaves out gas switches, dismissals, unknown and partial events', () {
    final alerts = FitDiveAlertExtractor.extract([
      _event(event: 57, timestampMs: 1000, data: 0),
      _event(event: 56, timestampMs: 1000, data: 19),
      _event(event: 56, timestampMs: 1000, data: 200),
      _event(event: 56, timestampMs: 1000),
      _event(event: 56, data: 17),
      _event(timestampMs: 1000, data: 17),
    ]);

    expect(alerts, isEmpty);
  });

  test('an alert written twice in a second counts once, a later one again', () {
    final alerts = FitDiveAlertExtractor.extract([
      _event(event: 56, timestampMs: 5000, data: 17),
      _event(event: 56, timestampMs: 5000, data: 17),
      _event(event: 56, timestampMs: 65000, data: 17),
    ]);

    expect(alerts.map((a) => a.timestampMs), [5000, 65000]);
  });
}
