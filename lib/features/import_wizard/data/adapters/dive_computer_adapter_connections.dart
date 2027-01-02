part of 'dive_computer_adapter.dart';

/// How a download's connection is matched and recorded (issue #3106), kept
/// beside the adapter so the adapter file does not grow further.
extension _DiveComputerAdapterConnections on DiveComputerAdapter {
  /// [DiveComputerAdapter.resolveKnownComputer]: a saved connection for the
  /// device's address first, then the legacy stored Bluetooth address. Each
  /// outcome is logged (issue #5820).
  Future<void> _resolveKnownComputer(DiscoveredDevice device) async {
    if (_attachComputerId case final id?) return _resolveAttached(id, device);
    if (computer != null) return;
    await _resolveByAddress(device);
  }

  /// Finds the saved computer already recorded at [device]'s address.
  Future<void> _resolveByAddress(DiscoveredDevice device) async {
    if (_activeDiverId.isNotEmpty && await _resolveByLocalConnection(device)) {
      DiveComputerAdapter._log.info(
        'Computer match: ${computer?.id} by the saved connection for '
        '${device.address}',
      );
      return;
    }
    if (_activeDiverId.isNotEmpty &&
        (device.connectionType == DeviceConnectionType.ble ||
            device.connectionType == DeviceConnectionType.bluetoothClassic)) {
      final existing = await _findAcrossProfiles(
        (diverId) => _computerRepository.findByBluetoothAddress(
          device.address,
          diverId: diverId,
        ),
      );
      if (existing != null) {
        _computer = existing;
        _resolvedByAddress = true;
        DiveComputerAdapter._log.info(
          'Computer match: ${existing.id} by its stored Bluetooth address '
          '${device.address}',
        );
        return;
      }
    }
    DiveComputerAdapter._log.info(
      'Computer match: none for ${device.address} before the download; it '
      'will transfer without a saved marker',
    );
  }

  /// The saved computer with the hardware identity [device] reported.
  ///
  /// Only the serial is required (#3106): a blank manufacturer or model on
  /// either side is compatible, so a computer first registered by a file
  /// import is found here too.
  Future<DiveComputer?> _findBySerial(
    DiscoveredDevice device,
    String serialNumber,
    String? reportedProduct,
  ) async {
    final scannedModel = device.model?.trim();
    Future<DiveComputer?> find(String? model) => _findAcrossProfiles(
      (diverId) => _computerRepository.findByHardwareIdentity(
        manufacturer: device.manufacturer?.trim(),
        model: model,
        serialNumber: serialNumber,
        diverId: diverId,
      ),
    );
    final found = await find(reportedProduct ?? scannedModel);
    // A build before issue #422 saved the computer under the model it was
    // scanned as; find that record rather than creating a duplicate.
    if (found == null &&
        reportedProduct != null &&
        scannedModel?.isNotEmpty == true &&
        scannedModel != reportedProduct) {
      return find(scannedModel);
    }
    return found;
  }

  /// Whether this device's connections name the computer at [device]'s
  /// address (issue #3106), for any direct transport: a known USB computer
  /// is found by its port, which the Bluetooth-only legacy lookup never did,
  /// so its downloads resume from the stored fingerprint too.
  Future<bool> _resolveByLocalConnection(DiscoveredDevice device) async {
    final connections = _connections;
    if (connections == null) return false;
    try {
      final id = await _findAcrossProfiles(
        (diverId) => connections.computerIdForLocalAddress(
          address: device.address,
          diverId: diverId,
        ),
      );
      if (id == null) return false;
      final found = await _computerRepository.getComputerById(id);
      if (found == null) return false;
      _computer = found;
      _resolvedByAddress = true;
      return true;
    } catch (e, stackTrace) {
      DiveComputerAdapter._log.error(
        'Could not look up ${device.address} in the saved connections',
        error: e,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  /// Record the transport this download used on [_computer] (issue #3106).
  ///
  /// A saved computer can be matched by make and model alone (issue #1423),
  /// so a reported serial that is not the stored one means another unit
  /// answered, and nothing about that connection belongs on this record.
  /// Bookkeeping: a failure is logged, never thrown (#2439).
  Future<void> _recordDirectConnection(
    DiscoveredDevice device,
    String? reportedSerial,
  ) async {
    final computer = this.computer;
    final connections = _connections;
    if (computer == null || connections == null) return;
    final stored = computer.serialNumber?.trim() ?? '';
    final reported = reportedSerial?.trim() ?? '';
    if (_reportsAnotherComputer(computer, device, reportedSerial)) {
      DiveComputerAdapter._log.warning(
        'Not recording ${device.address} for ${computer.displayName}: it '
        'reported serial $reported, the record holds $stored',
      );
      return;
    }
    try {
      await connections.recordConnection(
        computerId: computer.id,
        kind: DiveComputerConnectionKind.fromDevice(device.connectionType),
        address: device.address,
      );
    } catch (e, stackTrace) {
      DiveComputerAdapter._log.error(
        'Could not record the connection for ${computer.displayName}',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Whether the download from [device] reported a serial that is not
  /// [computer]'s, which means another unit answered.
  ///
  /// [DiveComputerAdapterUnitCheck.reportsAnotherUnit] is the public face.
  bool _reportsAnotherComputer(
    DiveComputer computer,
    DiscoveredDevice device,
    String? reportedSerial,
  ) {
    final stored = computer.serialNumber?.trim() ?? '';
    final reported = reportedSerial?.trim() ?? '';
    if (stored.isEmpty || reported.isEmpty) return false;
    return !computerSerialsMatch(
      stored,
      reported,
      shearwater: shearwaterPair(
        manufacturerA: computer.manufacturer,
        modelA: computer.model,
        manufacturerB: device.manufacturer,
        modelB: device.model,
      ),
    );
  }
}

/// The serial check a download step needs before importing from a device it
/// adopted by make and model alone (issue #3710).
extension DiveComputerAdapterUnitCheck on DiveComputerAdapter {
  /// Whether the download from [device] reported a serial that is not the
  /// saved computer's, so another unit of the same model, such as a buddy's,
  /// answered. False when either serial is unknown.
  bool reportsAnotherUnit(DiscoveredDevice device, String? reportedSerial) {
    final known = computer;
    return known != null &&
        _reportsAnotherComputer(known, device, reportedSerial);
  }
}
