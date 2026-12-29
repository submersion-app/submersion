import 'dart:math' as math;

/// Reading the values of a Seacraft ENC `.T` file for display (issue #5921,
/// design spec 2026-12-19-seacraft-enc-plan-and-source-names-design.md, D8).
/// Each reader returns null for a value it does not recognise, and the card
/// then shows the value as the console wrote it.

/// A compass calibration, `CALIB: 91d, 94.7%, 45.9uT`: its age as written
/// (the unit varies and is not documented), its quality and the field
/// strength it saw.
typedef EncCalibration = ({
  String age,
  double qualityPercent,
  double fieldMicroTesla,
});

final _calibration = RegExp(
  r'^\s*([^,]+?)\s*,\s*(-?\d+(?:\.\d+)?)\s*%\s*,\s*(-?\d+(?:\.\d+)?)\s*uT\s*$',
  caseSensitive: false,
);

EncCalibration? parseEncCalibration(String value) {
  final match = _calibration.firstMatch(value);
  if (match == null) return null;
  return (
    age: match.group(1)!,
    qualityPercent: double.parse(match.group(2)!),
    fieldMicroTesla: double.parse(match.group(3)!),
  );
}

/// An angle in degrees, `DECL=+2.5`, `INST.ANGLE=-29.7`.
/// double.tryParse takes one leading sign, `+` included; a sign anywhere
/// else makes the value unknown, and it is shown as written (D8).
double? parseEncDegrees(String value) => double.tryParse(value.trim());

/// How the console measures distance (`LOG`).
sealed class EncDistanceLog {
  const EncDistanceLog();
}

/// An external distance sensor, `EXT, 1550 pp100m`: pulses per 100 m.
class EncExternalSensorLog extends EncDistanceLog {
  final int pulsesPer100m;
  const EncExternalSensorLog(this.pulsesPer100m);
}

/// A constant speed assumed by the console, `ConstSpeed, 60 mpm`.
class EncConstantSpeedLog extends EncDistanceLog {
  final double metresPerMinute;
  const EncConstantSpeedLog(this.metresPerMinute);
}

final _externalLog = RegExp(
  r'^\s*EXT\s*,\s*(\d+)\s*pp100m\s*$',
  caseSensitive: false,
);
final _constantSpeedLog = RegExp(
  r'^\s*ConstSpeed\s*,\s*(\d+(?:\.\d+)?)\s*mpm\s*$',
  caseSensitive: false,
);

EncDistanceLog? parseEncDistanceLog(String value) {
  final external = _externalLog.firstMatch(value);
  if (external != null) {
    final pulses = int.tryParse(external.group(1)!);
    return pulses == null ? null : EncExternalSensorLog(pulses);
  }
  final constant = _constantSpeedLog.firstMatch(value);
  if (constant != null) {
    return EncConstantSpeedLog(double.parse(constant.group(1)!));
  }
  return null;
}

/// The straight-line distance in metres of a plan offset.
double encOffsetDistance({required double north, required double east}) =>
    math.sqrt(north * north + east * east);

/// The bearing in degrees (0 north, clockwise, 0 to below 360) of a plan
/// offset.
double encOffsetBearing({required double north, required double east}) {
  final degrees = math.atan2(east, north) * 180 / math.pi;
  return degrees < 0 ? degrees + 360 : degrees;
}
