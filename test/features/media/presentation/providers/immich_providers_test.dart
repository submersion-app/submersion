import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/media/data/immich/immich_settings.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';

import '../../../../support/fake_keychain_storage.dart';

void main() {
  final dive = Dive(
    id: 'd1',
    dateTime: DateTime.utc(2026, 5, 1, 10),
    entryTime: DateTime.utc(2026, 5, 1, 10),
    exitTime: DateTime.utc(2026, 5, 1, 10, 50),
  );

  /// A server with one photo in the dive; [searches] counts the searches.
  MockClient server(List<Map<String, Object?>> searches) =>
      MockClient((request) async {
        if (request.url.path == '/api/albums') {
          return http.Response('[]', 200);
        }
        searches.add(jsonDecode(request.body) as Map<String, Object?>);
        return http.Response(
          jsonEncode({
            'assets': {
              'items': [
                {
                  'id': 'a1',
                  'type': 'IMAGE',
                  'localDateTime': '2026-05-01T10:20:00.000Z',
                },
              ],
              'nextCursor': null,
            },
          }),
          200,
        );
      });

  Future<ProviderContainer> container({
    required http.Client client,
    required Dive Function() currentDive,
    bool connected = true,
  }) async {
    final store = ImmichSettingsStore(storage: InMemoryKeychain());
    if (connected) {
      await store.save(
        const ImmichSettings(
          serverUrl: 'https://photos.example.com',
          apiKey: 'REPLACE_ME',
          minutesBefore: 15,
          minutesAfter: 45,
        ),
      );
    }
    final c = ProviderContainer(
      overrides: [
        immichSettingsStoreProvider.overrideWithValue(store),
        httpClientProvider.overrideWithValue(client),
        diveProvider.overrideWith((ref, id) async => currentDive()),
      ],
    );
    addTearDown(c.dispose);
    // The settings load from the keychain; until then the API is unknown.
    await c.read(immichSettingsProvider.future);
    return c;
  }

  test('without a server the dive has no Immich photos', () async {
    final searches = <Map<String, Object?>>[];
    final c = await container(
      client: server(searches),
      currentDive: () => dive,
      connected: false,
    );

    expect(await c.read(immichDiveMediaProvider('d1').future), isNull);
    expect(searches, isEmpty);
  });

  test('searches the dive window widened by the saved buffers', () async {
    final searches = <Map<String, Object?>>[];
    final c = await container(
      client: server(searches),
      currentDive: () => dive,
    );
    final sub = c.listen(immichDiveMediaProvider('d1'), (_, _) {});
    addTearDown(sub.close);

    final items = await c.read(immichDiveMediaProvider('d1').future);

    expect(items?.map((m) => m.id), ['immich:a1']);
    expect(items?.single.diveId, 'd1');
    // 09:45 to 11:35, widened by the 14 h zone reach the API adds.
    final takenAt = (searches.first['filter']! as Map)['takenAt'];
    expect(takenAt, {
      'gte': '2026-04-30T19:45:00.000Z',
      'lte': '2026-05-02T01:35:00.000Z',
    });
  });

  test('an edit that keeps the dive window does not search again', () async {
    final searches = <Map<String, Object?>>[];
    var current = dive;
    final c = await container(
      client: server(searches),
      currentDive: () => current,
    );
    final sub = c.listen(immichDiveMediaProvider('d1'), (_, _) {});
    addTearDown(sub.close);
    await c.read(immichDiveMediaProvider('d1').future);
    expect(searches, hasLength(1));

    current = dive.copyWith(notes: 'Turtle at the wall');
    c.invalidate(diveProvider('d1'));
    await c.read(diveProvider('d1').future);
    await c.read(immichDiveMediaProvider('d1').future);
    expect(searches, hasLength(1));

    current = dive.copyWith(exitTime: DateTime.utc(2026, 5, 1, 11, 30));
    c.invalidate(diveProvider('d1'));
    await c.read(diveProvider('d1').future);
    await c.read(immichDiveMediaProvider('d1').future);
    expect(searches, hasLength(2));
  });
}
