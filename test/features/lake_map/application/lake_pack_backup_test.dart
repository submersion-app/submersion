import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'package:submersion/core/services/storage/cache_location.dart';
import 'package:submersion/core/services/storage/device_storage_service.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';

import '../../../helpers/fake_path_provider.dart';

class _Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _Paths(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async => p.join(root, 'support');

  @override
  Future<String?> getApplicationCachePath() async => p.join(root, 'cache');
}

/// Records the folders kept out of device backups.
class _Storage extends DeviceStorageService {
  final excluded = <String>[];

  @override
  Future<void> excludeFromBackup(String directory) async {
    // Apple marks a folder that is there; one made later is not marked.
    expect(Directory(directory).existsSync(), isTrue);
    excluded.add(directory);
  }
}

/// The lake pack kept on the device is 15 MB that can be downloaded again:
/// it stays out of device backups (issue #6183). Android's rules are pinned
/// in android_backup_rules_test.dart.
void main() {
  late Directory temp;
  late _Storage storage;
  late ProviderContainer container;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('lake_pack_backup');
    addTearDown(() => temp.delete(recursive: true));
    useFakePathProvider(_Paths(temp.path));
    resetCacheLocationForTesting();
    addTearDown(resetCacheLocationForTesting);
    storage = _Storage();
    container = ProviderContainer(
      overrides: [deviceStorageServiceProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);
  });

  test('the kept lake pack is left out of device backups', () async {
    final store = await container.read(lakePackCoverageStoreProvider.future);
    expect(store, isNotNull);
    expect(storage.excluded, [store!.root.path]);
    expect(p.basename(store.root.path), 'lake_pack');
  });

  test('a folder that cannot be made does not take the store away', () async {
    final folder = (await cacheLocation()).lakePack;
    await folder.parent.create(recursive: true);
    await File(folder.path).writeAsString('in the way');
    final store = await container.read(lakePackCoverageStoreProvider.future);
    expect(store, isNotNull);
    expect(storage.excluded, isEmpty);
  });
}
