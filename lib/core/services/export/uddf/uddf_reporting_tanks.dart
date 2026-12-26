import 'package:xml/xml.dart';

import 'package:submersion/core/profile/tank_pressure_glitches.dart';

/// One `<tankdata>` as parsed, and whether its own header describes a
/// cylinder that was used.
typedef UddfTankEntry = ({Map<String, dynamic> tank, bool usable});

/// A cylinder whose readings never pass this, in bar, was not breathed: the
/// bound the header check uses for its own pressures.
const double kUddfMinTankPressureBar = 10.0;

/// A Shearwater slot label, T1 to T9.
final _slotRef = RegExp(r'^T([1-9])$');

/// The cylinders of a dive: every usable one of [entries], in file order, and
/// each unusable one a transmitter reported pressures for (issue #6188).
///
/// Shearwater Cloud writes one bare `<tankdata>` per slot, zero pressures in
/// the ones not used, so those are placeholders to drop. It can also write
/// zeros for a slot whose transmitter did report: the samples then hold its
/// curve under the slot's `<tankpressure ref="T1">`, and dropping the
/// cylinder lost both the curve and its start and end pressure.
///
/// [firstReadingByRef] is [uddfFirstPlausibleReadings] of [waypoints]. When
/// it holds more reporting refs than there are usable id-less cylinders to
/// take them, each ref left over keeps the dropped entry of its own slot. The
/// kept cylinder begins at the ref's first reading where its header says
/// zero, which is what ties the ref to it, and carries no end pressure where
/// the header says zero, for the import clean-up to read from the samples.
List<Map<String, dynamic>> uddfReportingTanks(
  List<UddfTankEntry> entries, {
  required Map<String, double?> firstReadingByRef,
  required Iterable<XmlElement> waypoints,
}) {
  List<Map<String, dynamic>> usable() => [
    for (final e in entries)
      if (e.usable) e.tank,
  ];
  if (entries.every((e) => e.usable)) return usable();

  final takers = entries
      .where((e) => e.usable && e.tank['uddfTankId'] == null)
      .length;
  final candidates = {
    for (final MapEntry(key: ref, value: first) in firstReadingByRef.entries)
      ref: ?first,
  };
  // Checked before the samples are read again: true of nearly every dive.
  if (candidates.length <= takers) return usable();

  final reporting = _refsAboveMinimum(waypoints);
  candidates.removeWhere((ref, _) => !reporting.contains(ref));
  var missing = candidates.length - takers;
  final kept = <int, double>{};
  for (final MapEntry(key: ref, value: first) in candidates.entries) {
    if (missing <= 0) break;
    final slot = _slotRef.firstMatch(ref.trim().toUpperCase())?.group(1);
    if (slot == null) continue;
    final position = int.parse(slot) - 1;
    if (position >= entries.length || entries[position].usable) continue;
    kept[position] = first;
    missing--;
  }

  return [
    for (final (i, entry) in entries.indexed)
      if (entry.usable)
        entry.tank
      else if (kept[i] case final first?)
        _withoutZeroPressures(entry.tank, first),
  ];
}

/// [tank] beginning at [firstReading] where its header begins at zero, and
/// without an end pressure where its header ends at zero.
Map<String, dynamic> _withoutZeroPressures(
  Map<String, dynamic> tank,
  double firstReading,
) {
  double? reported(String key) => switch (tank[key]) {
    final num bar when bar > 0 => bar.toDouble(),
    _ => null,
  };
  return {
    ...tank,
    'startPressure': reported('startPressure') ?? firstReading,
    'endPressure': reported('endPressure'),
  };
}

/// The refs with at least one reading a breathed cylinder can hold.
Set<String> _refsAboveMinimum(Iterable<XmlElement> waypoints) {
  final refs = <String>{};
  for (final waypoint in waypoints) {
    for (final element in waypoint.findElements('tankpressure')) {
      final ref = element.getAttribute('ref');
      if (ref == null || refs.contains(ref)) continue;
      final pascal = double.tryParse(element.innerText.trim());
      if (pascal == null) continue;
      final bar = pascal / 100000;
      if (bar > kUddfMinTankPressureBar &&
          bar < kPressureGlitchAboveAnyFillBar) {
        refs.add(ref);
      }
    }
  }
  return refs;
}
