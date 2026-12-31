import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// One registered air-integration transmitter and the cylinder it feeds.
///
/// Identity is the transmitter serial the dive computer reports, or, for
/// parsers that report none, the (dive computer, channel index) pair. The
/// spec fields are a snapshot copied from a preset or a gear cylinder at edit
/// time; a later preset edit never rewrites an entry.
class Transmitter extends Equatable {
  final String id;
  final String? diverId;
  final String? transmitterSerial;
  final String? diveComputerId;
  final int? channelIndex;
  final String label;
  final TankRole role;
  final double? volumeL;
  final double? workingPressureBar;
  final TankMaterial? material;
  final String? presetName;
  final String? equipmentId;

  /// The transmitter gear item this entry is, beside [equipmentId], the
  /// cylinder it feeds (condition phase 3b). The dropout rules read an
  /// item's serials through it.
  final String? transmitterEquipmentId;

  /// False for an entry the app created from a download and the diver has
  /// not saved yet (issue #3676).
  final bool isConfigured;

  /// Whether the diver moves this transmitter between rented cylinders
  /// (issue #5838). It then names no cylinder and is set up all the same;
  /// [equipmentId] is null while this is set.
  final bool onRentalCylinders;

  /// Whether a cylinder of one of the diver's configurations names this
  /// transmitter (issue #5323). Read alongside the entry, never stored on
  /// it: such a transmitter moves between cylinders, so downloads set it up
  /// from the configuration the dive fits rather than from this entry.
  final bool onConfiguration;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Transmitter({
    required this.id,
    this.diverId,
    this.transmitterSerial,
    this.diveComputerId,
    this.channelIndex,
    required this.label,
    this.role = TankRole.backGas,
    this.volumeL,
    this.workingPressureBar,
    this.material,
    this.presetName,
    this.equipmentId,
    this.transmitterEquipmentId,
    this.isConfigured = true,
    this.onRentalCylinders = false,
    this.onConfiguration = false,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Whether the entry carries a usable serial in the canonical sense: a
  /// whitespace-only or all-zero value counts as none, matching how the
  /// matcher and the repository treat it.
  bool get hasSerial => normalizeTransmitterSerial(transmitterSerial) != null;

  bool get hasChannel => diveComputerId != null && channelIndex != null;

  /// Whether the diver set this transmitter up (issue #3676): saved it, and
  /// named the cylinder it feeds by a gear link or a size, said it goes on
  /// rental cylinders (issue #5838), or placed it on a configuration's
  /// cylinder (issue #5323). A transmitter that is not set up is what the
  /// unknown-transmitter nudge asks about.
  bool get isSetUp =>
      onConfiguration ||
      (isConfigured &&
          (onRentalCylinders || equipmentId != null || (volumeL ?? 0) > 0));

  /// Whether the entry is only what a download left: the diver neither saved
  /// it nor placed its item on a configuration's cylinder, which leaves
  /// [isConfigured] false.
  bool get isDownloadPlaceholder => !isConfigured && !onConfiguration;

  /// Orders entries that share a key, the one that stands for it last. An
  /// older row, or a download that did not know the diver's 076287 for its
  /// 76287, can leave several (issue #3367): a download's placeholder, then
  /// one the diver saved, then one set up, then one a configuration's
  /// cylinder names, and the latest among equals. The id settles a tie, so
  /// every device picks the same one. `transmitterKeyOfTankSql` is the same
  /// order in SQL.
  static int byPreference(Transmitter a, Transmitter b) {
    int rank(Transmitter t) => switch (t) {
      _ when t.onConfiguration => 3,
      _ when t.isSetUp => 2,
      _ when t.isConfigured => 1,
      _ => 0,
    };
    final byRank = rank(a).compareTo(rank(b));
    if (byRank != 0) return byRank;
    final byTime = a.updatedAt.compareTo(b.updatedAt);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  }

  /// The one of [entries] that stands for the canonical [serial], by
  /// [byPreference], or null when none holds it.
  static Transmitter? forSerial(Iterable<Transmitter> entries, String serial) {
    final matches = [
      for (final t in entries)
        if (normalizeTransmitterSerial(t.transmitterSerial) == serial) t,
    ];
    if (matches.isEmpty) return null;
    return matches.reduce((a, b) => byPreference(a, b) > 0 ? a : b);
  }

  /// The canonical serials of [entries], for membership checks against tank
  /// serials that are normalized the same way. Rows can arrive raw through a
  /// sync payload, so the repository's write-time normalization is not
  /// enough on its own; blank and all-zero values are dropped here too.
  static Set<String> knownSerials(Iterable<Transmitter> entries) => {
    for (final t in entries) ?normalizeTransmitterSerial(t.transmitterSerial),
  };

  /// The canonical serials of each Transmitter gear item's keys, for
  /// matching a configuration cylinder that names a transmitter to the tank
  /// it reported (issue #5323).
  static Map<String, Set<String>> serialsByItem(Iterable<Transmitter> entries) {
    final byItem = <String, Set<String>>{};
    for (final t in entries) {
      final item = t.transmitterEquipmentId;
      final serial = normalizeTransmitterSerial(t.transmitterSerial);
      if (item == null || serial == null) continue;
      byItem.putIfAbsent(item, () => <String>{}).add(serial);
    }
    return byItem;
  }

  /// The canonical serials of the entries in [entries] that are set up.
  static Set<String> setUpSerials(Iterable<Transmitter> entries) => {
    for (final t in entries)
      if (t.isSetUp) ?normalizeTransmitterSerial(t.transmitterSerial),
  };

  /// The canonical serials of the configured entries in [entries] that are
  /// used on rental cylinders (issue #5838): a tank reporting one is rented,
  /// so it is never proposed as a cylinder to add to the diver's gear. Not
  /// one on a configuration's cylinder, whose setup is not used.
  static Set<String> rentalCylinderSerials(Iterable<Transmitter> entries) => {
    for (final t in entries)
      if (t.isConfigured && t.onRentalCylinders && !t.onConfiguration)
        ?normalizeTransmitterSerial(t.transmitterSerial),
  };

  Transmitter copyWith({
    String? id,
    String? diverId,
    bool clearDiverId = false,
    String? transmitterSerial,
    bool clearTransmitterSerial = false,
    String? diveComputerId,
    bool clearDiveComputerId = false,
    int? channelIndex,
    bool clearChannelIndex = false,
    String? label,
    TankRole? role,
    double? volumeL,
    bool clearVolumeL = false,
    double? workingPressureBar,
    bool clearWorkingPressureBar = false,
    TankMaterial? material,
    bool clearMaterial = false,
    String? presetName,
    bool clearPresetName = false,
    String? equipmentId,
    bool clearEquipmentId = false,
    String? transmitterEquipmentId,
    bool clearTransmitterEquipmentId = false,
    bool? isConfigured,
    bool? onRentalCylinders,
    bool? onConfiguration,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Transmitter(
    id: id ?? this.id,
    diverId: clearDiverId ? null : (diverId ?? this.diverId),
    transmitterSerial: clearTransmitterSerial
        ? null
        : (transmitterSerial ?? this.transmitterSerial),
    diveComputerId: clearDiveComputerId
        ? null
        : (diveComputerId ?? this.diveComputerId),
    channelIndex: clearChannelIndex
        ? null
        : (channelIndex ?? this.channelIndex),
    label: label ?? this.label,
    role: role ?? this.role,
    volumeL: clearVolumeL ? null : (volumeL ?? this.volumeL),
    workingPressureBar: clearWorkingPressureBar
        ? null
        : (workingPressureBar ?? this.workingPressureBar),
    material: clearMaterial ? null : (material ?? this.material),
    presetName: clearPresetName ? null : (presetName ?? this.presetName),
    equipmentId: clearEquipmentId ? null : (equipmentId ?? this.equipmentId),
    transmitterEquipmentId: clearTransmitterEquipmentId
        ? null
        : (transmitterEquipmentId ?? this.transmitterEquipmentId),
    isConfigured: isConfigured ?? this.isConfigured,
    onRentalCylinders: onRentalCylinders ?? this.onRentalCylinders,
    onConfiguration: onConfiguration ?? this.onConfiguration,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  /// This key with a transmitter's cylinder setup, marked configured: what
  /// saving one key writes onto the transmitter's other keys. A setup value
  /// left empty clears the key's own. On rental cylinders (issue #5838) the
  /// transmitter names no cylinder, so [cylinderId] is dropped.
  Transmitter withSetup({
    required TankRole role,
    String? cylinderId,
    double? volumeL,
    double? workingPressureBar,
    TankMaterial? material,
    String? presetName,
    bool onRentalCylinders = false,
  }) => copyWith(
    role: role,
    equipmentId: onRentalCylinders ? null : cylinderId,
    clearEquipmentId: onRentalCylinders || cylinderId == null,
    onRentalCylinders: onRentalCylinders,
    volumeL: volumeL,
    clearVolumeL: volumeL == null,
    workingPressureBar: workingPressureBar,
    clearWorkingPressureBar: workingPressureBar == null,
    material: material,
    clearMaterial: material == null,
    presetName: presetName,
    clearPresetName: presetName == null,
    isConfigured: true,
  );

  /// [withSetup] with [source]'s setup.
  Transmitter withSetupOf(Transmitter source) => withSetup(
    role: source.role,
    cylinderId: source.equipmentId,
    volumeL: source.volumeL,
    workingPressureBar: source.workingPressureBar,
    material: source.material,
    presetName: source.presetName,
    onRentalCylinders: source.onRentalCylinders,
  );

  /// Timestamps are excluded: they churn on every write and would defeat
  /// Riverpod's equality-based rebuild suppression. Mirrors CylinderConfig.
  @override
  List<Object?> get props => [
    id,
    diverId,
    transmitterSerial,
    diveComputerId,
    channelIndex,
    label,
    role,
    volumeL,
    workingPressureBar,
    material,
    presetName,
    equipmentId,
    transmitterEquipmentId,
    isConfigured,
    onRentalCylinders,
    onConfiguration,
  ];
}
