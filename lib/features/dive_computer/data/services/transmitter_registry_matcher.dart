import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config_item.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';

/// Loads the active diver's registry as a matcher, at import time rather than
/// provider build time so an entry saved a moment ago applies to the next
/// download. A failed load degrades to [TransmitterMatcher.empty].
typedef TransmitterMatcherLoader = Future<TransmitterMatcher> Function();

/// A saved cylinder configuration as a download sees it (issue #5323): the
/// cylinder each transmitter sits on, and whether it is a rebreather's.
class TransmitterConfiguration {
  final String id;

  /// Transmitter gear item id to the cylinder it sits on.
  final Map<String, CylinderConfigItem> cylinderByTransmitter;

  /// Whether the configuration describes a rebreather dive: it belongs to a
  /// rebreather, or it has a diluent or O2 cylinder.
  final bool rebreather;

  const TransmitterConfiguration({
    required this.id,
    required this.cylinderByTransmitter,
    required this.rebreather,
  });

  /// The configuration's transmitter view, or null when none of its
  /// cylinders names a transmitter. A transmitter named on two cylinders
  /// keeps the first.
  static TransmitterConfiguration? of(CylinderConfig config) {
    final ordered = [...config.items]
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final byTransmitter = <String, CylinderConfigItem>{};
    for (final item in ordered) {
      final id = item.transmitterEquipmentId;
      if (id != null) byTransmitter.putIfAbsent(id, () => item);
    }
    if (byTransmitter.isEmpty) return null;
    return TransmitterConfiguration(
      id: config.id,
      cylinderByTransmitter: Map.unmodifiable(byTransmitter),
      rebreather:
          config.equipmentId != null ||
          config.items.any(
            (i) =>
                i.tankRole == TankRole.diluent ||
                i.tankRole == TankRole.oxygenSupply,
          ),
    );
  }

  /// Whether a dive logged in [mode] can be this configuration's.
  bool fits(DiveMode mode) =>
      rebreather == (mode == DiveMode.ccr || mode == DiveMode.scr);

  /// [placed]'s key with the setup of the cylinder it sits on here, for the
  /// fills that read an entry (a file import's, issue #4388): the cylinder's
  /// role, label and size, and no gear link or preset, as a download takes
  /// them. Null when no cylinder here names [placed]'s transmitter.
  Transmitter? setupFor(Transmitter placed) {
    final cylinder = cylinderByTransmitter[placed.transmitterEquipmentId];
    if (cylinder == null) return null;
    return placed.copyWith(
      label: cylinder.label?.trim() ?? '',
      role: cylinder.tankRole,
      volumeL: cylinder.volumeL,
      clearVolumeL: cylinder.volumeL == null,
      workingPressureBar: cylinder.workingPressureBar,
      clearWorkingPressureBar: cylinder.workingPressureBar == null,
      material: cylinder.tankMaterial,
      clearMaterial: cylinder.tankMaterial == null,
      clearPresetName: true,
      clearEquipmentId: true,
    );
  }
}

/// The diver's transmitter registry, indexed for the two lookups an import
/// makes: by normalized serial, then by (dive computer, channel index).
///
/// When sync has landed two entries with the same key, the most recently
/// updated one wins; the manage page shows both so the diver can delete one.
///
/// A transmitter that sits on a cylinder of any saved configuration (issue
/// #5323) moves between cylinders, so its own fixed setup is not applied:
/// [match] leaves it out, and [applyTransmitterRegistry] sets it up from the
/// one configuration the dive fits, or not at all.
class TransmitterMatcher {
  final Map<String, Transmitter> _bySerial;
  final Map<(String, int), Transmitter> _byChannel;
  final Map<String, Transmitter> _placedBySerial;
  final Map<(String, int), Transmitter> _placedByChannel;
  final List<TransmitterConfiguration> _configurations;

  const TransmitterMatcher.empty()
    : _bySerial = const {},
      _byChannel = const {},
      _placedBySerial = const {},
      _placedByChannel = const {},
      _configurations = const [];

  const TransmitterMatcher._(
    this._bySerial,
    this._byChannel,
    this._placedBySerial,
    this._placedByChannel,
    this._configurations,
  );

  /// [configurations] are the diver's saved cylinder configurations; only
  /// those naming a transmitter take part.
  factory TransmitterMatcher.fromEntries(
    List<Transmitter> entries, {
    List<CylinderConfig> configurations = const [],
  }) {
    final configs = [
      for (final config in configurations) ?TransmitterConfiguration.of(config),
    ];
    final placed = {
      for (final config in configs) ...config.cylinderByTransmitter.keys,
    };
    bool isPlaced(Transmitter entry) =>
        placed.contains(entry.transmitterEquipmentId);
    // Ascending so the last write wins; the id tie-break keeps the winner
    // deterministic when a sync merge lands two entries on one timestamp
    // (List.sort is not stable).
    final ordered = [...entries]
      ..sort((a, b) {
        final byTime = a.updatedAt.compareTo(b.updatedAt);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
    final bySerial = <String, Transmitter>{};
    final byChannel = <(String, int), Transmitter>{};
    final placedBySerial = <String, Transmitter>{};
    final placedByChannel = <(String, int), Transmitter>{};
    for (final entry in ordered) {
      final serial = normalizeTransmitterSerial(entry.transmitterSerial);
      final channel = entry.hasChannel
          ? (entry.diveComputerId!, entry.channelIndex!)
          : null;
      // Placing a transmitter on a configuration's cylinder is configuring
      // it, so an entry the app created from a download counts here.
      if (isPlaced(entry)) {
        if (serial != null) placedBySerial[serial] = entry;
        if (channel != null) placedByChannel[channel] = entry;
        continue;
      }
      // An entry the app created from a download is not configuration yet
      // (#3676): it must not stamp its placeholder name or guessed role on a
      // tank, and its serial stays unmatched so the download still nudges.
      if (!entry.isConfigured) continue;
      if (serial != null) bySerial[serial] = entry;
      if (channel != null) byChannel[channel] = entry;
    }
    // A key the diver moved from a fixed entry to a placed one belongs to
    // the placed one.
    bySerial.removeWhere((key, _) => placedBySerial.containsKey(key));
    byChannel.removeWhere((key, _) => placedByChannel.containsKey(key));
    return TransmitterMatcher._(
      bySerial,
      byChannel,
      placedBySerial,
      placedByChannel,
      List.unmodifiable(configs),
    );
  }

  bool get isEmpty =>
      _bySerial.isEmpty && _byChannel.isEmpty && _configurations.isEmpty;

  static T? _lookup<T>(
    Map<String, T> bySerial,
    Map<(String, int), T> byChannel, {
    required String? serial,
    required String? computerId,
    required int index,
  }) {
    final normalized = normalizeTransmitterSerial(serial);
    if (normalized != null) {
      final hit = bySerial[normalized];
      if (hit != null) return hit;
    }
    if (computerId != null) return byChannel[(computerId, index)];
    return null;
  }

  /// The entry whose own fixed setup applies to this tank, or null. A
  /// transmitter placed on a configuration is never matched here.
  Transmitter? match({
    required String? serial,
    required String? computerId,
    required int index,
  }) => _lookup(
    _bySerial,
    _byChannel,
    serial: serial,
    computerId: computerId,
    index: index,
  );

  /// The registry key, of a transmitter placed on a configuration's
  /// cylinder, that reported this tank, or null.
  Transmitter? placed({
    required String? serial,
    required String? computerId,
    required int index,
  }) => _lookup(
    _placedBySerial,
    _placedByChannel,
    serial: serial,
    computerId: computerId,
    index: index,
  );

  /// Whether the diver set this tank's transmitter up, by its own setup or
  /// by placing it on a configuration: an unknown transmitter nudges.
  bool knows({
    required String? serial,
    required String? computerId,
    required int index,
  }) =>
      match(serial: serial, computerId: computerId, index: index) != null ||
      placed(serial: serial, computerId: computerId, index: index) != null;

  /// The one configuration whose transmitters are exactly [transmitterIds]
  /// (Transmitter gear item ids) and that fits [mode], or null when none
  /// does or several do. Nothing is
  /// guessed: a tie (a backmount single and a twin set on the same
  /// transmitter) is the diver's to settle on the dive.
  TransmitterConfiguration? configurationFor(
    Set<String> transmitterIds,
    DiveMode mode,
  ) {
    if (transmitterIds.isEmpty) return null;
    final candidates = [
      for (final config in _configurations)
        if (config.fits(mode) &&
            config.cylinderByTransmitter.length == transmitterIds.length &&
            transmitterIds.every(config.cylinderByTransmitter.containsKey))
          config,
    ];
    return candidates.length == 1 ? candidates.single : null;
  }
}

/// Apply the registry to downloaded tanks. Runs BEFORE the default-preset
/// fill so a matched entry claims its tank and the preset only fills back-gas
/// tanks nobody claimed.
///
/// A tank whose transmitter is fixed to one cylinder takes that entry's
/// setup: the role, gear link and preset name always, and any role source
/// is dropped, since the diver's own entry is configuration where a role
/// the computer read off the transmitter's name is a guess (#2595). Never
/// the entry's label: it names the transmitter, not the cylinder it feeds
/// (#5353).
///
/// The tanks whose transmitters sit on configuration cylinders (issue
/// #5323) are set up together from the one configuration whose transmitters
/// are exactly theirs and that fits [diveMode]: each takes its cylinder's
/// role and label, and its size where the configuration has one (a rented
/// cylinder's configuration often has none). When no configuration or more
/// than one fits, those tanks are returned as they came, for the diver to
/// pick a configuration on the dive. [diveMode] null reads as open circuit.
///
/// Either way volume, working pressure and material are filled only when the
/// computer reported none (a Suunto that knows its own size keeps it). Gas
/// mix, pressures and serial are never touched. Returns a new list; tanks
/// nothing applies to are returned as the same instance.
///
/// One role beats the entry's: the Avelo Hydrotank (issue #4657), which the
/// computer logged in Avelo mode for this dive. The entry's role is the
/// diver's default for the transmitter, and the same Swift may sit on an
/// ordinary cylinder on other dives.
List<TankData> applyTransmitterRegistry(
  List<TankData> tanks,
  TransmitterMatcher matcher, {
  required String? computerId,
  required DiveMode? diveMode,
}) {
  if (matcher.isEmpty) return List.unmodifiable(tanks);
  Transmitter? placedOf(TankData tank) =>
      _placedOf(matcher, tank, computerId: computerId);
  final configuration = _fittingConfiguration(
    tanks,
    matcher,
    computerId: computerId,
    diveMode: diveMode,
  );
  return List.unmodifiable(
    tanks.map((tank) {
      final placed = placedOf(tank);
      if (placed != null) {
        final cylinder =
            configuration?.cylinderByTransmitter[placed.transmitterEquipmentId];
        if (cylinder == null) return tank;
        final label = cylinder.label?.trim();
        return _withSetup(
          tank,
          role: cylinder.tankRole,
          name: label == null || label.isEmpty ? null : label,
          volumeL: cylinder.volumeL,
          workingPressureBar: cylinder.workingPressureBar,
          material: cylinder.tankMaterial,
        );
      }
      final entry = matcher.match(
        serial: tank.transmitterSerial,
        computerId: computerId,
        index: tank.index,
      );
      if (entry == null) return tank;
      return _withSetup(
        tank,
        role: entry.role,
        name: null,
        volumeL: entry.volumeL,
        workingPressureBar: entry.workingPressureBar,
        material: entry.material,
        // A transmitter on rental cylinders feeds no gear cylinder (issue
        // #5838), whatever link an older peer left on the entry.
        equipmentId: entry.onRentalCylinders ? null : entry.equipmentId,
        presetName: entry.presetName,
      );
    }),
  );
}

/// What [applyTransmitterRegistry] does with each of [tanks], by index:
/// [setUp] are the tanks it sets up, by a fixed entry or by the one
/// configuration that fits the dive; [unfitted] are those whose transmitter
/// sits on a configuration while none, or more than one, fits (issue
/// #5323). Nothing is guessed for an unfitted tank, so its role is still
/// the computer's, and it is the diver's to pick a configuration for.
({Set<int> setUp, Set<int> unfitted}) transmitterRegistryReach(
  List<TankData> tanks,
  TransmitterMatcher matcher, {
  required String? computerId,
  required DiveMode? diveMode,
}) {
  final configuration = _fittingConfiguration(
    tanks,
    matcher,
    computerId: computerId,
    diveMode: diveMode,
  );
  final setUp = <int>{};
  final unfitted = <int>{};
  for (final tank in tanks) {
    final placed = _placedOf(matcher, tank, computerId: computerId);
    if (placed != null) {
      final fits = configuration?.cylinderByTransmitter.containsKey(
        placed.transmitterEquipmentId,
      );
      (fits ?? false ? setUp : unfitted).add(tank.index);
    } else if (matcher.match(
          serial: tank.transmitterSerial,
          computerId: computerId,
          index: tank.index,
        ) !=
        null) {
      setUp.add(tank.index);
    }
  }
  return (setUp: setUp, unfitted: unfitted);
}

Transmitter? _placedOf(
  TransmitterMatcher matcher,
  TankData tank, {
  required String? computerId,
}) => matcher.placed(
  serial: tank.transmitterSerial,
  computerId: computerId,
  index: tank.index,
);

/// The one configuration [tanks]' placed transmitters fit, in [diveMode]
/// (null reads as open circuit), or null.
TransmitterConfiguration? _fittingConfiguration(
  List<TankData> tanks,
  TransmitterMatcher matcher, {
  required String? computerId,
  required DiveMode? diveMode,
}) => matcher.configurationFor({
  for (final tank in tanks)
    ?_placedOf(matcher, tank, computerId: computerId)?.transmitterEquipmentId,
}, diveMode ?? DiveMode.oc);

TankData _withSetup(
  TankData tank, {
  required TankRole role,
  required String? name,
  required double? volumeL,
  required double? workingPressureBar,
  required TankMaterial? material,
  String? equipmentId,
  String? presetName,
}) {
  final hasVolume = tank.volumeLiters != null && tank.volumeLiters! > 0;
  final hydrotank = tank.role == TankRole.hydrotank.name;
  return tank.copyWith(
    role: hydrotank ? tank.role : role.name,
    clearRoleSource: true,
    equipmentId: equipmentId,
    presetName: presetName,
    tankName: name,
    volumeLiters: hasVolume ? tank.volumeLiters : volumeL,
    workingPressure: tank.workingPressure ?? workingPressureBar,
    material: tank.material ?? material?.name,
  );
}
