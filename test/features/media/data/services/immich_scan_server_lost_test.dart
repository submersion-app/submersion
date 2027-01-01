import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/data/services/connector_scan_state.dart';
import 'package:submersion/features/media/data/services/immich_scan_service.dart';

import '../../../../helpers/test_database.dart';

/// Marks an answer that never comes: the connection fails instead.
const int _noAnswer = 0;

/// An Immich server with one photo on the timeline and one in each of
/// [albums], both taken during the dive. [answers] gives an album's reads
/// their statuses in turn, the last one for every read after it. An album in
/// [paged] has a second page, with a photo more. One in [busy] never runs out
/// of pages over a range of months.
class _Server {
  _Server({
    required this.albums,
    this.answers = const {},
    this.listAnswers = const [200],
    this.userAnswer = _noAnswer,
    this.paged = const {},
    this.busy = const {},
  });

  final List<String> albums;
  final Map<String, List<int>> answers;
  final List<int> listAnswers;

  /// What the server answers when asked whether it is there at all.
  final int userAnswer;
  final Set<String> paged;
  final Set<String> busy;

  /// Every album read asked for, retries and further pages included, but not
  /// the reads of a [busy] album over months.
  final albumReads = <String>[];
  int listReads = 0;

  late final client = MockClient((request) async {
    final path = request.url.path;
    if (path == '/api/albums') {
      return _answer(_inTurn(listAnswers, listReads++), [
        for (final id in albums) {'id': id, 'ownerId': 'friend'},
      ]);
    }
    if (path == '/api/users/me') {
      return _answer(userAnswer, {'id': 'me', 'name': 'Me'});
    }
    if (path != '/api/search/metadata') return http.Response('', 404);
    final body = jsonDecode(request.body) as Map<String, Object?>;
    if (body['albumIds'] case [final String id]) {
      final range = DateTime.parse(
        body['takenBefore']! as String,
      ).difference(DateTime.parse(body['takenAfter']! as String));
      if (busy.contains(id) && range > const Duration(days: 30)) {
        return _answer(200, {
          'assets': {'items': <Object>[], 'nextPage': '2'},
        });
      }
      final first = body['page'] == 1;
      final before = albumReads.where((read) => read == id).length;
      albumReads.add(id);
      return _answer(
        _inTurn(answers[id] ?? const [200], before),
        _page(
          first ? 'in-$id' : 'more-in-$id',
          nextPage: first && paged.contains(id) ? '2' : null,
        ),
      );
    }
    return _answer(200, _page('mine'));
  });

  static int _inTurn(List<int> statuses, int read) =>
      read < statuses.length ? statuses[read] : statuses.last;

  static http.Response _answer(int status, Object body) {
    if (status == _noAnswer) throw http.ClientException('connection lost');
    return http.Response(status == 200 ? jsonEncode(body) : '', status);
  }

  static Map<String, Object?> _page(String assetId, {String? nextPage}) => {
    'assets': {
      'items': [
        {
          'id': assetId,
          'type': 'IMAGE',
          'originalFileName': '$assetId.jpg',
          'localDateTime': '2026-07-01T10:30:00.000Z',
        },
      ],
      'nextPage': nextPage,
    },
  };
}

/// Issue #6299: a server lost part way through a scan.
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

  ImmichScanService service(_Server server) => ImmichScanService(
    clientFor: (_) async => ImmichApiClient(
      'https://photos.example.com',
      'test-key',
      client: server.client,
    ),
    mediaRepository: MediaRepository(),
    diveRepository: DiveRepository(),
    enqueueUpload: (_) {},
    now: () => DateTime(2026, 7, 2, 12),
    albumRetryDelay: Duration.zero,
  );

  Future<ConnectorScanSummary> scan(
    _Server server, {
    List<String> albumIds = const [],
    List<Dive> moreDives = const [],
  }) => service(server).scanDives(
    account: account,
    dives: [dive, ...moreDives],
    albumIds: albumIds,
  );

  Matcher unreachable() => isA<ImmichApiException>().having(
    (e) => e.kind,
    'kind',
    ImmichErrorKind.unreachable,
  );

  void expectAllRead(ConnectorScanSummary summary) {
    expect(summary.albumsNotRead, 0);
    expect(summary.albumListNotRead, isFalse);
    expect(summary.stoppedBy, isNull);
  }

  Future<Set<String?>> linked() async => {
    for (final row in await MediaRepository().getMediaForDive(dive.id))
      row.remoteAssetId,
  };

  test('a server that stops answering ends the album reads after one retry, '
      'and the summary counts every album not read', () async {
    final server = _Server(
      albums: ['a', 'b', 'c', 'd'],
      answers: {
        'b': [_noAnswer],
      },
    );

    final summary = await scan(server);

    expect(server.albumReads, ['a', 'b', 'b']);
    expect(summary.albumsNotRead, 3);
    expect(summary.stoppedBy, unreachable());
    // What was read before the connection went still counts.
    expect(await linked(), {'mine', 'in-a'});
  });

  test('an album read that works the second time loses nothing', () async {
    final server = _Server(
      albums: ['a', 'b'],
      answers: {
        'a': [_noAnswer, 200],
      },
    );

    final summary = await scan(server);

    expect(server.albumReads, ['a', 'a', 'b']);
    expectAllRead(summary);
    expect(await linked(), {'mine', 'in-a', 'in-b'});
  });

  // A proxy in front of a server that is down answers for it.
  for (final status in [502, 503, 504]) {
    test('a proxy answering $status for the server ends the album reads '
        'too', () async {
      final server = _Server(
        albums: ['a', 'b', 'c'],
        answers: {
          'a': [status],
        },
      );

      final summary = await scan(server);

      expect(server.albumReads, ['a', 'a']);
      expect(summary.albumsNotRead, 3);
    });
  }

  // A search can take longer than a request waits, on a server that is up.
  for (final userAnswer in [200, 403]) {
    test('one album that never answers, on a server that does '
        '($userAnswer), costs only that album', () async {
      final server = _Server(
        albums: ['a', 'slow', 'c'],
        answers: {
          'slow': [_noAnswer],
        },
        userAnswer: userAnswer,
      );

      final summary = await scan(server);

      expect(server.albumReads, ['a', 'slow', 'slow', 'c']);
      expect(summary.albumsNotRead, 1);
      expect(summary.stoppedBy, isNull);
      expect(await linked(), {'mine', 'in-a', 'in-c'});
    });
  }

  test('three albums in a row without an answer end the reads, whatever '
      'else the server answers', () async {
    final server = _Server(
      albums: ['s1', 's2', 'b', 's3', 's4', 's5', 'e'],
      answers: {
        for (final id in ['s1', 's2', 's3', 's4', 's5']) id: [504],
      },
      userAnswer: 200,
    );

    final summary = await scan(server);

    expect(server.albumReads, [
      ...['s1', 's1', 's2', 's2', 'b'],
      ...['s3', 's3', 's4', 's4', 's5', 's5'],
    ]);
    expect(summary.albumsNotRead, 6);
    expect(summary.stoppedBy, isA<ImmichApiException>());
  });

  test('a server failing on everything ends the reads after three albums in '
      'a row', () async {
    // Up, but broken: its database is down.
    final server = _Server(
      albums: ['a', 'b', 'c', 'd', 'e', 'f'],
      answers: {
        for (final id in ['b', 'c', 'd', 'e', 'f']) id: [500],
      },
      userAnswer: 500,
    );

    final summary = await scan(server);

    expect(server.albumReads, ['a', 'b', 'c', 'd']);
    expect(summary.albumsNotRead, 5);
    expect(summary.stoppedBy, isA<ImmichApiException>());
  });

  // The account endpoint failing says nothing of the album search.
  for (final (name, status, reads) in [
    ('breaks', 500, ['a', 'bad', 'c']),
    ('has no answer', _noAnswer, ['a', 'bad', 'bad', 'c']),
  ]) {
    test('one album whose search $name, on a server whose account endpoint '
        'fails too, costs only that album', () async {
      final server = _Server(
        albums: ['a', 'bad', 'c'],
        answers: {
          'bad': [status],
        },
        userAnswer: 500,
      );

      final summary = await scan(server);

      expect(server.albumReads, reads);
      expect(summary.albumsNotRead, 1);
      expect(summary.stoppedBy, isNull);
      expect(await linked(), {'mine', 'in-a', 'in-c'});
    });
  }

  test('albums the server fails on, however many in a row, do not end the '
      'reads while the rest of it works', () async {
    final server = _Server(
      albums: ['b1', 'b2', 'b3', 'b4', 'c'],
      answers: {
        for (final id in ['b1', 'b2', 'b3', 'b4']) id: [500],
      },
      userAnswer: 200,
    );

    final summary = await scan(server);

    expect(summary.albumsNotRead, 4);
    expect(summary.stoppedBy, isNull);
    expect(await linked(), {'mine', 'in-c'});
  });

  test('chosen albums that never answered fail the scan as unreachable, not '
      'as a bad choice, on a server that is up', () async {
    final server = _Server(
      albums: const [],
      answers: {
        'gone': [400],
        'slow': [_noAnswer],
      },
      userAnswer: 200,
    );

    await expectLater(
      scan(server, albumIds: ['gone', 'slow']),
      throwsA(unreachable()),
    );
  });

  test('a key refused part way ends the reads, with no second try', () async {
    final server = _Server(
      albums: ['a', 'b', 'c'],
      answers: {
        'b': [401],
      },
    );

    final summary = await scan(server);

    expect(server.albumReads, ['a', 'b']);
    expect(summary.albumsNotRead, 2);
    expect(
      summary.stoppedBy,
      isA<ImmichApiException>().having(
        (e) => e.kind,
        'kind',
        ImmichErrorKind.keyRejected,
      ),
    );
    expect(await linked(), {'mine', 'in-a'});
  });

  test('an album gone from the server is skipped, and the scan is still '
      'complete', () async {
    final server = _Server(
      albums: ['gone', 'b'],
      answers: {
        'gone': [400],
      },
    );

    final summary = await scan(server);

    expect(server.albumReads, ['gone', 'b']);
    expectAllRead(summary);
    expect(await linked(), {'mine', 'in-b'});
  });

  test('an album the server fails on is counted, and the others are still '
      'read', () async {
    final server = _Server(
      albums: ['bad', 'b'],
      answers: {
        'bad': [500],
      },
      userAnswer: 200,
    );

    final summary = await scan(server);

    expect(server.albumReads, ['bad', 'b']);
    expect(summary.albumsNotRead, 1);
    expect(summary.stoppedBy, isNull);
    expect(await linked(), {'mine', 'in-b'});
  });

  test('a connection lost before the album list is read leaves the scan '
      'incomplete, after one retry', () async {
    final server = _Server(albums: ['a'], listAnswers: [_noAnswer]);

    final summary = await scan(server);

    expect(server.listReads, 2);
    expect(server.albumReads, isEmpty);
    expect(summary.albumListNotRead, isTrue);
    expect(summary.stoppedBy, unreachable());
    expect(await linked(), {'mine'});
  });

  test('a key that may not list albums reads the timeline alone, which is '
      'all such a scan reads', () async {
    final server = _Server(albums: ['a'], listAnswers: [403]);

    final summary = await scan(server);

    expect(server.listReads, 1);
    expectAllRead(summary);
  });

  test('a key revoked before the album list is read leaves the scan '
      'incomplete', () async {
    final server = _Server(albums: ['a'], listAnswers: [401]);

    final summary = await scan(server);

    expect(server.listReads, 1);
    expect(summary.albumListNotRead, isTrue);
    expect(
      summary.stoppedBy,
      isA<ImmichApiException>().having(
        (e) => e.kind,
        'kind',
        ImmichErrorKind.keyRejected,
      ),
    );
    expect(await linked(), {'mine'});
  });

  test('chosen albums: a server lost part way keeps what was read', () async {
    final server = _Server(
      albums: const [],
      answers: {
        'b': [_noAnswer],
      },
    );

    final summary = await scan(server, albumIds: ['a', 'b', 'c']);

    expect(summary.albumsNotRead, 2);
    expect(await linked(), {'in-a'});
  });

  test('a chosen album the server fails on fails the scan as the server\'s '
      'error, not as a bad choice', () async {
    final server = _Server(
      albums: const [],
      answers: {
        'a': [500],
      },
      userAnswer: 500,
    );

    await expectLater(
      scan(server, albumIds: ['a']),
      throwsA(
        isA<ImmichApiException>().having((e) => e.statusCode, 'status', 500),
      ),
    );
  });

  test('a server lost between two pages of the first chosen album keeps the '
      'page it gave', () async {
    final server = _Server(
      albums: const [],
      answers: {
        'a': [200, _noAnswer],
      },
      paged: {'a'},
    );

    final summary = await scan(server, albumIds: ['a', 'b']);

    expect(await linked(), {'in-a'});
    expect(summary.albumsNotRead, 2);
    expect(summary.stoppedBy, unreachable());
  });

  test('a server lost part way through the first chosen album, too busy to '
      'read whole, keeps the dives read before it', () async {
    final later = await DiveRepository().createDive(
      Dive(
        id: '',
        dateTime: DateTime.utc(2026, 12, 1, 10),
        entryTime: DateTime.utc(2026, 12, 1, 10),
        exitTime: DateTime.utc(2026, 12, 1, 11),
      ),
    );
    final server = _Server(
      albums: const [],
      answers: {
        'a': [200, _noAnswer],
      },
      busy: {'a'},
    );

    final summary = await scan(server, albumIds: ['a'], moreDives: [later]);

    expect(server.albumReads, ['a', 'a', 'a']);
    expect(await linked(), {'in-a'});
    expect(summary.albumsNotRead, 1);
    expect(summary.stoppedBy, unreachable());
  });

  test('chosen albums: a server lost before any was read fails the scan as '
      'unreachable, a gone album before it or not', () async {
    final server = _Server(
      albums: const [],
      answers: {
        'gone': [400],
        'b': [_noAnswer],
      },
    );

    await expectLater(
      scan(server, albumIds: ['gone', 'b', 'c']),
      throwsA(unreachable()),
    );
    expect(server.albumReads, ['gone', 'b', 'b']);
  });

  test('preparing rows reports the albums not read', () async {
    final server = _Server(
      albums: ['a', 'b'],
      answers: {
        'a': [_noAnswer],
      },
    );
    final summary = ConnectorScanSummary();

    final rows = await service(
      server,
    ).prepareForDive(account: account, dive: dive, summary: summary);

    expect(rows.map((row) => row.item.remoteAssetId), ['mine']);
    expect(summary.albumsNotRead, 2);
  });

  group('poll', () {
    late ImmichConnectorState state;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      state = ImmichConnectorState(
        prefs: await SharedPreferences.getInstance(),
        accountId: account.id,
      );
    });

    test('a server lost part way fails the check, so the next start checks '
        'again, and keeps what was read', () async {
      final server = _Server(
        albums: ['a', 'b'],
        answers: {
          'b': [_noAnswer],
        },
      );

      await expectLater(
        service(server).poll(account: account, state: state),
        throwsA(unreachable()),
      );

      expect(await state.lastPollAt(), isNull);
      expect(await linked(), {'mine', 'in-a'});
    });

    test('a chosen album read only in part links what it gave and fails the '
        'check, on a server that is up', () async {
      await state.setAlbumIds(['a']);
      final server = _Server(
        albums: const [],
        answers: {
          'a': [200, _noAnswer],
        },
        paged: {'a'},
        userAnswer: 200,
      );

      await expectLater(
        service(server).poll(account: account, state: state),
        throwsA(unreachable()),
      );

      expect(await state.lastPollAt(), isNull);
      expect(await linked(), {'in-a'});
    });

    test('an album list the server fails to give fails the check', () async {
      final server = _Server(albums: ['a'], listAnswers: [500]);

      await expectLater(
        service(server).poll(account: account, state: state),
        throwsA(isA<ImmichApiException>()),
      );

      expect(server.listReads, 1);
      expect(await state.lastPollAt(), isNull);
      expect(await linked(), {'mine'});
    });

    test('one album the server fails on does not fail the check', () async {
      final server = _Server(
        albums: ['bad'],
        answers: {
          'bad': [500],
        },
        userAnswer: 200,
      );

      await service(server).poll(account: account, state: state);

      expect(await state.lastPollAt(), isNotNull);
    });
  });
}
