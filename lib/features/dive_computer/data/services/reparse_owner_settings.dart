import 'package:submersion/features/dive_computer/data/services/transmitter_registry_matcher.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';

/// The settings a re-parse applies to a dive: those of the diver who owns
/// it, read the way a download reads them for the diver it imports for.
///
/// A re-parse from a dive computer's page covers every dive that computer
/// recorded, whoever owns it, so the active diver's settings would decide
/// another diver's cylinders, their end pressures among them.
class ReparseOwnerSettings {
  const ReparseOwnerSettings({
    this.trimTankPressureAtSurfacing = true,
    this.omitUnusedOcGases = false,
    this.cleanupTankPresetLoader,
    this.defaultTankPresetLoader,
    this.transmitterMatcherLoader,
  });

  /// The "Tank pressure at surfacing" setting (issues #1092 and #5000).
  final bool trimTankPressureAtSurfacing;

  /// Whether unused open-circuit gases are left out (issue #3668).
  final bool omitUnusedOcGases;

  /// The default tank preset whatever the import opt-in says, so a cylinder
  /// an earlier download filled from it reads as the importer's (#3668).
  final Future<TankPresetEntity?> Function()? cleanupTankPresetLoader;

  /// The default tank preset a download fills a new cylinder from, null
  /// when the diver has not opted in: a cylinder the re-parse adds takes it
  /// as a downloaded one does.
  final Future<TankPresetEntity?> Function()? defaultTankPresetLoader;

  /// The diver's transmitter registry.
  final TransmitterMatcherLoader? transmitterMatcherLoader;
}

/// The settings of the diver with [diverId], null for a dive with no owner.
typedef ReparseOwnerSettingsLoader =
    Future<ReparseOwnerSettings> Function(String? diverId);
