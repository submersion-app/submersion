import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/immich_scan_service.dart';

import '../../../../helpers/test_database.dart';

/// An Immich server whose album reads answer with [albumStatus] (200 gives
/// one asset taken during the dive), and whose timeline and shared-album
/// list are those of a library with one shared album, `shared`.
MockClient _server(Map<String, int> albumStatus) => MockClient((request) async {
  final path = request.url.path;
  if (path == '/api/search/metadata') {
    final body = jsonDecode(request.body) as Map<String, Object?>;
    final ids = body['albumIds'];
    if (ids is List) {
      final id = ids.single as String;
      final status = albumStatus[id] ?? 200;
      if (status != 200) return http.Response('', status);
      return http.Response(
        jsonEncode({
          'assets': {
            'items': [
              {
                'id': 'in-$id',
                'type': 'IMAGE',
                'originalFileName': 'in-$id.jpg',
                'localDateTime': '2026-07-01T10:30:00.000Z',
              },
            ],
            'nextPage': null,
          },
        }),
        200,
      );
    }
    return http.Response(
      jsonEncode({
        'assets': {'items': <Object>[], 'nextPage': null},
      }),
      200,
    );
  }
  if (path == '/api/albums') {
    return http.Response(
      jsonEncode([
        {'id': 'shared', 'ownerId': 'friend'},
      ]),
      200,
    );
  }
  return http.Response('', 404);
});

void main() {
  final account = ConnectedAccount(
    id: 'immich1',
    kind: AccountKind.immich,
    label: 'photos.example.com',
    accountIdentifier: 'https://photos.example.com',
    createdAt: DateTime.utc(2026, 12, 1),
    updatedAt: DateTime.utc(2026, 12, 1),
  );
  late Dive dive;

  setUp(() async {
    await setUpTestDatabase();
    dive = await DiveRepository().createDive(
      Dive(
        id: '',
        dateTime: DateTime.utc(2026, 7, 1, 10),
        entryTime: DateTime.utc(2026, 7, 1, 10),
        exitTime: DateTime.utc(2026, 7, 1, 11),
      ),
    );
  });

  tearDown(() => tearDownTestDatabase());

  ImmichScanService service(Map<String, int> albumStatus) => ImmichScanService(
    clientFor: (_) async => ImmichApiClient(
      'https://photos.example.com',
      'test-key',
      client: _server(albumStatus),
    ),
    mediaRepository: MediaRepository(),
    diveRepository: DiveRepository(),
    enqueueUpload: (_) {},
  );

  Future<List<String?>> scan(
    Map<String, int> albumStatus, {
    List<String> albumIds = const [],
  }) async => [
    for (final row in await service(
      albumStatus,
    ).prepareForDive(account: account, dive: dive, albumIds: albumIds))
      row.item.remoteAssetId,
  ];

  test('chosen albums none of which can be read fail the scan, saying so, '
      'rather than finding nothing', () async {
    await expectLater(
      scan({'gone': 400, 'unshared': 404}, albumIds: ['gone', 'unshared']),
      throwsA(isA<ImmichAlbumsUnreadableException>()),
    );
  });

  test(
    'a key refused on every chosen album fails as the refused key',
    () async {
      await expectLater(
        scan({'trip': 401}, albumIds: ['trip']),
        throwsA(
          isA<ImmichApiException>().having(
            (e) => e.kind,
            'kind',
            ImmichErrorKind.keyRejected,
          ),
        ),
      );
    },
  );

  test(
    'one chosen album that reads is enough: the gone one is skipped',
    () async {
      expect(await scan({'gone': 400}, albumIds: ['gone', 'trip']), [
        'in-trip',
      ]);
    },
  );

  test('with the timeline read, a shared album that fails is still only '
      'skipped', () async {
    expect(await scan({'shared': 400}), isEmpty);
  });
}
