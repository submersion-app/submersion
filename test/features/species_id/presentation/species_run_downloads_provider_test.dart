import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/data/services/network_video_cache.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/dive_species_run_providers.dart';

/// A Find species run that downloads only to look deletes again what it
/// downloaded (issue #5127), here a network video's file.
void main() {
  late Directory dir;
  late ProviderContainer container;
  late NetworkVideoCache videos;

  final video = MediaItem(
    id: 'v1',
    mediaType: MediaType.video,
    sourceType: MediaSourceType.manifestEntry,
    url: 'https://h.example/clip.mp4',
    takenAt: DateTime.utc(2026),
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('run_downloads');
    videos = NetworkVideoCache(
      client: MockClient((_) async => http.Response('', 404)),
      directory: () async => Directory(p.join(dir.path, 'videos')),
      headersFor: (_) async => null,
    );
    container = ProviderContainer(
      overrides: [
        networkVideoCacheProvider.overrideWithValue(videos),
        mediaStoreRuntimeProvider.overrideWith((ref) async => null),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<File> download() async {
    final file = await videos.cachedFileOf(Uri.parse(video.url!));
    await file.parent.create(recursive: true);
    await file.writeAsBytes([1, 2, 3]);
    return file;
  }

  test('a video downloaded for the run is deleted once looked at', () async {
    final release = await container.read(speciesRunDownloadsProvider)(video);
    final file = await download();

    await release();

    expect(await file.exists(), isFalse);
  });

  test('a video already here before stays', () async {
    final file = await download();
    final release = await container.read(speciesRunDownloadsProvider)(video);

    await release();

    expect(await file.exists(), isTrue);
  });

  test('a photo with no stored copy has nothing to delete', () async {
    final photo = MediaItem(
      id: 'p1',
      mediaType: MediaType.photo,
      localPath: p.join(dir.path, 'here.jpg'),
      takenAt: DateTime.utc(2026),
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

    final release = await container.read(speciesRunDownloadsProvider)(photo);

    await expectLater(release(), completes);
  });
}
