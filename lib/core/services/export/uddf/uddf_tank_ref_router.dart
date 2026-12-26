import 'package:xml/xml.dart';

import 'package:submersion/core/profile/tank_pressure_glitches.dart';

/// The parsed-tank key holding the computer slot a sample's
/// `<tankpressure ref="T2">` named (2 for T2), set only when the ref was tied
/// to its cylinder by pressure evidence (issue #4347). Parsed data only:
/// nothing stores it at import time.
const kUddfSourceSlotKey = 'sourceSlot';

/// The parsed-tank key holding the ref a cylinder without usable header
/// pressures was kept for (issue #6188), as [uddfRefName] spells it. That ref
/// is the cylinder's by name, so no pressure has to tie them. Parsed data
/// only.
const kUddfKeptForRefKey = 'keptForRef';

/// [ref] however a file spells it: a slot label reads the same in any case.
String uddfRefName(String ref) => ref.trim().toUpperCase();

/// Pressure agreement, in bar, for tying a ref to a cylinder. Both sides are
/// the same Pascal integer divided the same way, so any real difference is
/// far larger than this.
const _pressureToleranceBar = 0.01;

/// A slot label, T1 to T99, read from an already upper-cased ref. Bounded so
/// a malformed file can neither overflow the parse nor name a slot the apply
/// dialog cannot list.
final _slotRef = RegExp(r'^T([1-9][0-9]?)$');

/// Routes the `<tankpressure ref>` values a dive's samples carry to the
/// parsed cylinders that have no UDDF id to match them by.
///
/// Shearwater Cloud writes bare `<tankdata>` (no id) and labels each sample
/// pressure by its transmitter slot (`T1` to `T4`). A ref is tied to the
/// cylinder whose begin pressure equals the ref's first reading, when exactly
/// one id-less cylinder does; otherwise it takes the next unclaimed cylinder
/// in list order, which is how every ref was routed before. Only a
/// pressure-tied `T<n>` ref records a slot: a label is never given by order.
///
/// Given every ref of the dive up front ([routeAll]), each is tied by its
/// first plausible reading before any falls back to order, after the refs a
/// cylinder was kept for ([kUddfKeptForRefKey]) took theirs. A transmitter's
/// first sample can be its "no reading" value (564.5 bar on Shearwater), and
/// a ref routed by order at that sample took the cylinder of a ref not yet
/// seen, crossing a sidemount pair's series (issue #5500).
class UddfTankRefRouter {
  UddfTankRefRouter(this._tanks)
    : _candidates = [
        for (var i = 0; i < _tanks.length; i++)
          if (_tanks[i]['uddfTankId'] == null) i,
      ],
      _keptFor = {
        for (var i = 0; i < _tanks.length; i++)
          if (_tanks[i][kUddfKeptForRefKey] case final String name) name: i,
      };

  final List<Map<String, dynamic>> _tanks;
  final List<int> _candidates;
  final Map<String, int> _keptFor;
  final _indexByRef = <String, int>{};
  final _claimed = <int>{};
  final _slotByIndex = <int, int>{};

  /// The cylinder index for [ref], whose first sample reads
  /// [firstPressureBar]; null when every id-less cylinder is already taken.
  int? indexFor(String ref, double firstPressureBar) {
    final name = uddfRefName(ref);
    final known = _indexByRef[name];
    if (known != null) return known;

    final paired = _keptFor[name] ?? _pairedByPressure(firstPressureBar);
    final index = paired ?? _nextUnclaimed();
    if (index == null) return null;

    _claim(name, index, paired: paired != null);
    return index;
  }

  /// Routes every ref in [firstReadingByRef] (first-seen order, each with
  /// its first plausible reading in bar, or null when it has none; see
  /// [uddfFirstPlausibleReadings]): those whose reading ties them to a
  /// cylinder first, then the rest by order. [indexFor] then returns these.
  void routeAll(Map<String, double?> firstReadingByRef) {
    for (final ref in firstReadingByRef.keys) {
      final name = uddfRefName(ref);
      final kept = _keptFor[name];
      if (kept != null && !_indexByRef.containsKey(name)) {
        _claim(name, kept, paired: true);
      }
    }
    final unpaired = <String>[];
    for (final MapEntry(key: ref, value: reading)
        in firstReadingByRef.entries) {
      final name = uddfRefName(ref);
      if (_indexByRef.containsKey(name) || unpaired.contains(name)) continue;
      final paired = reading == null ? null : _pairedByPressure(reading);
      if (paired == null) {
        unpaired.add(name);
      } else {
        _claim(name, paired, paired: true);
      }
    }
    for (final name in unpaired) {
      final index = _nextUnclaimed();
      if (index == null) return;
      _claim(name, index, paired: false);
    }
  }

  void _claim(String name, int index, {required bool paired}) {
    _claimed.add(index);
    _indexByRef[name] = index;
    final slot = _slotRef.firstMatch(name)?.group(1);
    if (paired && slot != null) {
      _slotByIndex[index] = int.parse(slot);
    }
  }

  /// Writes each recorded slot onto its parsed cylinder.
  void writeSlots() {
    for (final entry in _slotByIndex.entries) {
      _tanks[entry.key][kUddfSourceSlotKey] = entry.value;
    }
  }

  /// The one id-less cylinder whose begin pressure matches, if it is still
  /// free. Uniqueness is judged over every id-less cylinder, so a twin that
  /// an earlier ref claimed by order still makes the match ambiguous; one
  /// kept for a ref of its own is no twin, since its ref is known. A
  /// reading of 0 bar is no evidence: it is what an unused slot's cylinder
  /// begins at and what a transmitter reads before it links.
  int? _pairedByPressure(double pressureBar) {
    if (pressureBar <= 0) return null;
    final matches = [
      for (final i in _candidates)
        if (_startOf(i) case final start?
            when !_keptFor.containsValue(i) &&
                (start - pressureBar).abs() < _pressureToleranceBar)
          i,
    ];
    if (matches.length != 1) return null;
    final match = matches.single;
    return _claimed.contains(match) ? null : match;
  }

  int? _nextUnclaimed() {
    for (final i in _candidates) {
      if (!_claimed.contains(i)) return i;
    }
    return null;
  }

  double? _startOf(int index) =>
      (_tanks[index]['startPressure'] as num?)?.toDouble();
}

/// Each `<tankpressure ref>` of [waypoints], in first-seen order, with its
/// first plausible reading in bar: above 0 and below any cylinder fill
/// ([kPressureGlitchAboveAnyFillBar]), or null when it has none. Refs
/// [skip] says are tied otherwise (by a UDDF tank id) are left out.
///
/// A transmitter that has not linked reads 0, and Shearwater Cloud writes
/// its "no reading" value (4095 units of 2 psi) as a reading; neither is the
/// begin pressure the cylinder records (issue #5500).
Map<String, double?> uddfFirstPlausibleReadings(
  Iterable<XmlElement> waypoints, {
  required bool Function(String ref) skip,
}) {
  final readings = <String, double?>{};
  for (final waypoint in waypoints) {
    for (final element in waypoint.findElements('tankpressure')) {
      final ref = element.getAttribute('ref');
      if (ref == null || skip(ref)) continue;
      if (readings[ref] != null) continue;
      final pascal = double.tryParse(element.innerText.trim());
      final bar = pascal == null ? null : pascal / 100000;
      final plausible =
          bar != null && bar > 0 && bar < kPressureGlitchAboveAnyFillBar;
      readings[ref] = plausible ? bar : null;
    }
  }
  return readings;
}
