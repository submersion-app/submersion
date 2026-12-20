import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/data/services/parsed_tank_resolver.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// libdivecomputer's `DC_USAGE_OXYGEN`.
const int _oxygenUsage = 1;

/// libdivecomputer's `DC_USAGE_DILUENT`.
const int _diluentUsage = 2;

/// [tanks] with the gas and role of a rebreather's oxygen and diluent
/// cylinders (issue #5933).
///
/// Shearwater Cloud stores the dive's first gas profile on every row of
/// `TankProfileData`, so the oxygen cylinder of a CCR dive arrived holding
/// the diluent. The cylinder's usage settles it instead, as on the download
/// path (issue #2318):
///
/// * With the raw log, a tank whose transmitter serial
///   ([withTransmitterSerials]) pairs it with one of [parsed]'s tanks takes
///   that tank's usage tag, and its gas from [taggedSupplyGasIndex]: the
///   raw log's oxygen mix or 100/0 for the oxygen cylinder, the diluent
///   breathed for the diluent cylinder. A diluent cylinder keeps the
///   export's gas when the raw log tags no diluent.
/// * A tank without a pairing, or every tank when there is no raw log, is
///   read by its transmitter name the way libdivecomputer tags it, and only
///   on the loop: a name starting with `O` is the oxygen cylinder, one
///   starting with `D` the diluent. With the raw log its gas still comes
///   from [taggedSupplyGasIndex] (the diluent breathed); without one the
///   oxygen cylinder holds 100/0 and the diluent keeps the export's gas.
///
/// Either way the role comes from a name the diver typed, the same name
/// libdivecomputer reads its usage tag from, so a bailout named "OC" comes
/// out as the oxygen supply. Each such role carries
/// [TankRoleSource.transmitterName], as on the download path (#2595), so the
/// transmitter registry and the bailout check (#3307) can still correct it.
///
/// Every other tank is returned as it is, and every tank when the dive is
/// not [onTheLoop].
List<Map<String, dynamic>> withSupplyGases(
  List<Map<String, dynamic>> tanks, {
  pigeon.ParsedDive? parsed,
  required bool onTheLoop,
}) {
  pigeon.TankInfo? pairedTank(Map<String, dynamic> tank) {
    final serial = tank['transmitterSerial'] as String?;
    if (parsed == null || serial == null) return null;
    for (final t in parsed.tanks) {
      if ('${t.transmitterSerial}' == serial) return t;
    }
    return null;
  }

  // Off the loop there is no supply cylinder: neither a usage tag nor a name
  // makes one.
  if (!onTheLoop) return tanks;

  return [
    for (final tank in tanks)
      switch (pairedTank(tank)) {
        final paired? => _supplied(tank, paired.usage, parsed, paired: paired),
        null => _supplied(
          tank,
          _usageFromName(tank['name'] as String?),
          parsed,
        ),
      },
  ];
}

/// [tank] with the gas and role [usage] gives it.
///
/// With [parsed], the raw log settles the gas through the tank it pairs
/// with, [paired], or for a tank no serial pairs through a stand-in that
/// carries only [usage], so an unpaired diluent cylinder still takes the
/// diluent breathed rather than the export's first gas profile.
Map<String, dynamic> _supplied(
  Map<String, dynamic> tank,
  int? usage,
  pigeon.ParsedDive? parsed, {
  pigeon.TankInfo? paired,
}) {
  if (usage != _oxygenUsage && usage != _diluentUsage) return tank;
  final gasIndex = parsed == null
      ? null
      : taggedSupplyGasIndex(
          paired ?? pigeon.TankInfo(index: -1, gasMixIndex: -1, usage: usage),
          parsed.samples,
          parsed.gasMixes,
        );
  final logged = gasIndex != null
      ? GasMix(
          o2: parsed!.gasMixes[gasIndex].o2Percent,
          he: parsed.gasMixes[gasIndex].hePercent,
        )
      : null;
  final roleSource = TankRoleSource.transmitterName.name;
  return usage == _oxygenUsage
      ? {
          ...tank,
          'gasMix': logged ?? const GasMix(o2: 100.0, he: 0.0),
          'role': TankRole.oxygenSupply.name,
          'roleSource': roleSource,
        }
      : {
          ...tank,
          'gasMix': ?logged,
          'role': TankRole.diluent.name,
          'roleSource': roleSource,
        };
}

/// The usage libdivecomputer gives a rebreather transmitter by its name
/// (`shearwater_predator_parser.c`, `DC_FIELD_TANK`), or null.
int? _usageFromName(String? name) => switch (name?.trim()) {
  final n? when n.startsWith('O') => _oxygenUsage,
  final n? when n.startsWith('D') => _diluentUsage,
  _ => null,
};
