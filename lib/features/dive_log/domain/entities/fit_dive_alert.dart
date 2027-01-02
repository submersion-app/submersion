import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';

/// The FIT `event` number of a dive alert; `data` holds the alert.
const int fitDiveAlertEvent = 56;

/// A dive alert a Garmin watch logged (FIT `event` 56, type `dive_alert`,
/// issue #5447) that the dive profile shows.
///
/// Values the log leaves out on purpose: prompts and countdowns (gas switch
/// prompted, near surface, approaching first deco stop), the diver's own time
/// and depth alerts, dismissals, batteries, setpoint and loop switches, apnea
/// alerts, and a single cleared deco stop.
enum FitDiveAlert {
  ndlReached(0, ProfileEventType.decompressionDive),
  approachingNdl(3, ProfileEventType.lowNoDecoTime),
  ppO2Warning(4, ProfileEventType.ppO2High, EventSeverity.warning),
  ppO2CriticalHigh(5, ProfileEventType.ppO2High, EventSeverity.alert),
  ppO2CriticalLow(6, ProfileEventType.ppO2Low, EventSeverity.alert),
  decoCeilingBroken(9, ProfileEventType.decoViolation),
  decoComplete(10, ProfileEventType.decoStopEnd),
  safetyStopBroken(11, ProfileEventType.missedStop),
  safetyStopComplete(12, ProfileEventType.safetyStopEnd),
  cnsWarning(13, ProfileEventType.cnsWarning),
  cnsCritical(14, ProfileEventType.cnsCritical),
  otuWarning(15, ProfileEventType.cnsWarning),
  otuCritical(16, ProfileEventType.cnsCritical),
  ascentCritical(17, ProfileEventType.ascentRateCritical),
  safetyStopStarted(22, ProfileEventType.safetyStopStart),
  ccrDiluentPpO2Low(33, ProfileEventType.ppO2Low, EventSeverity.alert);

  const FitDiveAlert(this.code, this.eventType, [this._severity]);

  /// The FIT `dive_alert` value.
  final int code;

  /// What the log stores the alert as.
  final ProfileEventType eventType;

  final EventSeverity? _severity;

  /// How severe the watch itself calls it, where that differs from or is not
  /// told by [eventType]: a ppO2 warning and a critical ppO2 share one type.
  EventSeverity get severity =>
      _severity ?? EventSeverity.values.byName(eventType.defaultSeverity);

  /// The number stored in the event's `value`: `(56 << 8) | code`, as Suunto's
  /// codes are kept (#1523). Several alerts share one [eventType] (CNS and
  /// OTU, both high ppO2 alerts), and this tells them apart.
  int get nativeCode => (fitDiveAlertEvent << 8) | code;

  static final Map<int, FitDiveAlert> _byCode = {
    for (final alert in values) alert.code: alert,
  };

  static final Map<int, FitDiveAlert> _byNativeCode = {
    for (final alert in values) alert.nativeCode: alert,
  };

  /// The alert with the FIT value [code], or null for one the log leaves out.
  static FitDiveAlert? fromCode(int code) => _byCode[code];

  /// The alert [event] records, or null when it is not one. Needs no
  /// manufacturer: a file import's event names no computer, and the code and
  /// the type it is stored as have to agree.
  static FitDiveAlert? of(ProfileEvent event) {
    if (event.source != EventSource.imported) return null;
    final value = event.value;
    if (value == null || !value.isFinite || value != value.roundToDouble()) {
      return null;
    }
    final match = _byNativeCode[value.toInt()];
    return match?.eventType == event.eventType ? match : null;
  }
}
