import 'package:equatable/equatable.dart';

/// Represents a dive computer device that records dive data.
///
/// Stores device information, connection details, and download history.
class DiveComputer extends Equatable {
  /// Unique identifier
  final String id;

  /// Owner diver ID
  final String? diverId;

  /// User-given name for this computer
  final String name;

  /// Manufacturer (e.g., "Shearwater", "Suunto", "Garmin")
  final String? manufacturer;

  /// Model name (e.g., "Perdix 2", "D5", "Descent Mk2i")
  final String? model;

  /// Serial number
  final String? serialNumber;

  /// Firmware version reported by the device
  final String? firmwareVersion;

  /// Connection type (e.g., "bluetooth", "usb", "infrared")
  final String? connectionType;

  /// Bluetooth MAC address or identifier
  final String? bluetoothAddress;

  /// Timestamp of last successful download
  final DateTime? lastDownload;

  /// Fingerprint of the newest dive from the last successful import.
  /// Used for incremental downloads -- libdivecomputer stops at this dive.
  final String? lastDiveFingerprint;

  /// Number of distinct dives this computer recorded, "Dives imported":
  /// counted by the repository from its data sources and the dives
  /// attributed to it (issue #4846), not the stored download counter.
  final int diveCount;

  /// Whether this is the user's primary/favorite computer
  final bool isFavorite;

  /// Excludes this computer from auto-download even when the global
  /// auto-connect switch is on (issue #3361).
  final bool autoDownloadDisabled;

  /// This computer has no sidemount mode, and its diver logs a sidemount pair
  /// as two gases, the second a stand-in mix (issue #5484). See
  /// [standInSetting].
  final bool sidemountStandIn;

  /// Which transmitter carries the real gas while [sidemountStandIn] is on:
  /// 0 for Transmitter 1, 1 for Transmitter 2.
  final int standInRealSlot;

  /// Which transmitter's cylinder is on the left while [sidemountStandIn] is
  /// on: 0 for Transmitter 1, 1 for Transmitter 2.
  final int standInLeftSlot;

  /// Only carried as a backup (issue #6410): merging its recording into
  /// another computer's dive leaves out the cylinders only it lists, unless
  /// they hold pressures or a gas switch.
  final bool isBackup;

  /// Additional notes
  final String notes;

  /// The equipment row representing this device as gear, its gear twin (v175).
  ///
  /// Null when the user has deleted that gear item, which is permanent: only a
  /// genuine computer registration mints a twin, so nothing re-creates it.
  final String? equipmentId;

  /// When this record was created
  final DateTime createdAt;

  /// When this record was last updated
  final DateTime updatedAt;

  const DiveComputer({
    required this.id,
    this.diverId,
    required this.name,
    this.manufacturer,
    this.model,
    this.serialNumber,
    this.firmwareVersion,
    this.connectionType,
    this.bluetoothAddress,
    this.lastDownload,
    this.lastDiveFingerprint,
    this.diveCount = 0,
    this.isFavorite = false,
    this.autoDownloadDisabled = false,
    this.sidemountStandIn = false,
    this.standInRealSlot = 0,
    this.standInLeftSlot = 0,
    this.isBackup = false,
    this.notes = '',
    this.equipmentId,
    required this.createdAt,
    required this.updatedAt,
  });

  /// The sidemount stand-in setting a download or re-parse applies (issue
  /// #5484), or null while it is off. The shape of `StandInSetting`.
  ({int realSlot, int leftSlot})? get standInSetting => sidemountStandIn
      ? (realSlot: standInRealSlot, leftSlot: standInLeftSlot)
      : null;

  /// Full display name combining manufacturer and model
  String get fullName => fullNameOf(name, manufacturer, model);

  /// Short display name for lists
  String get displayName => displayNameOf(name, manufacturer, model);

  /// [fullName] for a computer known only by its columns, as a query over
  /// several tables returns it.
  static String fullNameOf(String name, String? manufacturer, String? model) {
    if (manufacturer != null && model != null) return '$manufacturer $model';
    return model ?? manufacturer ?? name;
  }

  /// [displayName] for a computer known only by its columns.
  static String displayNameOf(
    String name,
    String? manufacturer,
    String? model,
  ) => name.isNotEmpty ? name : fullNameOf(name, manufacturer, model);

  /// The model and maker of the computer Apple Health dives are attributed
  /// to (issue #637).
  static const appleWatchModel = 'Apple Watch';
  static const appleWatchManufacturer = 'Apple';

  /// What an Apple Watch recording is called once its computer is deleted and
  /// only a name is left on it: the model, or the [fullName].
  static const appleWatchNames = [
    appleWatchModel,
    '$appleWatchManufacturer $appleWatchModel',
  ];

  /// The diver's Apple Watch, whose dives come from Apple Health rather
  /// than a download.
  bool get isAppleWatch =>
      manufacturer == appleWatchManufacturer && model == appleWatchModel;

  /// The fingerprint the next incremental download resumes after, or null
  /// when there is none. An empty [lastDiveFingerprint] (left by a backend
  /// that hands over no fingerprint) counts as none (issue #5820).
  String? get resumeMarker {
    final marker = lastDiveFingerprint;
    return marker == null || marker.isEmpty ? null : marker;
  }

  /// Create a new dive computer with minimal info
  factory DiveComputer.create({
    required String id,
    required String name,
    String? diverId,
    String? manufacturer,
    String? model,
  }) {
    final now = DateTime.now();
    return DiveComputer(
      id: id,
      diverId: diverId,
      name: name,
      manufacturer: manufacturer,
      model: model,
      createdAt: now,
      updatedAt: now,
    );
  }

  DiveComputer copyWith({
    String? id,
    String? diverId,
    String? name,
    String? manufacturer,
    String? model,
    String? serialNumber,
    String? firmwareVersion,
    String? connectionType,
    String? bluetoothAddress,
    DateTime? lastDownload,
    String? lastDiveFingerprint,
    int? diveCount,
    bool? isFavorite,
    bool? autoDownloadDisabled,
    bool? sidemountStandIn,
    int? standInRealSlot,
    int? standInLeftSlot,
    bool? isBackup,
    String? notes,
    String? equipmentId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return DiveComputer(
      id: id ?? this.id,
      diverId: diverId ?? this.diverId,
      name: name ?? this.name,
      manufacturer: manufacturer ?? this.manufacturer,
      model: model ?? this.model,
      serialNumber: serialNumber ?? this.serialNumber,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      connectionType: connectionType ?? this.connectionType,
      bluetoothAddress: bluetoothAddress ?? this.bluetoothAddress,
      lastDownload: lastDownload ?? this.lastDownload,
      lastDiveFingerprint: lastDiveFingerprint ?? this.lastDiveFingerprint,
      diveCount: diveCount ?? this.diveCount,
      isFavorite: isFavorite ?? this.isFavorite,
      autoDownloadDisabled: autoDownloadDisabled ?? this.autoDownloadDisabled,
      sidemountStandIn: sidemountStandIn ?? this.sidemountStandIn,
      standInRealSlot: standInRealSlot ?? this.standInRealSlot,
      standInLeftSlot: standInLeftSlot ?? this.standInLeftSlot,
      isBackup: isBackup ?? this.isBackup,
      notes: notes ?? this.notes,
      equipmentId: equipmentId ?? this.equipmentId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    diverId,
    name,
    manufacturer,
    model,
    serialNumber,
    firmwareVersion,
    connectionType,
    bluetoothAddress,
    lastDownload,
    lastDiveFingerprint,
    diveCount,
    isFavorite,
    autoDownloadDisabled,
    sidemountStandIn,
    standInRealSlot,
    standInLeftSlot,
    isBackup,
    notes,
    equipmentId,
    createdAt,
    updatedAt,
  ];
}

/// Connection types for dive computers
enum DiveComputerConnectionType {
  bluetooth('Bluetooth'),
  usb('USB'),
  infrared('Infrared'),
  wifi('WiFi'),
  manual('Manual Entry');

  final String displayName;
  const DiveComputerConnectionType(this.displayName);
}
