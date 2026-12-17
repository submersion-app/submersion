import 'dart:convert';
import 'dart:typed_data';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// What a Seacraft ENC `.T` file says about a recording: its settings under
/// the console's own names, and the start point of the dive plan, which is
/// the origin of the recording's north/east frame (design spec
/// 2026-12-09-seacraft-enc-ble-import-design.md, "`NNN.T`").
class SeacraftEncSettings {
  /// `MODE`, `CALIB`, `DECL`, `DEV`, `LOG`, `INST.ANGLE` and `SEL`, as the
  /// file wrote them; only those present.
  final Map<String, String> values;

  /// The plan's `$` point, or null without a plan.
  final GeoPoint? planOrigin;

  const SeacraftEncSettings({required this.values, this.planOrigin});
}

const _keys = {'MODE', 'CALIB', 'DECL', 'DEV', 'LOG', 'INST.ANGLE', 'SEL'};

final _keyValue = RegExp(r'^([A-Z.]+)\s*[:=\s]\s*(.*)$');
final _planOrigin = RegExp(r'^\$\s*(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)');

/// Reads a `.T` file. Never throws: the settings only describe a recording
/// that stands on its own.
SeacraftEncSettings readSeacraftEncSettings(Uint8List bytes) {
  final text = latin1.decode(bytes);
  final values = <String, String>{};
  GeoPoint? origin;
  var inPlan = false;
  for (var line in text.split(RegExp(r'\r?\n'))) {
    line = line.trim();
    if (line.isEmpty) continue;
    if (!inPlan && line.startsWith('PLAN:')) {
      inPlan = true;
      continue;
    }
    if (inPlan) {
      if (origin != null) continue;
      final match = _planOrigin.firstMatch(line);
      if (match == null) continue;
      final lat = double.parse(match.group(1)!);
      final lon = double.parse(match.group(2)!);
      if (lat.abs() <= 90 && lon.abs() <= 180 && !(lat == 0 && lon == 0)) {
        origin = GeoPoint(lat, lon);
      }
      continue;
    }
    // The plan header puts the mode after the upload time:
    // `@@@<time> - MODE:M-P`.
    final modeAt = line.indexOf('MODE:');
    if (modeAt > 0) line = line.substring(modeAt);
    final match = _keyValue.firstMatch(line);
    if (match == null) continue;
    final key = match.group(1)!;
    if (_keys.contains(key)) values[key] = match.group(2)!.trim();
  }
  return SeacraftEncSettings(
    values: Map.unmodifiable(values),
    planOrigin: origin,
  );
}
