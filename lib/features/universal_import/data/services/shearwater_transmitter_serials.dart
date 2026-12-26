import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// libdivecomputer's `DC_USAGE_HYDROTANK`, a fork extension.
const int _hydrotankUsage = 4;

/// The key a listed tank carries when the export records pressures for it but
/// not a transmitter that is on (issue #6188): one the diver typed, or one
/// the computer logged all the same.
const transmitterOffKey = 'transmitterOff';

bool _isOff(Map<String, dynamic> tank) => tank[transmitterOffKey] == true;

/// Whether one of [listed] marked [transmitterOffKey] can be a tank the raw
/// log read. The log's tanks stand for the switched-on ones first, so it can
/// only when the log holds more tanks than are switched on.
bool _logHoldsSwitchedOff(
  List<Map<String, dynamic>> listed,
  List<pigeon.TankInfo> parsedTanks,
) => parsedTanks.length > listed.where((tank) => !_isOff(tank)).length;

/// [listed], the export's tanks in slot order, with the transmitter serials
/// of [parsedTanks] (see [withTransmitterSerials]).
///
/// When the log can hold a switched-off tank ([_logHoldsSwitchedOff]) the
/// whole list pairs, in its slot order. Otherwise the switched-off tanks pair
/// with nothing and go last: ahead of a logged tank they would take its
/// serial, or, in a log without serials, the readings that are placed by
/// position.
List<Map<String, dynamic>> pairedWithLoggedTanks(
  List<Map<String, dynamic>> listed,
  List<pigeon.TankInfo> parsedTanks,
) {
  if (_logHoldsSwitchedOff(listed, parsedTanks)) {
    return withTransmitterSerials(listed, parsedTanks);
  }
  return [
    ...withTransmitterSerials([
      for (final tank in listed)
        if (!_isOff(tank)) tank,
    ], parsedTanks),
    ...listed.where(_isOff),
  ];
}

/// [metaTanks] with the transmitter serial of the parsed tank each one pairs
/// with (issue #4388): Shearwater Cloud's metadata names a dive's tanks but
/// carries no serial, while libdivecomputer reads the serial off the raw log.
///
/// Both lists run in slot order, and libdivecomputer leaves out a slot that
/// never read a pressure. So when every metadata tank with a pressure lines
/// up with the parsed tank at the same position, they pair in order, which
/// settles two cylinders filled to the same pressure. Otherwise a tank pairs
/// with the one parsed tank whose start pressure is within tolerance, and
/// only when no other tank claims it. Anything less certain leaves the
/// serial unset: a wrong serial would give the tank another cylinder's
/// role and size.
///
/// A tank paired with the Avelo Hydrotank (issue #4657), which the raw log
/// tags and the metadata does not, also takes the Hydrotank role; an
/// unpaired tank keeps the role the metadata gives it.
List<Map<String, dynamic>> withTransmitterSerials(
  List<Map<String, dynamic>> metaTanks,
  List<pigeon.TankInfo> parsedTanks,
) {
  final candidates = [
    for (final t in parsedTanks)
      if ((t.transmitterSerial ?? 0) > 0 && t.startPressureBar != null) t,
  ];
  if (candidates.isEmpty) {
    return [
      for (final t in metaTanks) {...t},
    ];
  }

  double? startOf(Map<String, dynamic> t) =>
      (t['startPressure'] as num?)?.toDouble();
  const close = sameCylinderStartPressure;

  // Index into candidates per metadata tank; null leaves it unpaired.
  final pairing = List<int?>.filled(metaTanks.length, null);
  final withPressure = [
    for (var i = 0; i < metaTanks.length; i++)
      if (startOf(metaTanks[i]) != null) i,
  ];
  final inSlotOrder =
      withPressure.length == candidates.length &&
      [
        for (var k = 0; k < withPressure.length; k++)
          close(
            startOf(metaTanks[withPressure[k]])!,
            candidates[k].startPressureBar!,
          ),
      ].every((ok) => ok);

  if (inSlotOrder) {
    for (var k = 0; k < withPressure.length; k++) {
      pairing[withPressure[k]] = k;
    }
  } else {
    final claims = List<int>.filled(candidates.length, 0);
    for (final i in withPressure) {
      final near = [
        for (var c = 0; c < candidates.length; c++)
          if (close(startOf(metaTanks[i])!, candidates[c].startPressureBar!)) c,
      ];
      if (near.length != 1) continue;
      pairing[i] = near.single;
      claims[near.single]++;
    }
    for (var i = 0; i < pairing.length; i++) {
      final c = pairing[i];
      if (c != null && claims[c] > 1) pairing[i] = null;
    }
  }

  return [
    for (var i = 0; i < metaTanks.length; i++)
      {
        ...metaTanks[i],
        if (pairing[i] case final c?)
          'transmitterSerial': '${candidates[c].transmitterSerial}',
        if (pairing[i] case final c?
            when candidates[c].usage == _hydrotankUsage)
          'role': TankRole.hydrotank.name,
      },
  ];
}

/// [profile] with each pressure reading on the [metaTanks] position of the
/// tank it was logged for (issue #5931).
///
/// libdivecomputer numbers the tanks of a raw log in slot order and leaves
/// out a slot that never read a pressure, while the profile's
/// `allTankPressures.tankIndex` names a position in [metaTanks], the tanks the
/// export lists. The two agree unless the export lists a switched-on
/// transmitter that never reported. Where [withTransmitterSerials] paired a
/// listed tank with one of [parsedTanks], its readings move to that tank.
///
/// A reading whose tank was not paired goes to the one open listed tank (no
/// serial, and no other tank's readings moved there) whose start pressure
/// agrees with its transmitter's, and only when no other unpaired
/// transmitter agrees with that tank too. Otherwise it is dropped, since
/// nothing says which cylinder reported: a free position alone may be a
/// switched-on transmitter that never read (review on #5934).
///
/// Returns [profile] itself when every paired tank is already where it is
/// listed, which includes a log without transmitter serials.
List<Map<String, dynamic>> readingsOnListedTanks(
  List<Map<String, dynamic>> profile,
  List<Map<String, dynamic>> metaTanks,
  List<pigeon.TankInfo> parsedTanks,
) {
  final placed = _listedPlacement(metaTanks, parsedTanks);
  if (placed == null) return profile;

  Map<String, dynamic> moved(
    Map<String, dynamic> point,
    List<Map<String, dynamic>> readings,
  ) {
    final kept = [
      for (final reading in readings)
        if (placed(reading['tankIndex'] as int? ?? 0) case final at?)
          {...reading, 'tankIndex': at},
    ];
    return {
      for (final entry in point.entries)
        if (entry.key != 'allTankPressures') entry.key: entry.value,
      if (kept.isNotEmpty) 'allTankPressures': kept,
    };
  }

  return [
    for (final point in profile)
      if (point['allTankPressures'] case final List<Map<String, dynamic>> all)
        moved(point, all)
      else
        point,
  ];
}

/// The key [withReadingsMovedOff] sets on a listed tank whose readings
/// [readingsOnListedTanks] puts on another listed tank.
const readingsMovedOffKey = 'readingsMovedOff';

/// [metaTanks] with [readingsMovedOffKey] set on each tank whose position
/// libdivecomputer gave to another transmitter, which
/// [readingsOnListedTanks] now places on that transmitter's own listed tank.
///
/// An import from before that remap (issue #5931) stored those readings on
/// the tank at their raw position, so a resync takes that copy off it. A
/// reading the remap drops, where nothing says which cylinder reported, is
/// no such evidence: the tank it sat on keeps it.
///
/// Returns [metaTanks] itself when no reading moves.
List<Map<String, dynamic>> withReadingsMovedOff(
  List<Map<String, dynamic>> metaTanks,
  List<pigeon.TankInfo> parsedTanks,
) {
  final placed = _listedPlacement(metaTanks, parsedTanks);
  if (placed == null) return metaTanks;
  final vacated = {
    for (final t in parsedTanks)
      if (placed(t.index) case final at? when at != t.index) t.index,
  };
  if (vacated.isEmpty) return metaTanks;
  return [
    for (var i = 0; i < metaTanks.length; i++)
      vacated.contains(i)
          ? {...metaTanks[i], readingsMovedOffKey: true}
          : metaTanks[i],
  ];
}

/// The [metaTanks] position each of [parsedTanks] reads onto, by parsed tank
/// index (see [readingsOnListedTanks]), or null when every serial-paired
/// tank is already where it is listed and nothing moves.
int? Function(int index)? _listedPlacement(
  List<Map<String, dynamic>> metaTanks,
  List<pigeon.TankInfo> parsedTanks,
) {
  final positionOf = <int, int>{};
  for (final t in parsedTanks) {
    final serial = t.transmitterSerial;
    if (serial == null || serial <= 0) continue;
    final position = metaTanks.indexWhere(
      (m) => m['transmitterSerial'] == '$serial',
    );
    if (position >= 0) positionOf[t.index] = position;
  }
  if (positionOf.entries.every((e) => e.key == e.value)) return null;

  final byStart = _unpairedByStartPressure(metaTanks, parsedTanks, positionOf);
  return (index) => positionOf[index] ?? byStart[index];
}

/// The [metaTanks] position of each of [parsedTanks] no serial placed
/// ([pairedPositions] holds those that one did), by parsed tank index: the
/// one open listed tank whose start pressure agrees with the transmitter's,
/// where no other unpaired transmitter agrees with it too.
Map<int, int> _unpairedByStartPressure(
  List<Map<String, dynamic>> metaTanks,
  List<pigeon.TankInfo> parsedTanks,
  Map<int, int> pairedPositions,
) {
  final claimed = pairedPositions.values.toSet();
  final holdsOff = _logHoldsSwitchedOff(metaTanks, parsedTanks);
  final open = [
    for (var i = 0; i < metaTanks.length; i++)
      if (!claimed.contains(i) &&
          metaTanks[i]['transmitterSerial'] == null &&
          (holdsOff || !_isOff(metaTanks[i])))
        i,
  ];
  double? listedStart(int i) =>
      (metaTanks[i]['startPressure'] as num?)?.toDouble();
  final agreeing = {
    for (final t in parsedTanks)
      if (!pairedPositions.containsKey(t.index))
        if (t.startPressureBar case final start?)
          t.index: [
            for (final i in open)
              if (listedStart(i) case final listed?
                  when sameCylinderStartPressure(listed, start))
                i,
          ],
  };
  return {
    for (final MapEntry(key: index, value: positions) in agreeing.entries)
      if (positions case [
        final position,
      ] when agreeing.values.where((p) => p.contains(position)).length == 1)
        index: position,
  };
}
