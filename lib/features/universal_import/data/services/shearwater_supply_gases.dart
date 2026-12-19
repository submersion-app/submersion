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
///   on the loop: a name starting with `O` is the oxygen cylinder (100/0),
///   one starting with `D` the diluent (gas kept).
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
        final paired? => _supplied(
          tank,
          paired.usage,
          gasIndex: taggedSupplyGasIndex(
            paired,
            parsed!.samples,
            parsed.gasMixes,
          ),
          gasMixes: parsed.gasMixes,
        ),
        null => _supplied(tank, _usageFromName(tank['name'] as String?)),
      },
  ];
}

/// [tank] with the gas and role [usage] gives it. [gasIndex] points into
/// [gasMixes] when the raw log settles the gas.
Map<String, dynamic> _supplied(
  Map<String, dynamic> tank,
  int? usage, {
  int? gasIndex,
  List<pigeon.GasMix> gasMixes = const [],
}) {
  final logged = gasIndex != null
      ? GasMix(
          o2: gasMixes[gasIndex].o2Percent,
          he: gasMixes[gasIndex].hePercent,
        )
      : null;
  return switch (usage) {
    _oxygenUsage => {
      ...tank,
      'gasMix': logged ?? const GasMix(o2: 100.0, he: 0.0),
      'role': TankRole.oxygenSupply.name,
    },
    _diluentUsage => {
      ...tank,
      'gasMix': ?logged,
      'role': TankRole.diluent.name,
    },
    _ => tank,
  };
}

/// The usage libdivecomputer gives a rebreather transmitter by its name
/// (`shearwater_predator_parser.c`, `DC_FIELD_TANK`), or null.
int? _usageFromName(String? name) => switch (name?.trim()) {
  final n? when n.startsWith('O') => _oxygenUsage,
  final n? when n.startsWith('D') => _diluentUsage,
  _ => null,
};
