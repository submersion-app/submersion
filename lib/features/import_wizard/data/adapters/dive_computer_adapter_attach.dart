part of 'dive_computer_adapter.dart';

/// Connecting a saved computer that has no direct connection yet (issue
/// #6331), kept beside the adapter so the adapter file does not grow further.
extension _DiveComputerAdapterAttach on DiveComputerAdapter {
  /// Takes [device] as the saved computer [id], unless a Bluetooth address
  /// says it already is another one: that record keeps it, and the summary
  /// names it. A USB port names the cable rather than the computer, so it
  /// never overrules the diver's choice.
  ///
  /// Decided anew for each device, as the diver can go back and choose
  /// another.
  Future<void> _resolveAttached(String id, DiscoveredDevice device) async {
    _computer = null;
    _attachTarget = null;
    _resolvedByAddress = false;
    _boundToOtherItemId = null;
    final target = await _computerRepository.getComputerById(id);
    if (target == null ||
        device.connectionType == DeviceConnectionType.ble ||
        device.connectionType == DeviceConnectionType.bluetoothClassic) {
      await _resolveByAddress(device);
    }
    if (target == null) return;
    final known = _computer;
    if (known != null && known.id != id) {
      _boundToOtherItemId = known.equipmentId;
      return;
    }
    _computer = target;
    _attachTarget = target;
    DiveComputerAdapter._log.info(
      'Computer match: $id, chosen by the diver, for ${device.address}',
    );
  }

  /// Writes what [device] says about itself onto the attached record. Its
  /// make and model replace a file's spelling of them: the next download
  /// looks the driver up by both. The name stays.
  ///
  /// Bookkeeping: a failure is logged, never thrown (#2439).
  Future<void> _saveAttachedDevice(
    DiscoveredDevice device,
    String connectionType,
    String? reportedProduct,
  ) async {
    final target = _attachTarget;
    if (target == null) return;
    try {
      // The download has just written the serial and firmware to the record.
      final stored =
          await _computerRepository.getComputerById(target.id) ?? target;
      final updated = stored.copyWith(
        manufacturer: device.manufacturer ?? stored.manufacturer,
        model: reportedProduct ?? device.model ?? stored.model,
        connectionType: connectionType,
        bluetoothAddress: device.address,
      );
      await _computerRepository.updateComputer(updated, downloadStart: stored);
      _computer = updated;
    } catch (e, stackTrace) {
      DiveComputerAdapter._log.error(
        'Could not save the device of ${target.displayName}',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }
}
