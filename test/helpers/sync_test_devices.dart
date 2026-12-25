import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/changeset_log/changeset_log_layout.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import 'fake_cloud_storage_provider.dart';
import 'test_database.dart';

/// A cloud that can leave the files of some devices out of what it lists.
class _SharedCloud extends FakeCloudStorageProvider {
  final unseen = <String>{};

  @override
  Future<List<CloudFileInfo>> listFiles({
    String? folderId,
    String? namePattern,
  }) async => [
    for (final file in await super.listFiles(
      folderId: folderId,
      namePattern: namePattern,
    ))
      if (!unseen.contains(ChangesetLogLayout.deviceIdOf(file.name))) file,
  ];
}

/// Several devices, each a database of its own, that share one cloud and run
/// real syncs. One is at hand at a time: the one the app's repositories use.
class SyncTestDevices {
  final _cloud = _SharedCloud();
  final _parked = <String, AppDatabase>{};
  String? _atHand;

  AppDatabase get db => DatabaseService.instance.database;

  /// Call from setUp; closes every device when the test ends.
  void open() {
    // Process-wide: a stamp an earlier test received would outrank these.
    SyncClock.instance.reset();
    addTearDown(() async {
      SyncClock.instance.reset();
      for (final database in _parked.values) {
        await database.close();
      }
      if (_atHand != null) await tearDownTestDatabase();
    });
  }

  /// Takes device [id] to hand, a new and empty one the first time.
  Future<void> use(String id) async {
    if (_atHand == id) return;
    if (_atHand case final previous?) _parked[previous] = db;
    _atHand = id;
    final known = _parked.remove(id);
    if (known != null) {
      DatabaseService.instance.setTestDatabase(known);
      return;
    }
    await setUpTestDatabase();
    await SyncRepository().getDeviceId();
    await db.customStatement(
      "UPDATE sync_metadata SET device_id = ? WHERE id = 'global'",
      [id],
    );
  }

  /// Syncs the device at hand. The files of the devices in [unseen] are not
  /// there for it: not in the cloud yet, or not ones it may read.
  Future<void> sync({
    Set<String> unseen = const {},
    SyncDataSerializer? serializer,
  }) async {
    _cloud.unseen
      ..clear()
      ..addAll(unseen);
    final result = await SyncService(
      syncRepository: SyncRepository(),
      serializer: serializer ?? SyncDataSerializer(),
      cloudProvider: _cloud,
    ).performSync();
    expect(result.status, SyncResultStatus.success);
    expect(result.conflictsFound, 0);
  }

  /// As [sync], but the cloud takes no upload: the device at hand reads the
  /// others and publishes nothing.
  Future<void> syncWithFailedUpload() async {
    _cloud.unseen.clear();
    _cloud.failUploads = true;
    try {
      final result = await SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: _cloud,
      ).performSync();
      expect(result.isSuccess, isFalse);
    } finally {
      _cloud.failUploads = false;
    }
  }

  /// Inserts a row into [table] of the device at hand, with [values] and a
  /// filler for every other column that must have one: for a reference, a
  /// row already in the table it names.
  Future<void> insert(String table, Map<String, Object?> values) async {
    final row = {...values};
    final parents = {
      for (final key
          in await db.customSelect('PRAGMA foreign_key_list("$table")').get())
        key.read<String>('from'): key.read<String>('table'),
    };
    for (final column
        in await db.customSelect('PRAGMA table_info("$table")').get()) {
      final name = column.read<String>('name');
      if (column.read<int>('notnull') == 0 ||
          column.data['dflt_value'] != null ||
          row.containsKey(name)) {
        continue;
      }
      final parent = parents[name];
      row[name] = parent != null
          ? (await ids(parent, const {})).first
          : column.read<String>('type') == 'TEXT'
          ? '$table-$name'
          : 1;
    }
    await db.customStatement(
      'INSERT INTO "$table" (${row.keys.map((c) => '"$c"').join(', ')}) '
      'VALUES (${List.filled(row.length, '?').join(', ')})',
      row.values.toList(),
    );
  }

  /// The ids in [table] whose columns match [where].
  Future<List<String>> ids(String table, Map<String, Object?> where) async {
    final rows = await db
        .customSelect(
          'SELECT id FROM "$table" WHERE '
          '${['1', ...where.keys.map((c) => '"$c" = ?')].join(' AND ')} '
          'ORDER BY id',
          variables: [for (final v in where.values) Variable(v)],
        )
        .get();
    return [for (final r in rows) r.read<String>('id')];
  }
}
