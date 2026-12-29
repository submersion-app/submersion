import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/storage/gc/storage_gc_store.dart';
import 'package:submersion/core/services/sync/post_restore_sync_store.dart';
import 'package:submersion/core/services/sync/synced_google_project.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/synced_google_project_provider.dart';

import '../../../../helpers/test_database.dart';

/// What a restore records for the next sync stands only while the Google
/// project of the sync records stays the same, so that is settled before the
/// restore records anything (issue #4167).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  tearDown(() => DatabaseService.instance.resetForTesting());

  Future<void> Function(DateTime) hookOn(SyncedGoogleProject project) {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        syncedGoogleProjectProvider.overrideWithValue(project),
      ],
    );
    addTearDown(container.dispose);
    return container.read(beforeRestoreProvider);
  }

  test('a merge the restore asks for outlives the change of '
      'project', () async {
    var current = 'project-a';
    final project = SyncedGoogleProject(
      prefs: prefs,
      repository: SyncRepository(),
      currentProject: () async => current,
    );
    await project.settle();
    current = 'project-b';

    // The browser's restore holds the lock of every tab's sync by then.
    await hookOn(project)(DateTime(2026));
    final merge = PostRestoreSyncStore(prefs);
    await merge.setPending();
    await project.settle();

    expect(merge.pending, isTrue);
    expect(StorageGcStore(prefs).lastRestoreAt, isNotNull);
  });

  test('a check that fails does not stop the restore', () async {
    await hookOn(
      SyncedGoogleProject(
        prefs: prefs,
        repository: SyncRepository(),
        currentProject: () async => throw StateError('no client id'),
      ),
    )(DateTime(2026));

    expect(StorageGcStore(prefs).lastRestoreAt, isNotNull);
  });
}
