import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/local_cache_database_service.dart';
import 'package:submersion/core/services/storage/cache_location.dart';
import 'package:submersion/core/services/storage/device_storage_service.dart';
import 'package:submersion/features/media_store/data/kept_copies_lookup.dart';
import 'package:submersion/features/media_store/data/kept_copy_store.dart';

/// The kept copy store (issue #5443), or null on the web, which keeps no
/// copies.
///
/// Opening it makes sure the root exists and is excluded from device
/// backups. That runs on every launch rather than only on creation, since an
/// earlier build or the diver may have removed the directory.
final keptCopyStoreProvider = FutureProvider<KeptCopyStore?>((ref) async {
  if (kIsWeb) return null;
  final root = (await cacheLocation()).mediaKept;
  await root.create(recursive: true);
  await ref.read(deviceStorageServiceProvider).excludeFromBackup(root.path);
  return KeptCopyStore(
    database: LocalCacheDatabaseService.instance.database,
    root: root,
  );
});

/// The kept copy store for a reader, or null when nothing is kept here
/// (issue #5443).
///
/// Asks the index first: a device that keeps nothing, which is most of
/// them, never opens the pool or resolves its path. Once something is kept
/// the answer is remembered for the container's life, since a lookup that
/// then finds no copy says so anyway. Any failure reads as nothing kept.
Future<KeptCopyStore?> Function() keptCopyStoreIfAny(Ref ref) {
  var seen = false;
  return () async {
    if (kIsWeb) return null;
    try {
      if (!seen) {
        final database = LocalCacheDatabaseService.instance.database;
        if (!await KeptCopyStore.anyKept(database)) return null;
        seen = true;
      }
      return await ref.read(keptCopyStoreProvider.future);
    } on Object {
      return null;
    }
  };
}

/// Finds kept copies for every media reader, with no store runtime needed.
final keptCopiesLookupProvider = Provider<KeptCopiesLookup>(
  (ref) => KeptCopiesLookup(store: keptCopyStoreIfAny(ref)),
);
