import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide DiveComputer;
import 'package:submersion/features/dive_computer/data/repositories/dive_computer_connection_repository.dart';
import 'package:submersion/features/dive_computer/data/services/dive_import_service.dart';
import 'package:submersion/features/dive_computer/domain/entities/device_model.dart';
import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_computer/domain/services/download_connection_selection.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/import_wizard/data/adapters/dive_computer_adapter.dart';

import '../../../../helpers/test_database.dart';

/// Issue #6331: connecting a computer that came from a file adds the
/// connection to its record. Runs against a real in-memory database, since
/// the point is that one row is left.
void main() {
  late AppDatabase db;
  late DiveComputerRepository computers;
  late DiveComputerConnectionRepository connections;
  final now = DateTime.utc(2026).millisecondsSinceEpoch;

  setUp(() async {
    db = await setUpTestDatabase();
    computers = DiveComputerRepository();
    connections = DiveComputerConnectionRepository();
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: const Value('diver-1'),
            name: const Value('Test Diver'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  });
  tearDown(tearDownTestDatabase);

  Future<DiveComputer> saveFromFile({
    String id = 'file',
    String name = 'My Teric',
    String? serial,
  }) async {
    await computers.createComputer(
      DiveComputer(
        id: id,
        diverId: 'diver-1',
        name: name,
        model: 'Shearwater Teric',
        serialNumber: serial,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
    await connections.recordConnection(
      computerId: id,
      kind: DiveComputerConnectionKind.file,
    );
    return (await computers.getComputerById(id))!;
  }

  DiveComputerAdapter adapter({String? attach = 'file'}) {
    final dives = DiveRepository();
    return DiveComputerAdapter(
      importService: DiveImportService(repository: computers),
      computerRepository: computers,
      diveRepository: dives,
      consolidationService: DiveConsolidationService(dives),
      diverId: 'diver-1',
      connectionRepository: connections,
      attachComputerId: attach,
    );
  }

  DiscoveredDevice device({
    DeviceConnectionType type = DeviceConnectionType.ble,
    String address = 'AA:BB',
    String model = 'Teric',
  }) => DiscoveredDevice(
    id: address,
    name: model,
    connectionType: type,
    address: address,
    recognizedModel: DeviceModel(
      id: 'shearwater_$model',
      manufacturer: 'Shearwater',
      model: model,
      connectionTypes: [type],
    ),
    discoveredAt: DateTime.utc(2026),
  );

  Future<void> download(
    DiveComputerAdapter a,
    DiscoveredDevice d, {
    String serial = 'A1B2C3D4',
  }) async {
    await a.resolveKnownComputer(d);
    await a.ensureComputer(device: d, serialNumber: serial);
  }

  test('one record is left, with its dives, its name and the '
      'connection', () async {
    await saveFromFile();
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diverId: const Value('diver-1'),
            computerId: const Value('file'),
            diveDateTime: Value(now),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );

    final a = adapter();
    await download(a, device());

    expect(a.computer?.id, 'file');
    final row = (await db.select(db.diveComputers).get()).single;
    expect(row.name, 'My Teric');
    // The next download looks the driver up by make and model.
    expect(row.manufacturer, 'Shearwater');
    expect(row.model, 'Teric');
    expect((await db.select(db.dives).get()).single.computerId, 'file');

    final saved = await connections.forComputer('file');
    expect(saved.map((c) => c.kind), contains(DiveComputerConnectionKind.ble));
    expect(
      hasDirectConnection((await computers.getComputerById('file'))!, saved),
      isTrue,
    );
  });

  test('works over USB, whatever else used that port', () async {
    await saveFromFile();
    await saveFromFile(id: 'other', name: 'Other');
    await connections.recordConnection(
      computerId: 'other',
      kind: DiveComputerConnectionKind.usb,
      address: 'PORT-1',
    );

    final a = adapter();
    await download(
      a,
      device(type: DeviceConnectionType.usb, address: 'PORT-1'),
    );
    expect(a.computer?.id, 'file');
    expect(await db.select(db.diveComputers).get(), hasLength(2));
  });

  test('another serial than the saved one is another computer', () async {
    await saveFromFile(serial: 'B0B0B0B0');
    final a = adapter();
    await download(a, device());

    expect(a.attachTarget, isNull);
    expect(a.computer?.id, isNot('file'));
    expect(await db.select(db.diveComputers).get(), hasLength(2));
    final saved = await computers.getComputerById('file');
    expect(saved?.serialNumber, 'B0B0B0B0');
    expect(saved?.model, 'Shearwater Teric');
  });

  test('a serial that belongs to another computer goes to that one', () async {
    await saveFromFile();
    // Connected on another device: no address here.
    await computers.createComputer(
      DiveComputer(
        id: 'owner',
        diverId: 'diver-1',
        name: 'Teric',
        manufacturer: 'Shearwater',
        model: 'Teric',
        serialNumber: 'A1B2C3D4',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
    final item = (await computers.getComputerById('owner'))?.equipmentId;

    final a = adapter();
    await download(a, device());
    expect(a.computer?.id, 'owner');
    expect(a.attachTarget, isNull);
    expect(a.boundToOtherItemId, item);
    final file = await computers.getComputerById('file');
    expect(file?.serialNumber, isNull);
    expect(file?.model, 'Shearwater Teric');
    expect(await db.select(db.diveComputers).get(), hasLength(2));
  });

  test('a default name stays when the device reports another product, and '
      'the gear item keeps the make', () async {
    await saveFromFile(name: 'Shearwater Teric');
    final item = (await computers.getComputerById('file'))!.equipmentId!;
    await (db.update(db.equipment)..where((t) => t.id.equals(item))).write(
      const EquipmentCompanion(
        brand: Value(null),
        model: Value('Shearwater Teric'),
      ),
    );

    final a = adapter();
    final d = device();
    await a.resolveKnownComputer(d);
    await a.ensureComputer(
      device: d,
      serialNumber: 'A1B2C3D4',
      firmwareVersion: '34',
      reportedProduct: 'Teric 2',
      reportedModel: 8,
    );

    final row = (await db.select(db.diveComputers).get()).single;
    expect(row.name, 'Shearwater Teric');
    expect(row.model, 'Teric 2');
    expect(row.serialNumber, 'A1B2C3D4');
    expect(row.firmwareVersion, '34');
    final gear = await (db.select(
      db.equipment,
    )..where((t) => t.id.equals(item))).getSingle();
    expect(gear.model, 'Teric 2');
    expect(gear.brand, 'Shearwater');
  });

  test('the gear item gains the make although the model stays', () async {
    await saveFromFile();
    final saved = (await computers.getComputerById('file'))!;
    await computers.updateComputer(saved.copyWith(model: 'Teric'));
    final item = saved.equipmentId!;
    await (db.update(db.equipment)..where((t) => t.id.equals(item))).write(
      const EquipmentCompanion(brand: Value(null), model: Value('Teric')),
    );

    await download(adapter(), device());

    final gear = await (db.select(
      db.equipment,
    )..where((t) => t.id.equals(item))).getSingle();
    expect(gear.brand, 'Shearwater');
    expect(gear.model, 'Teric');
  });

  test('a Bluetooth device saved as another computer stays there', () async {
    await saveFromFile();
    await saveFromFile(id: 'other', name: 'Other');
    await connections.recordConnection(
      computerId: 'other',
      kind: DiveComputerConnectionKind.ble,
      address: 'AA:BB',
    );

    final a = adapter();
    await a.resolveKnownComputer(device());
    expect(a.computer?.id, 'other');
    expect(a.attachTarget, isNull);

    // Going back and choosing a free device attaches after all.
    await a.resolveKnownComputer(device(address: 'CC:DD'));
    expect(a.computer?.id, 'file');
    expect(a.attachTarget?.id, 'file');
  });

  test('a computer deleted meanwhile is added as a new one', () async {
    final a = adapter(attach: 'gone');
    await download(a, device());
    expect(a.attachTarget, isNull);
    expect(await db.select(db.diveComputers).get(), hasLength(1));
  });
}
