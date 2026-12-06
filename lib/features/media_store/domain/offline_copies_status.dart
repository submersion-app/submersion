/// Why the offline copies keeper is not downloading (issue #5443).
enum KeeperHold {
  /// Both switches are off.
  off,

  /// This device has no usable media store: nothing is fetched or removed.
  noStore,

  /// No network connection.
  offline,

  /// On mobile data with "Use mobile data" off.
  waitingForWifi,

  /// The device would fall below the free-space floor.
  lowStorage,

  /// Nothing holds it back: downloading, or everything is kept.
  none,
}

/// What the keeper is doing, for the Offline page.
class OfflineCopiesStatus {
  const OfflineCopiesStatus({
    this.hold = KeeperHold.none,
    this.freeBytes,
    this.currentName,
    this.currentBytes,
    this.currentTotal,
    this.running = false,
  });

  final KeeperHold hold;

  /// Free bytes on the kept volume, when [hold] is [KeeperHold.lowStorage].
  final int? freeBytes;

  /// The file being downloaded, its bytes so far and its size.
  final String? currentName;
  final int? currentBytes;
  final int? currentTotal;

  /// A pass is under way.
  final bool running;

  OfflineCopiesStatus copyWith({
    KeeperHold? hold,
    int? freeBytes,
    String? currentName,
    int? currentBytes,
    int? currentTotal,
    bool? running,
    bool clearCurrent = false,
    bool clearFree = false,
  }) => OfflineCopiesStatus(
    hold: hold ?? this.hold,
    freeBytes: clearFree ? null : freeBytes ?? this.freeBytes,
    currentName: clearCurrent ? null : currentName ?? this.currentName,
    currentBytes: clearCurrent ? null : currentBytes ?? this.currentBytes,
    currentTotal: clearCurrent ? null : currentTotal ?? this.currentTotal,
    running: running ?? this.running,
  );
}
