import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/firmware/domain/firmware_catalogue.dart';
import 'package:submersion/features/firmware/domain/firmware_status.dart';
import 'package:submersion/features/firmware/presentation/providers/firmware_catalogue_providers.dart';
import 'package:submersion/features/firmware/presentation/providers/firmware_status_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

/// The firmware status of the active diver's gear (issue #5104).
void main() {
  late String sample;

  setUpAll(() {
    sample = File(
      p.join('test', 'fixtures', 'firmware_catalogue', 'sample.json'),
    ).readAsStringSync();
  });

  EquipmentItem item(
    String id,
    EquipmentType type, {
    String? brand = 'Shearwater',
    String? model = 'Perdix 2',
    String? firmware,
    String name = 'Item',
    EquipmentStatus status = EquipmentStatus.active,
  }) => EquipmentItem(
    id: id,
    name: name,
    type: type,
    brand: brand,
    model: model,
    status: status,
    attributes: [
      if (firmware != null)
        EquipmentAttribute.curated(
          equipmentId: id,
          key: 'firmware_version',
          valueText: firmware,
        ),
    ],
  );

  DiveComputer registration(
    String equipmentId, {
    String? firmware,
    String? manufacturer = 'Shearwater',
    String? model = 'Perdix 2',
    DateTime? lastDownload,
  }) => DiveComputer(
    id: 'dc-$equipmentId-${lastDownload?.millisecondsSinceEpoch}',
    name: 'Perdix 2',
    manufacturer: manufacturer,
    model: model,
    firmwareVersion: firmware,
    lastDownload: lastDownload,
    equipmentId: equipmentId,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  ProviderContainer container(
    List<EquipmentItem> items, {
    List<DiveComputer> computers = const [],
    bool withCatalogue = true,
    String? catalogue,
  }) {
    final c = ProviderContainer(
      overrides: [
        allEquipmentProvider.overrideWith((ref) async => items),
        allDiveComputersProvider.overrideWith((ref) async => computers),
        firmwareCatalogueProvider.overrideWith(
          () => _FixedCatalogue(
            withCatalogue ? FirmwareCatalogue.parse(catalogue ?? sample) : null,
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  group('installedFirmwareOf', () {
    test('the item version wins over its registrations', () {
      expect(
        installedFirmwareOf(
          item('a', EquipmentType.computer, firmware: 'V94'),
          [registration('a', firmware: '92')],
        ),
        'V94',
      );
    });

    test('without one, the newest download reads through', () {
      expect(
        installedFirmwareOf(item('a', EquipmentType.computer), [
          registration('a', firmware: '90', lastDownload: DateTime(2026, 1)),
          registration('a', firmware: '92', lastDownload: DateTime(2026, 6)),
        ]),
        '92',
      );
      expect(installedFirmwareOf(item('a', EquipmentType.light), []), isNull);
    });
  });

  test('a version stored only on the registration is compared', () async {
    final c = container(
      [item('a', EquipmentType.computer)],
      computers: [registration('a', firmware: '92')],
    );
    final statuses = await c.read(firmwareStatusesProvider.future);
    expect(statuses['a'], isA<FirmwareUpdateAvailable>());
  });

  test('retired gear and gear without firmware are left out', () async {
    final c = container([
      item(
        'old',
        EquipmentType.computer,
        firmware: '92',
        status: EquipmentStatus.retired,
      ),
      item('fins', EquipmentType.fins),
    ]);
    expect(await c.read(firmwareStatusesProvider.future), isEmpty);
  });

  test(
    'gear the diver does not own is left out, kept or not (#3326)',
    () async {
      final rental = item(
        'club',
        EquipmentType.computer,
        firmware: '92',
        status: EquipmentStatus.rental,
      );
      final c = container([
        rental,
        rental.copyWith(id: 'shop', isActive: false),
        item('mine', EquipmentType.computer, firmware: '92'),
      ]);
      final statuses = await c.read(firmwareStatusesProvider.future);
      expect(statuses.keys, ['mine']);
    },
  );

  test('a gear twin with no maker of its own matches through its '
      'registration', () async {
    final c = container(
      [item('a', EquipmentType.computer, brand: null, model: null)],
      computers: [registration('a', firmware: 'V95')],
    );
    expect(
      (await c.read(firmwareStatusesProvider.future))['a'],
      isA<FirmwareUpToDate>(),
    );
  });

  test('safety updates come first, then by name', () async {
    // The Perdix's V95 is a safety release; Seal 2's 2.4.0 is not.
    final c = container([
      item('a', EquipmentType.computer, firmware: 'V94', name: 'Zulu'),
      item(
        'dpv',
        EquipmentType.dpv,
        brand: 'Example Scooters',
        model: 'Seal 2',
        firmware: '2.3.0',
        name: 'Alpha',
      ),
      item('b', EquipmentType.computer, firmware: 'V92', name: 'Bravo'),
    ], catalogue: _withOlderSealRelease(sample));
    final updates = await c.read(firmwareUpdatesProvider.future);
    expect(updates.map((u) => u.item.id), ['b', 'a', 'dpv']);
    expect(updates.first.status.newer.map((r) => r.version), ['V95', 'V94']);
  });

  test('no catalogue, no updates', () async {
    final c = container([
      item('a', EquipmentType.computer, firmware: '92'),
    ], withCatalogue: false);
    expect(
      (await c.read(firmwareStatusesProvider.future))['a'],
      isA<FirmwareNotListed>(),
    );
    expect(await c.read(firmwareUpdatesProvider.future), isEmpty);
  });

  test('the table labels show the newest listed release', () async {
    final c = container(
      [
        item('a', EquipmentType.computer, firmware: '92'),
        item('b', EquipmentType.computer),
        item('c', EquipmentType.computer, firmware: 'V95'),
      ],
      computers: [registration('b', firmware: 'V94')],
    );
    final cells = await c.read(firmwareColumnCellsProvider.future);
    expect(cells, {
      'a': (installed: '92', latest: 'V95'),
      'b': (installed: 'V94', latest: 'V95'),
      'c': (installed: 'V95', latest: null),
    });
    final en = AppLocalizationsEn();
    expect(firmwareCellLabel(en, cells['a']!), '92 (update: V95)');
    expect(firmwareCellLabel(en, cells['c']!), 'V95');
  });
}

/// The sample with an older Seal 2 release listed below 2.4.0.
String _withOlderSealRelease(String json) {
  final doc = jsonDecode(json) as Map<String, dynamic>;
  final models = (doc['models'] as List).cast<Map<String, dynamic>>();
  expect(models.where((m) => m['id'] == 'example-dpv'), hasLength(1));
  return const JsonEncoder.withIndent('  ').convert({
    ...doc,
    'models': [
      for (final model in models)
        if (model['id'] == 'example-dpv')
          {
            ...model,
            'releases': [
              ...(model['releases'] as List),
              {
                'version': '2.3.0',
                'source': 'https://example.com/seal-2/firmware',
              },
            ],
          }
        else
          model,
    ],
  });
}

class _FixedCatalogue extends FirmwareCatalogueNotifier {
  _FixedCatalogue(this._catalogue);
  final FirmwareCatalogue? _catalogue;

  @override
  Future<FirmwareCatalogue?> build() async => _catalogue;
}
