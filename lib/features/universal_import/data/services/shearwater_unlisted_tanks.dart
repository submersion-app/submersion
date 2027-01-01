import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/features/dive_computer/data/services/parsed_tank_resolver.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// [listed], the cylinders a Shearwater Cloud export lists for a dive, with
/// every cylinder the raw log read a pressure from and the export left out
/// (issue #6188).
///
/// The export can hold no tank data for a dive, or mark a transmitter as off
/// that the computer logged. Its cylinder was then never created, and since
/// readings are stored per cylinder, its pressure curve was lost as well.
///
/// A cylinder is added only when it cannot be one of [listed]: every listed
/// tank must be paired with a tank of the raw log by transmitter serial
/// (`pairedWithLoggedTanks`), which holds when there is none. While one is
/// unpaired it may be the same cylinder, so nothing is added.
///
/// The result runs in the raw log's order, which is the computer's slot
/// order. An added cylinder takes the gas, role and pressures a download of
/// the same dive gives it. Returns [listed] itself when nothing is missing.
List<Map<String, dynamic>> withUnlistedTanks(
  List<Map<String, dynamic>> listed,
  pigeon.ParsedDive parsed, {
  String? vendor,
}) {
  final listedBySerial = {
    for (final tank in listed) tank['transmitterSerial'] as String?: tank,
  };
  if (listedBySerial.containsKey(null)) return listed;
  Map<String, dynamic>? listedAs(pigeon.TankInfo tank) =>
      listedBySerial['${tank.transmitterSerial}'];
  if (parsed.tanks.every((t) => listedAs(t) != null)) return listed;

  final resolved = {
    for (final tank in resolveParsedTanks(
      parsed,
      trimAtSurfacing: false,
      vendor: vendor,
    ))
      tank.index: tank,
  };
  return [
    for (final tank in parsed.tanks)
      if (listedAs(tank) case final known?)
        known
      else if (resolved[tank.index] case final added?)
        {
          'gasMix': GasMix(o2: added.o2Percent, he: added.hePercent),
          'startPressure': added.startPressure,
          'endPressure': added.endPressure,
          'role': ?added.role,
          'roleSource': ?added.roleSource?.name,
          'transmitterSerial': ?added.transmitterSerial,
          droppedByOlderImportsKey: true,
        },
  ];
}
