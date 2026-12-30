import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:submersion/features/media/data/services/cached_network_image_bytes.dart';

import '../../../../helpers/fake_path_provider.dart';

/// The platform's temporary folder, where the cache keeps its files.
class _Folder extends PathProviderPlatform {
  _Folder(this.path);

  final String path;

  @override
  Future<String?> getTemporaryPath() async => path;
}

/// A cache whose index cannot be opened, as where the platform has none.
class _BrokenCache implements BaseCacheManager {
  @override
  Future<FileInfo?> getFileFromCache(
    String key, {
    bool ignoreMemCache = false,
  }) async => throw StateError('no cache here');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final url = Uri.parse('https://example.com/a photo.jpg?token=1');
  final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);

  /// An empty cache, in a folder of the test's own.
  Future<CacheManager> openCache() async {
    final folder = await Directory.systemTemp.createTemp('image_cache');
    addTearDown(() => folder.delete(recursive: true));
    useFakePathProvider(_Folder(folder.path));
    final cache = CacheManager(
      Config(
        'test',
        repo: JsonCacheInfoRepository(path: p.join(folder.path, 'index.json')),
      ),
    );
    addTearDown(cache.dispose);
    return cache;
  }

  test('gives the stored photo, found by the address as drawn', () async {
    final cache = await openCache();
    await cache.putFile(url.toString(), jpeg);

    expect(await cachedNetworkImageBytes(url, cache: cache), jpeg);
  });

  test(
    'a photo past its freshness is still given, as it is still drawn',
    () async {
      final cache = await openCache();
      await cache.putFile(url.toString(), jpeg, maxAge: Duration.zero);

      expect(await cachedNetworkImageBytes(url, cache: cache), jpeg);
    },
  );

  test('gives nothing for a photo it does not hold', () async {
    final cache = await openCache();
    expect(await cachedNetworkImageBytes(url, cache: cache), isNull);
  });

  test('gives nothing for a sign-in page stored in its place', () async {
    final cache = await openCache();
    await cache.putFile(
      url.toString(),
      Uint8List.fromList('<html>Sign in</html>'.codeUnits),
    );

    expect(await cachedNetworkImageBytes(url, cache: cache), isNull);
  });

  test('gives nothing where the cache cannot be read', () async {
    expect(await cachedNetworkImageBytes(url, cache: _BrokenCache()), isNull);
  });
}
