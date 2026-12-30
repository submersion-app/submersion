import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/dive_computer/domain/entities/device_model.dart';
import 'package:submersion/features/dive_computer/domain/services/known_computer_reacquisition.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';

DiveComputer _computer({
  String? manufacturer = 'Ratio',
  String? model = 'iX3M 2021 GPS Fancy',
}) {
  final now = DateTime(2026, 8, 31);
  return DiveComputer(
    id: 'dc-1',
    name: 'Ratio iX3M 2021 GPS Fancy',
    manufacturer: manufacturer,
    model: model,
    connectionType: 'bluetooth',
    bluetoothAddress: 'CBB1EC06-5D7C-4F20-7A6C-98BBB2F8F631',
    createdAt: now,
    updatedAt: now,
  );
}

DiscoveredDevice _device(
  String address, {
  String? manufacturer = 'Ratio',
  String? model = 'iX3M 2021 GPS Fancy',
  String name = 'RATIO-074691',
  DeviceConnectionType connectionType = DeviceConnectionType.ble,
}) => DiscoveredDevice(
  id: address,
  name: name,
  connectionType: connectionType,
  address: address,
  recognizedModel: manufacturer == null || model == null
      ? null
      : DeviceModel(
          id: 'ratio_ix3m',
          manufacturer: manufacturer,
          model: model,
          connectionTypes: const [DeviceConnectionType.ble],
          dcModel: 96,
        ),
  discoveredAt: DateTime(2026, 8, 31),
);

void main() {
  group('canFindByScan', () {
    DiveComputer computer({
      String? manufacturer = 'Shearwater',
      String? model = 'Perdix',
      String? connectionType = 'bluetooth',
      String? address,
    }) => DiveComputer(
      id: 'dc-1',
      name: 'Perdix',
      manufacturer: manufacturer,
      model: model,
      connectionType: connectionType,
      bluetoothAddress: address,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    test('a BLE computer with an address', () {
      expect(canFindByScan(computer(address: 'AA')), isTrue);
    });

    test('a record from before the type was written, with an address', () {
      expect(
        canFindByScan(computer(connectionType: null, address: 'AA')),
        isTrue,
      );
    });

    test('a BLE computer saved elsewhere, by its make and model', () {
      expect(canFindByScan(computer()), isTrue);
    });

    test('not one with neither an address nor a model to look for', () {
      expect(canFindByScan(computer(model: null)), isFalse);
      expect(canFindByScan(computer(manufacturer: 'Garmin')), isFalse);
    });

    test('not a file-imported record, which has no type', () {
      expect(canFindByScan(computer(connectionType: null)), isFalse);
    });

    test('not another transport, even with an address', () {
      for (final type in ['usb', 'bluetoothClassic', 'infrared', 'cloud']) {
        expect(
          canFindByScan(computer(connectionType: type, address: 'AA')),
          isFalse,
          reason: type,
        );
      }
    });
  });

  // Issue #1423: a saved Ratio iX3M on iPhone stopped downloading once the
  // CoreBluetooth identifier stored as its address changed. The scan saw the
  // computer under its new identifier but only an exact address match was
  // accepted, so the download fell back to the stale one and never connected.
  group('sameModelFallbackDevice', () {
    const stale = 'CBB1EC06-5D7C-4F20-7A6C-98BBB2F8F631';
    const fresh = 'C4E774E2-7D1F-DB41-EBD3-69D345D782F3';

    test('returns the only device recognized as the saved model', () {
      final match = sameModelFallbackDevice(
        computer: _computer(),
        discovered: [_device(fresh)],
      );
      expect(match?.address, fresh);
    });

    test('returns null when nothing of that model advertised', () {
      expect(
        sameModelFallbackDevice(computer: _computer(), discovered: const []),
        isNull,
      );
      expect(
        sameModelFallbackDevice(
          computer: _computer(),
          discovered: [
            _device(fresh, manufacturer: 'Shearwater', model: 'Perdix 2'),
          ],
        ),
        isNull,
      );
    });

    test('returns null when two devices of the saved model advertised', () {
      // Two Ratios at the dive site: nothing says which one is the saved
      // computer, so the caller keeps the stored address.
      expect(
        sameModelFallbackDevice(
          computer: _computer(),
          discovered: [_device(fresh), _device(stale)],
        ),
        isNull,
      );
    });

    test('ignores a same-model device on another transport', () {
      // Only a Bluetooth address goes stale this way; a USB port for the
      // same model is not a stand-in for the saved Bluetooth computer.
      expect(
        sameModelFallbackDevice(
          computer: _computer(),
          discovered: [
            _device('/dev/ttyUSB0', connectionType: DeviceConnectionType.usb),
          ],
        ),
        isNull,
      );
    });

    test('ignores devices libdivecomputer did not recognize', () {
      expect(
        sameModelFallbackDevice(
          computer: _computer(),
          discovered: [_device(fresh, manufacturer: null, model: null)],
        ),
        isNull,
      );
    });

    test('matches manufacturer and model ignoring case and surrounding '
        'whitespace, like findByHardwareIdentity', () {
      final match = sameModelFallbackDevice(
        computer: _computer(
          manufacturer: ' ratio ',
          model: 'IX3M 2021 GPS FANCY',
        ),
        discovered: [_device(fresh)],
      );
      expect(match?.address, fresh);
    });

    test('returns null when the saved computer has no model identity', () {
      expect(
        sameModelFallbackDevice(
          computer: _computer(manufacturer: null),
          discovered: [_device(fresh)],
        ),
        isNull,
      );
      expect(
        sameModelFallbackDevice(
          computer: _computer(model: ''),
          discovered: [_device(fresh)],
        ),
        isNull,
      );
    });
  });

  // Issue #422: a download relabels a Cressi to the model it reports, while
  // Cressi's Bluetooth adapter keeps advertising the Cartesio's model code.
  group('interchangeable BLE models', () {
    const address = 'D1:2C:3B:4A:59:68';

    test('a relabeled Cressi is found under its scan-time model', () {
      final scanned = _device(
        address,
        manufacturer: 'Cressi',
        model: 'Cartesio',
      );
      expect(
        sameModelFallbackDevice(
          computer: _computer(manufacturer: 'Cressi', model: 'Donatello'),
          discovered: [scanned],
        ),
        same(scanned),
      );
    });

    test('two Cressi candidates are still ambiguous', () {
      expect(
        sameModelFallbackDevice(
          computer: _computer(manufacturer: 'Cressi', model: 'Donatello'),
          discovered: [
            _device(address, manufacturer: 'Cressi', model: 'Cartesio'),
            _device(
              'E1:2C:3B:4A:59:68',
              manufacturer: 'Cressi',
              model: 'Donatello',
            ),
          ],
        ),
        isNull,
      );
    });

    test('a Cressi Leonardo (another family) is not interchangeable', () {
      expect(
        sameModelFallbackDevice(
          computer: _computer(manufacturer: 'Cressi', model: 'Donatello'),
          discovered: [
            _device(address, manufacturer: 'Cressi', model: 'Leonardo'),
          ],
        ),
        isNull,
      );
    });

    test('the Cressi group matches the Goa rows in descriptor.c', () {
      final source = File(
        p.join(
          'packages',
          'libdivecomputer_plugin',
          'third_party',
          'libdivecomputer',
          'src',
          'descriptor.c',
        ),
      ).readAsStringSync();
      final rows = RegExp(
        r'\{"Cressi",\s*"([^"]+)",\s*DC_FAMILY_CRESSI_GOA',
      ).allMatches(source).map((m) => m.group(1)!.toLowerCase()).toSet();
      expect(rows, isNotEmpty);
      expect(interchangeableBleModels['cressi'], rows);
    });

    // Issue #5877: a Perdix AI advertises plain "Perdix", so it is scanned
    // as one and relabeled by its download to the model it reports.
    test('a relabeled Perdix AI is found under its scan-time model', () {
      final scanned = _device(
        address,
        manufacturer: 'Shearwater',
        model: 'Perdix',
      );
      expect(
        sameModelFallbackDevice(
          computer: _computer(manufacturer: 'Shearwater', model: 'Perdix AI'),
          discovered: [scanned],
        ),
        same(scanned),
      );
    });

    test('a Perdix 2 advertises its own name and is not interchangeable', () {
      expect(
        sameModelFallbackDevice(
          computer: _computer(manufacturer: 'Shearwater', model: 'Perdix AI'),
          discovered: [
            _device(address, manufacturer: 'Shearwater', model: 'Perdix 2'),
          ],
        ),
        isNull,
      );
    });

    // The Shearwater rows a download can relabel to: a Bluetooth row no
    // advertised name lands on, with a model code no advertised row shares
    // (a Petrel 2 reports the Petrel's code, so it is never relabeled). Each
    // is paired with the longest advertised name its product starts with.
    // The map holds one group per manufacturer, so a second, separate pair
    // must fail here rather than be merged into this one.
    test('the Shearwater group matches descriptor.c', () {
      final source = File(
        p.join(
          'packages',
          'libdivecomputer_plugin',
          'third_party',
          'libdivecomputer',
          'src',
          'descriptor.c',
        ),
      ).readAsStringSync();
      // The definition, not a forward declaration: its body opens with the
      // advertised-name list.
      final filter = RegExp(
        r'dc_filter_shearwater \([^)]*\)\s*\{\s*'
        r'static const char \* const bluetooth\[\] = \{(.*?)\};',
        dotAll: true,
      ).firstMatch(source)!;
      final advertised = RegExp(r'"([^"]+)"')
          .allMatches(filter.group(1)!)
          .map((m) => m.group(1)!.toLowerCase())
          .toSet();
      final rows = [
        for (final m in RegExp(
          r'\{"Shearwater",\s*"([^"]+)",\s*DC_FAMILY_SHEARWATER_PETREL,'
          r'\s*(\d+),([^,]*),',
        ).allMatches(source))
          (
            product: m.group(1)!.toLowerCase(),
            code: int.parse(m.group(2)!),
            ble: m.group(3)!.contains(RegExp(r'DC_TRANSPORT_BLE\b')),
          ),
      ];
      final advertisedCodes = {
        for (final r in rows)
          if (advertised.contains(r.product)) r.code,
      };
      final pairs = <String, Set<String>>{};
      for (final r in rows) {
        if (!r.ble ||
            advertised.contains(r.product) ||
            advertisedCodes.contains(r.code)) {
          continue;
        }
        final scannedAs = advertised
            .where((name) => r.product.startsWith(name))
            .reduce((a, b) => a.length >= b.length ? a : b);
        (pairs[scannedAs] ??= {scannedAs}).add(r.product);
      }
      expect(pairs, hasLength(1));
      expect(interchangeableBleModels['shearwater'], pairs.values.single);
    });
  });

  // Issue #3710: a Bluetooth computer saved on another device has no address
  // here, so the download step looks for it by make and model alone.
  group('canFindByModel', () {
    test('a computer naming its make and model can be looked for', () {
      expect(canFindByModel(_computer()), isTrue);
    });

    test('a missing or blank make or model cannot be matched', () {
      expect(canFindByModel(_computer(manufacturer: null)), isFalse);
      expect(canFindByModel(_computer(model: '  ')), isFalse);
    });

    test('a Garmin is never looked for, whatever its case', () {
      expect(
        canFindByModel(_computer(manufacturer: ' GARMIN ', model: 'Descent')),
        isFalse,
      );
    });
  });

  // Issue #3361: the auto-connect scan matches no computer by model when
  // another of the diver's computers shares that model.
  group('isSameSavedModel', () {
    test('ignores case and surrounding whitespace', () {
      expect(
        isSameSavedModel(
          _computer(),
          _computer(manufacturer: ' RATIO ', model: 'ix3m 2021 gps fancy'),
        ),
        isTrue,
      );
    });

    test('a different model, or a different maker, is not the same', () {
      expect(isSameSavedModel(_computer(), _computer(model: 'iX3M')), isFalse);
      expect(
        isSameSavedModel(_computer(), _computer(manufacturer: 'Shearwater')),
        isFalse,
      );
    });

    test('interchangeable Cressi models count as one', () {
      expect(
        isSameSavedModel(
          _computer(manufacturer: 'Cressi', model: 'Donatello'),
          _computer(manufacturer: 'Cressi', model: 'Cartesio'),
        ),
        isTrue,
      );
    });

    test('a record missing its model is like no other', () {
      expect(
        isSameSavedModel(_computer(model: null), _computer(model: null)),
        isFalse,
      );
    });
  });

  group('deviceFitsSavedComputer (issue #6331)', () {
    bool fits(String? make, String? model, {String found = 'Teric'}) =>
        deviceFitsSavedComputer(
          _device('AA', manufacturer: 'Shearwater', model: found),
          _computer(manufacturer: make, model: model),
        );

    test('however the file split the name', () {
      expect(fits('Shearwater', 'Teric'), isTrue);
      expect(fits(null, 'Shearwater Teric'), isTrue);
      expect(fits('Shearwater', 'Shearwater Teric'), isTrue);
      expect(fits(' shearwater ', 'TERIC'), isTrue);
    });

    test('not another model or make', () {
      expect(fits('Shearwater', 'Perdix'), isFalse);
      expect(fits(null, 'Shearwater Perdix'), isFalse);
      expect(fits('Suunto', 'Teric'), isFalse);
    });

    test('when either side names no model', () {
      expect(fits('Shearwater', null), isTrue);
      expect(
        deviceFitsSavedComputer(
          _device('AA', manufacturer: null, model: null),
          _computer(),
        ),
        isTrue,
      );
    });
  });

  test('isGarminComputer reads either way a file names it', () {
    bool garmin(String? make, String? model) =>
        isGarminComputer(_computer(manufacturer: make, model: model));
    expect(garmin('Garmin', 'Descent G2'), isTrue);
    expect(garmin(null, 'Garmin Descent G2'), isTrue);
    expect(garmin('Shearwater', 'Teric'), isFalse);
    expect(garmin(null, null), isFalse);
  });
}
