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

  /// Lets go of the attached record when the serial the download reported
  /// already belongs to another saved computer, such as one connected on
  /// another device: the dives go there, and the summary names it. A target
  /// with a serial of its own was compared with that one already.
  Future<void> _yieldToOwnerOfSerial(
    DiscoveredDevice device,
    String? serialNumber,
    String? reportedProduct,
  ) async {
    final target = _attachTarget;
    final serial = serialNumber?.trim() ?? '';
    if (target == null ||
        serial.isEmpty ||
        (target.serialNumber?.trim().isNotEmpty ?? false)) {
      return;
    }
    final owner = await _findBySerial(device, serial, reportedProduct);
    if (owner == null || owner.id == target.id) return;
    _computer = null;
    _attachTarget = null;
    _boundToOtherItemId = owner.equipmentId;
    DiveComputerAdapter._log.info(
      'Not connecting ${target.id}: serial $serial belongs to ${owner.id}',
    );
  }

  /// Writes what [device] says about itself onto the attached record. Its
  /// make and model replace a file's spelling of them: the next download
  /// looks the driver up by both. The name stays, as does a saved serial,
  /// which may be the other Shearwater spelling of the reported one.
  ///
  /// Bookkeeping: a failure is logged, never thrown (#2439).
  Future<void> _saveAttachedDevice(
    DiscoveredDevice device,
    String connectionType, {
    required String? serialNumber,
    required String? firmwareVersion,
    required String? reportedProduct,
  }) async {
    final target = _attachTarget;
    if (target == null) return;
    String? known(String? value) =>
        value == null || value.trim().isEmpty ? null : value.trim();
    try {
      final stored =
          await _computerRepository.getComputerById(target.id) ?? target;
      final updated = stored.copyWith(
        manufacturer: device.manufacturer ?? stored.manufacturer,
        model: reportedProduct ?? device.model ?? stored.model,
        serialNumber: known(stored.serialNumber) ?? known(serialNumber),
        firmwareVersion: known(firmwareVersion) ?? stored.firmwareVersion,
        connectionType: connectionType,
        bluetoothAddress: device.address,
      );
      await _computerRepository.updateComputer(updated, downloadStart: stored);
      _computer = updated;
      await _reportFirmwareOf(updated, firmwareVersion, stored.firmwareVersion);
    } catch (e, stackTrace) {
      DiveComputerAdapter._log.error(
        'Could not save the device of ${target.displayName}',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }
}
