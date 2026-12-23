import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/services/database_repair/database_repair_service.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/settings/presentation/providers/repair_database_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

import '../../../../helpers/test_database.dart';

class _Backups extends Fake implements BackupService {
  final notes = <String?>[];

  @override
  Future<BackupRecord> performBackup({
    bool isAutomatic = false,
    String? note,
    bool pin = false,
  }) async {
    notes.add(note);
    return BackupRecord(
      id: 'b',
      filename: 'b.db',
      timestamp: DateTime(2026),
      sizeBytes: 1,
      location: BackupLocation.local,
    );
  }
}

/// Which backup Repair database takes first (issue #6053).
void main() {
  late _Backups backups;
  late int downloads;

  setUp(() async {
    await setUpTestDatabase();
    backups = _Backups();
    downloads = 0;
  });
  tearDown(tearDownTestDatabase);

  Future<bool> repair({required bool browser}) async {
    final container = ProviderContainer(
      overrides: [
        backupServiceProvider.overrideWithValue(backups),
        syncRepositoryProvider.overrideWithValue(SyncRepository()),
        browserRepairCopyProvider.overrideWithValue(() async => downloads++),
        if (browser)
          deviceCapabilitiesProvider.overrideWithValue(DeviceCapabilities.web),
      ],
    );
    addTearDown(container.dispose);
    final report = await container.read(databaseRepairRunnerProvider)(
      backupNote: 'Before Repair database',
    );
    return report.allDone;
  }

  test('a device makes an ordinary backup with a note', () async {
    expect(await repair(browser: false), isTrue);
    expect(backups.notes, ['Before Repair database']);
    expect(downloads, 0);
  });

  test('a repair that throws ends as failed, not still running', () async {
    final container = ProviderContainer(
      overrides: [
        databaseRepairRunnerProvider.overrideWithValue(
          ({required backupNote, onProgress}) async =>
              throw StateError('no database'),
        ),
      ],
    );
    addTearDown(container.dispose);
    final watching = container.listen(repairDatabaseProvider, (_, _) {});
    addTearDown(watching.close);

    await container
        .read(repairDatabaseProvider.notifier)
        .run(backupNote: 'Before Repair database');

    final state = container.read(repairDatabaseProvider);
    expect(state.running, isFalse);
    expect(
      state.report!.steps.values.map((step) => step.state),
      everyElement(RepairStepState.failed),
    );
  });

  test('a browser, which has no backup folder, downloads a copy', () async {
    expect(await repair(browser: true), isTrue);
    expect(backups.notes, isEmpty);
    expect(downloads, 1);
  });
}
