import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/fit_dive_alert.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';

void main() {
  ProfileEvent event(
    ProfileEventType type, {
    double? value,
    EventSource source = EventSource.imported,
  }) => ProfileEvent(
    id: 'e',
    diveId: 'd',
    timestamp: 60,
    eventType: type,
    value: value,
    source: source,
    createdAt: DateTime.utc(2026),
  );

  test('every alert is found by its FIT value and by its stored event', () {
    for (final alert in FitDiveAlert.values) {
      expect(FitDiveAlert.fromCode(alert.code), alert);
      expect(
        FitDiveAlert.of(
          event(alert.eventType, value: alert.nativeCode.toDouble()),
        ),
        alert,
      );
    }
  });

  test('a ppO2 warning is less severe than a critical ppO2', () {
    expect(FitDiveAlert.ppO2Warning.severity, EventSeverity.warning);
    expect(FitDiveAlert.ppO2CriticalHigh.severity, EventSeverity.alert);
    expect(FitDiveAlert.ppO2CriticalLow.severity, EventSeverity.alert);
    expect(FitDiveAlert.ccrDiluentPpO2Low.severity, EventSeverity.alert);
    expect(FitDiveAlert.safetyStopStarted.severity, EventSeverity.info);
  });

  test('dismissals, batteries and unknown values are left out', () {
    for (final code in [1, 2, 7, 8, 18, 19, 20, 21, 23, 24, 34, 35, 255, -1]) {
      expect(FitDiveAlert.fromCode(code), isNull, reason: '$code');
    }
  });

  test('an event that is not a FIT alert is not read as one', () {
    final code = FitDiveAlert.otuWarning.nativeCode.toDouble();
    expect(FitDiveAlert.of(event(ProfileEventType.cnsWarning)), isNull);
    expect(
      FitDiveAlert.of(event(ProfileEventType.cnsWarning, value: 15)),
      isNull,
    );
    expect(
      FitDiveAlert.of(event(ProfileEventType.cnsWarning, value: code + 0.5)),
      isNull,
    );
    expect(
      FitDiveAlert.of(
        event(ProfileEventType.cnsWarning, value: double.infinity),
      ),
      isNull,
    );
    expect(
      FitDiveAlert.of(event(ProfileEventType.lowGas, value: code)),
      isNull,
    );
    expect(
      FitDiveAlert.of(
        event(
          ProfileEventType.cnsWarning,
          value: code,
          source: EventSource.computed,
        ),
      ),
      isNull,
    );
  });
}
