import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_import/data/repositories/imported_file_repository.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_import/presentation/providers/dive_resync_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

void main() {
  setUp(setUpTestDatabase);

  tearDown(tearDownTestDatabase);

  Future<void> seedDiveWithSource(
    String? importedFileId, {
    String? sourceFileFormat,
  }) async {
    final database = DatabaseService.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;

    await database
        .into(database.divers)
        .insert(
          db.DiversCompanion(
            id: const Value('x'),
            name: const Value('Test Diver'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );

    await database
        .into(database.dives)
        .insert(
          db.DivesCompanion(
            id: const Value('d1'),
            diverId: const Value('x'),
            diveDateTime: Value(now),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    await database
        .into(database.diveDataSources)
        .insert(
          db.DiveDataSourcesCompanion(
            id: const Value('s1'),
            diveId: const Value('d1'),
            isPrimary: const Value(true),
            importedAt: Value(DateTime.now()),
            createdAt: Value(DateTime.now()),
            importedFileId: Value(importedFileId),
            sourceFileFormat: Value(sourceFileFormat),
          ),
        );
  }

  test('diveHasImportedFileProvider is true for a file held here', () async {
    final stored = await ImportedFileRepository().store(
      bytes: Uint8List.fromList([1, 2, 3]),
      fileName: 'logbook.uddf',
    );
    await seedDiveWithSource(stored);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      await container.read(diveHasImportedFileProvider('d1').future),
      isTrue,
    );
    expect(
      await container.read(diveHasImportedFileProvider('nope').future),
      isFalse,
    );
  });

  test('a file whose dive logs a browser cannot decode is false there '
      '(issue #4165)', () async {
    final stored = await ImportedFileRepository().store(
      bytes: Uint8List.fromList([1, 2, 3]),
      fileName: 'dive_data.db',
    );
    await seedDiveWithSource(stored, sourceFileFormat: 'shearwaterDb');

    final browser = ProviderContainer(
      overrides: [
        deviceCapabilitiesProvider.overrideWithValue(DeviceCapabilities.web),
      ],
    );
    addTearDown(browser.dispose);
    final installed = ProviderContainer();
    addTearDown(installed.dispose);

    expect(
      await browser.read(diveHasImportedFileProvider('d1').future),
      isFalse,
    );
    expect(
      await installed.read(diveHasImportedFileProvider('d1').future),
      isTrue,
    );
  });

  test('a browser still resyncs a file it reads whole', () async {
    final stored = await ImportedFileRepository().store(
      bytes: Uint8List.fromList([1, 2, 3]),
      fileName: 'logbook.uddf',
    );
    await seedDiveWithSource(stored, sourceFileFormat: 'uddf');
    final browser = ProviderContainer(
      overrides: [
        deviceCapabilitiesProvider.overrideWithValue(DeviceCapabilities.web),
      ],
    );
    addTearDown(browser.dispose);

    expect(
      await browser.read(diveHasImportedFileProvider('d1').future),
      isTrue,
    );
  });

  test('a dive with no stored file at all is false', () async {
    await seedDiveWithSource(null);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      await container.read(diveHasImportedFileProvider('d1').future),
      isFalse,
    );
  });

  test('turns true when the stored file arrives after the '
      'reference', () async {
    // `imported_file_id` and the row it names travel as separate entities, so
    // sync routinely applies the reference first. Nothing writes
    // `dive_data_sources` again when the blob row lands, so without the
    // imported_files tick the action never appears on the page.
    final bytes = Uint8List.fromList([1, 2, 3]);
    final fileId = sha256.convert(bytes).toString();
    await seedDiveWithSource(fileId);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(diveHasImportedFileProvider('d1'), (_, _) {});

    expect(
      await container.read(diveHasImportedFileProvider('d1').future),
      isFalse,
    );

    await ImportedFileRepository().store(bytes: bytes, fileName: 'late.uddf');
    await Future<void>.delayed(const Duration(milliseconds: 600));

    expect(
      await container.read(diveHasImportedFileProvider('d1').future),
      isTrue,
    );
  });

  test('a reference whose row this device does not hold is false', () async {
    // `imported_file_id` travels with its dive, while the row it names is a
    // top-level entity with its own clock, so a device can hold the reference
    // before (or without ever) holding the bytes. Offering resync there only
    // ever fails.
    await seedDiveWithSource('a-file-this-device-never-received');

    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      await container.read(diveHasImportedFileProvider('d1').future),
      isFalse,
    );
  });

  test('diveReimportServiceProvider applies the diver\'s surfacing-pressure '
      'preference, and follows a change to it (issue #5519)', () async {
    final settings = MockSettingsNotifier(
      const AppSettings(trimTankPressureAtSurfacing: false),
    );
    final container = ProviderContainer(
      overrides: [settingsProvider.overrideWith((ref) => settings)],
    );
    addTearDown(container.dispose);

    expect(
      container.read(diveReimportServiceProvider).trimTankPressureAtSurfacing,
      isFalse,
    );

    await settings.setTrimTankPressureAtSurfacing(true);

    expect(
      container.read(diveReimportServiceProvider).trimTankPressureAtSurfacing,
      isTrue,
    );
  });

  test('diveResyncOrchestratorProvider writes through '
      'diveReimportServiceProvider, so a resync follows the setting', () {
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
          (ref) => MockSettingsNotifier(
            const AppSettings(trimTankPressureAtSurfacing: false),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    expect(
      container.read(diveResyncOrchestratorProvider).writer,
      same(container.read(diveReimportServiceProvider)),
    );
  });

  group('loadResyncTankDefaults', () {
    Future<ResyncTankDefaults?> load(AppSettings settings) {
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => MockSettingsNotifier(settings),
          ),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
        ],
      );
      addTearDown(container.dispose);
      final probe = FutureProvider<ResyncTankDefaults?>(
        (ref) => loadResyncTankDefaults(ref),
      );
      return container.read(probe.future);
    }

    test('yields nothing while the diver has not opted in, as the import '
        'applies none', () async {
      expect(
        await load(
          const AppSettings(
            applyDefaultTankToImports: false,
            defaultTankPreset: 'al80',
          ),
        ),
        isNull,
      );
    });

    test('yields the import\'s preset and start pressure once opted '
        'in', () async {
      final defaults = await load(
        const AppSettings(
          applyDefaultTankToImports: true,
          defaultTankPreset: 'al80',
          defaultStartPressure: 210,
        ),
      );

      expect(defaults?.preset?.name, 'al80');
      expect(defaults?.startPressure, 210);
    });
  });
}
