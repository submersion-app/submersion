import 'package:drift/drift.dart' show CouldNotRollBackException;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/library_epoch.dart';
import 'package:submersion/core/services/sync/library_epoch_store.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/test_database.dart';

/// A JavaScript error as it reaches Dart from drift's worker.
class _JsError {
  const _JsError(this.text);

  final String text;

  @override
  String toString() => text;
}

const _trap =
    "RuntimeError: Out of bounds memory access (evaluating 'this.d.dart_"
    "sqlite3_malloc(s.gk(a)+b)')";

const _stopped =
    'The database in this tab stopped working. Reload the page, then try '
    'again.';

/// Fails every listing but the epoch marker's with [error], so adopt and a
/// plain sync both fail where they read the library.
class _ListFailCloud extends FakeCloudStorageProvider {
  _ListFailCloud(this.error);

  final Object error;

  @override
  Future<List<CloudFileInfo>> listFiles({
    String? folderId,
    String? namePattern,
  }) {
    if (namePattern != libraryEpochFileName) throw error;
    return super.listFiles(folderId: folderId, namePattern: namePattern);
  }
}

/// A failed rollback the way drift reports one: its text carries the whole
/// stack of the failure that caused it.
CouldNotRollBackException _rollbackFailure(Object cause) =>
    CouldNotRollBackException(
      cause,
      StackTrace.fromString(
        [
          for (var i = 0; i < 40; i++) 'unparsed       889@wasm-function[889]',
        ].join('\n'),
      ),
      cause,
    );

/// A failed sync or adopt says what went wrong in a line a diver can read,
/// and a browser engine that stopped working says to reload (issue #5174:
/// the set-up step showed several hundred lines of wasm stack).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const marker = LibraryEpochMarker(
    epochId: 'e1',
    replacedAt: 1,
    deviceId: 'replacer',
  );
  late LibraryEpochStore epochStore;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    epochStore = LibraryEpochStore(await SharedPreferences.getInstance());
  });

  tearDown(() => DatabaseService.instance.resetForTesting());

  SyncService serviceOn(CloudStorageProvider cloud, {bool epochs = true}) =>
      SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
        epochStore: epochs ? epochStore : null,
      );

  Future<SyncResult> adoptFailingWith(Object error) async {
    final cloud = _ListFailCloud(error);
    final service = serviceOn(cloud);
    await service.writeLibraryEpochMarker(cloud, marker);
    return service.adoptReplacedLibrary();
  }

  group('adopt', () {
    test('a failed rollback reads as one line naming its cause', () async {
      final result = await adoptFailingWith(
        _rollbackFailure(StateError('disk full')),
      );

      expect(result.isSuccess, isFalse);
      expect(
        result.message,
        'Failed to adopt the restored library: Bad state: disk full',
      );
    });

    test('a stopped browser engine says to reload the page', () async {
      final result = await adoptFailingWith(
        _rollbackFailure(const _JsError(_trap)),
      );

      expect(result.isSuccess, isFalse);
      expect(result.message, _stopped);
    });
  });

  group('sync', () {
    test('a stopped browser engine says to reload the page', () async {
      final result = await serviceOn(
        _ListFailCloud(const _JsError(_trap)),
        epochs: false,
      ).performSync();

      expect(result.isSuccess, isFalse);
      expect(result.message, _stopped);
    });

    test('another failure keeps only its first line', () async {
      final result = await serviceOn(
        _ListFailCloud(_rollbackFailure(StateError('disk full'))),
        epochs: false,
      ).performSync();

      expect(result.isSuccess, isFalse);
      expect(result.message, startsWith('Bad state: disk full'));
      expect(result.message, isNot(contains('wasm-function')));
      expect(result.message, isNot(contains('\n')));
    });
  });
}
