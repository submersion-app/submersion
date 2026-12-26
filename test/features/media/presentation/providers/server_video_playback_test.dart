import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/data/services/network_credentials_service.dart';
import 'package:submersion/features/media/data/services/network_video_cache.dart';
import 'package:submersion/features/media/data/streaming/video_playback_plan.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_playback_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_quality_settings_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_version_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

import '../../../../helpers/test_database.dart';

final _link = SynologyShareLink.tryParseShareLink(
  Uri.parse('https://nas.example.com:5001/mo/sharing/code1'),
)!;
final _smaller = _link.streamUri(id: 7, cacheKey: '7_1');
final _original = _link.originalUri(id: 7, cacheKey: '7_1');

class _Credentials extends Fake implements NetworkCredentialsService {
  @override
  Future<Map<String, String>?> headersFor(Uri uri) async => {'Cookie': 'sid=1'};
}

/// Which file a Synology shared album's video plays from (issue #6158).
void main() {
  late Directory dir;
  late List<Uri> asked;
  late bool originalServed;
  late NetworkVideoCache cache;

  final item = MediaItem(
    id: 'm1',
    mediaType: MediaType.video,
    sourceType: MediaSourceType.manifestEntry,
    url: _smaller.toString(),
    takenAt: DateTime.utc(2026),
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  setUp(() async {
    await setUpTestDatabase();
    dir = await Directory.systemTemp.createTemp('server_video_playback_');
    asked = [];
    originalServed = true;
    final client = MockClient((request) async {
      asked.add(request.url);
      final wantsOriginal = request.url == _original;
      if (wantsOriginal && !originalServed) return http.Response('', 403);
      return http.Response.bytes(
        wantsOriginal ? [1, 2, 3] : [9],
        200,
        headers: {'content-type': 'video/mp4'},
      );
    });
    cache = NetworkVideoCache(
      client: client,
      directory: () async => Directory(p.join(dir.path, 'videos')),
      headersFor: (_) async => null,
    );
  });

  tearDown(() async {
    await tearDownTestDatabase();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  ProviderContainer container([PlayOriginals setting = PlayOriginals.never]) {
    final c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        deviceCapabilitiesProvider.overrideWithValue(
          currentDeviceCapabilities(),
        ),
        networkVideoCacheProvider.overrideWithValue(cache),
        networkCredentialsServiceProvider.overrideWithValue(_Credentials()),
        httpClientProvider.overrideWithValue(
          MockClient((_) async => http.Response('', 500)),
        ),
        mediaStoreRuntimeProvider.overrideWith((ref) async => null),
        playOriginalsProvider.overrideWith(
          (ref) => PlayOriginalsNotifier.unstored(setting),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<List<int>> played(ProviderContainer c) async {
    final playback = await c.read(videoPlaybackProvider(item).future);
    return File((playback as FilePlayback).path).readAsBytes();
  }

  test('plays the conversion unless asked otherwise', () async {
    expect(await played(container()), [9]);
    expect(asked, [_smaller]);
  });

  test('plays the original when the default says so', () async {
    expect(await played(container(PlayOriginals.always)), [1, 2, 3]);
    expect(asked, [_original]);
  });

  test('plays the conversion when the original does not download', () async {
    originalServed = false;
    expect(await played(container(PlayOriginals.always)), [9]);
    expect(asked, [_original, _smaller]);
  });

  test('a choice by hand plays the other version', () async {
    final c = container();
    final page = c.listen(chosenVideoVersionProvider('m1'), (_, _) {});
    addTearDown(page.close);
    final held = c.listen(videoPlaybackProvider(item), (_, _) {});
    addTearDown(held.close);
    expect(await played(c), [9]);
    c.read(chosenVideoVersionProvider('m1').notifier).state =
        VideoVersion.original;
    expect(await played(c), [1, 2, 3]);
  });

  group('what else reads the video', () {
    Future<List<int>> file(ProviderContainer c) async => File(
      (await c.read(resolvedFilePathProvider(item).future))!,
    ).readAsBytes();

    test('never fetches the original because of the default', () async {
      expect(await file(container(PlayOriginals.always)), [9]);
      expect(asked, [_smaller]);
    });

    test('gets the original while the player has it open', () async {
      final c = container(PlayOriginals.always);
      await played(c);
      final page = c.listen(openVideoVersionProvider('m1'), (_, _) {});
      addTearDown(page.close);
      c.read(openVideoVersionProvider('m1').notifier).state =
          VideoVersion.original;
      expect(await file(c), [1, 2, 3]);
      expect(asked, [_original]);

      // The cache let go of it while the player still had it open: it is
      // several GB nobody asked to fetch again.
      await (await cache.cachedFileOf(_original)).delete();
      asked.clear();
      c.invalidate(resolvedFilePathProvider(item));
      expect(await file(c), [9]);
      expect(asked, [_smaller]);
    });
  });

  test('a file is known for the original or not', () async {
    final original = (await cache.fileFor(_original))!;
    final smaller = (await cache.fileFor(_smaller))!;
    expect(isOriginalCopy(item, original), isTrue);
    expect(isOriginalCopy(item, smaller), isFalse);
  });
}
