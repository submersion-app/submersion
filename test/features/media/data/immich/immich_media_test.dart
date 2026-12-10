import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/data/immich/immich_media.dart';
import 'package:submersion/features/media/data/immich/immich_settings.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

void main() {
  final api = ImmichApi(
    client: MockClient((_) async => http.Response('', 404)),
    settings: const ImmichSettings(
      serverUrl: 'https://immich.example',
      apiKey: 'REPLACE_ME',
    ),
  );

  MediaItem stored(String id, int minute) => MediaItem(
    id: id,
    mediaType: MediaType.photo,
    takenAt: DateTime.utc(2026, 5, 1, 10, minute),
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  MediaItem immich(String id, int minute, {bool video = false}) =>
      immichMediaItem(
        ImmichAsset(
          id: id,
          takenAt: DateTime.utc(2026, 5, 1, 10, minute),
          isVideo: video,
          width: 4000,
          height: 3000,
        ),
        api,
        diveId: 'd1',
      );

  test('places Immich items by time and keeps the stored order', () {
    final merged = withImmich(
      [stored('b', 20), stored('a', 10), stored('c', 30)],
      [immich('x', 5), immich('y', 25), immich('z', 40)],
    );
    expect(merged.map((m) => m.id), [
      'immich:x',
      'b',
      'a',
      'immich:y',
      'c',
      'immich:z',
    ]);
  });

  test('maps an Immich video to a playable, recognisable item', () {
    final item = immich('v', 0, video: true);
    expect(isImmichItem(item), isTrue);
    expect(isImmichItem(stored('s', 0)), isFalse);
    expect(item.isVideo, isTrue);
    expect(item.width, 4000);
    expect(item.url, 'https://immich.example/api/assets/v/video/playback');
    expect(api.owns(Uri.parse(item.url!)), isTrue);
    expect(api.owns(Uri.parse('https://other.example/api/x')), isFalse);
  });

  test('leaves out an Immich photo that is also stored', () {
    final copy = stored('s', 10).copyWith(width: 4000, height: 3000);
    final merged = withImmich([copy], [immich('dup', 10), immich('new', 20)]);
    expect(merged.map((m) => m.id), ['s', 'immich:new']);
  });

  test('leaves out an Immich photo stored when a species was accepted', () {
    final linked = immich('x', 5);
    final merged = withImmich([stored('a', 1), linked], [immich('x', 5)]);
    expect(merged.map((m) => m.id), ['a', 'immich:x']);
  });
}
