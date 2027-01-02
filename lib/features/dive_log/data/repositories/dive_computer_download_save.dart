import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart'
    as domain;

/// The columns a save of [computer] writes over the [stored] record.
///
/// A download saves the computer it loaded when it began ([downloadStart]),
/// so a column written while it ran (the diver editing the item, whose name
/// and notes the equipment repository mirrors onto the computer, a toggle on
/// the computer page, the import stamping its dive count, a sync pull) must
/// not go back to its start-of-download value (issue #5877). Each column
/// takes what the download changed and otherwise keeps what is stored. Where
/// both changed, the download's reading of the hardware wins, while the
/// diver's own text (name, notes) is kept; a relabel's rename then reaches
/// neither the computer nor its item.
///
/// With no [downloadStart] or no [stored] record, [computer] is written as
/// given.
db.DiveComputersCompanion diveComputerSaveColumns({
  required domain.DiveComputer computer,
  required db.DiveComputer? stored,
  required domain.DiveComputer? downloadStart,
  required int now,
}) {
  final start = downloadStart;
  T pick<T>(T storedValue, T startValue, T value, {bool storedWins = false}) {
    if (start == null || stored == null) return value;
    final storedChanged = storedValue != startValue;
    if (storedChanged && (storedWins || value == startValue)) {
      return storedValue;
    }
    return value == startValue ? storedValue : value;
  }

  return db.DiveComputersCompanion(
    name: Value(
      pick(stored?.name, start?.name, computer.name, storedWins: true) ??
          computer.name,
    ),
    manufacturer: Value(
      pick(stored?.manufacturer, start?.manufacturer, computer.manufacturer),
    ),
    model: Value(pick(stored?.model, start?.model, computer.model)),
    serialNumber: Value(
      pick(stored?.serialNumber, start?.serialNumber, computer.serialNumber),
    ),
    firmwareVersion: Value(
      pick(
        stored?.firmwareVersion,
        start?.firmwareVersion,
        computer.firmwareVersion,
      ),
    ),
    connectionType: Value(
      pick(
        stored?.connectionType,
        start?.connectionType,
        computer.connectionType,
      ),
    ),
    bluetoothAddress: Value(
      pick(
        stored?.bluetoothAddress,
        start?.bluetoothAddress,
        computer.bluetoothAddress,
      ),
    ),
    lastDownloadTimestamp: Value(
      pick(
        stored?.lastDownloadTimestamp,
        start?.lastDownload?.millisecondsSinceEpoch,
        computer.lastDownload?.millisecondsSinceEpoch,
      ),
    ),
    // The entity's count is counted from the dives the computer recorded,
    // not read from this column, so it is written as given.
    diveCount: Value(computer.diveCount),
    isFavorite: Value(
      pick(stored?.isFavorite, start?.isFavorite, computer.isFavorite) ??
          computer.isFavorite,
    ),
    autoDownloadDisabled: Value(
      pick(
            stored?.autoDownloadDisabled,
            start?.autoDownloadDisabled,
            computer.autoDownloadDisabled,
          ) ??
          computer.autoDownloadDisabled,
    ),
    sidemountStandIn: Value(
      pick(
            stored?.sidemountStandIn,
            start?.sidemountStandIn,
            computer.sidemountStandIn,
          ) ??
          computer.sidemountStandIn,
    ),
    standInRealSlot: Value(
      pick(
            stored?.standInRealSlot,
            start?.standInRealSlot,
            computer.standInRealSlot,
          ) ??
          computer.standInRealSlot,
    ),
    standInLeftSlot: Value(
      pick(
            stored?.standInLeftSlot,
            start?.standInLeftSlot,
            computer.standInLeftSlot,
          ) ??
          computer.standInLeftSlot,
    ),
    isBackup: Value(
      pick(stored?.isBackup, start?.isBackup, computer.isBackup) ??
          computer.isBackup,
    ),
    notes: Value(
      pick(stored?.notes, start?.notes, computer.notes, storedWins: true) ??
          computer.notes,
    ),
    updatedAt: Value(now),
  );
}
