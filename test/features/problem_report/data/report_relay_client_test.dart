import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/report_text_format.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';

const _env = ReportEnvironment(
  appVersion: '1.8.9.10192',
  platform: 'android',
  osVersion: '16',
);
const _issue = 'https://github.com/submersion-app/submersion/issues/6071';

void main() {
  final draft = ProblemReportDraft.create().copyWith(
    title: 'Chart is empty',
    description: 'It stays blank.',
    steps: ['Import', ' '],
    expected: 'A chart',
    githubUsername: ' @octo-cat ',
  );

  late List<http.Request> requests;
  setUp(() => requests = []);

  ReportRelayClient client(
    FutureOr<http.Response> Function(http.Request request) answer,
  ) => ReportRelayClient(
    Uri.parse('https://report.example'),
    MockClient((request) async {
      requests.add(request);
      return answer(request);
    }),
    timeout: const Duration(milliseconds: 50),
    logTimeout: const Duration(milliseconds: 400),
  );

  http.Response json(Object body, [int status = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: {'content-type': 'application/json'},
  );

  Future<SendResult> send(
    ReportRelayClient relay, {
    ProblemReportDraft? report,
    SendTarget target = const TargetUndecided(),
    Uint8List? sealedLog,
  }) => relay.send(
    draft: report ?? draft,
    environment: _env,
    installationId: 'install',
    target: target,
    sealedLog: sealedLog,
  );

  Matcher failsWith(
    RelayError error, {
    required bool resultUnknown,
    String? field,
  }) => throwsA(
    isA<RelayException>()
        .having((e) => e.error, 'error', error)
        .having((e) => e.field, 'field', field)
        .having((e) => e.resultUnknown, 'resultUnknown', resultUnknown),
  );

  final published = {
    'result': 'published',
    'issueNumber': 6071,
    'issueUrl': _issue,
    'isComment': false,
    'textHash': 'abc',
  };

  group('send', () {
    test('posts exactly the documented fields', () async {
      final relay = client((_) => json(published));

      final result = await send(relay);

      expect(
        requests.single.url.toString(),
        'https://report.example/v1/reports',
      );
      expect(jsonDecode(requests.single.body), {
        'formatVersion': 1,
        'reportId': draft.reportId,
        'token': draft.token,
        'installationId': 'install',
        'kind': 'bug',
        'title': 'Chart is empty',
        'description': 'It stays blank.',
        'steps': ['Import'],
        'expected': 'A chart',
        'githubUsername': 'octo-cat',
        'environment': {
          'appVersion': '1.8.9.10192',
          'platform': 'android',
          'osVersion': '16',
        },
        'textHash': formatReport(draft, _env).hash,
        'target': {'type': 'undecided'},
      });
      expect(
        result,
        isA<SendPublished>()
            .having((r) => r.issueNumber, 'issueNumber', 6071)
            .having((r) => r.issueUrl.toString(), 'issueUrl', _issue)
            .having((r) => r.isComment, 'isComment', isFalse),
      );
    });

    // The relay rebuilds the text from the fields and refuses any difference.
    test('sends the same steps as the text it vouches for', () async {
      final report = draft.copyWith(
        steps: ['One', String.fromCharCode(0xA0), String.fromCharCode(0x3000)],
      );
      await send(client((_) => json(published)), report: report);

      final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
      final rebuilt = report.copyWith(
        steps: (body['steps'] as List).cast<String>(),
      );
      expect(body['textHash'], formatReport(rebuilt, _env).hash);
    });

    test('takes the log along in text format 2', () async {
      await send(
        client((_) => json(published)),
        sealedLog: Uint8List.fromList([1, 2, 255]),
      );

      final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
      expect(body['formatVersion'], 2);
      expect(body['log'], 'AQL/');
      expect(body['textHash'], formatReport(draft, _env, hasLog: true).hash);
    });

    test('waits longer for an answer when the log goes along', () async {
      final relay = client((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        return json(published);
      });

      expect(await send(relay, sealedLog: Uint8List(1)), isA<SendPublished>());
      await expectLater(
        send(relay),
        failsWith(RelayError.offline, resultUnknown: true),
      );
    });

    test('says which text was published', () async {
      final result = await send(client((_) => json(published)));
      expect((result as SendPublished).textHash, 'abc');
    });

    test('keeps hidden bug fields out of a change request', () async {
      await send(
        client((_) => json(published)),
        report: draft.copyWith(kind: ReportKind.change),
      );

      final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
      expect(body['kind'], 'change');
      expect(body['steps'], isEmpty);
      expect(body['expected'], '');
    });

    test('names the chosen target', () async {
      final relay = client((_) => json(published));

      await send(relay, target: const TargetNewIssue());
      await send(relay, target: const TargetComment(12));

      expect(
        [for (final r in requests) (jsonDecode(r.body) as Map)['target']],
        [
          {'type': 'new'},
          {'type': 'comment', 'issueNumber': 12},
        ],
      );
    });

    test('returns similar issues without having published', () async {
      final result = await send(
        client(
          (_) => json({
            'result': 'similar',
            'issues': [
              {'number': 6071, 'title': 'グラフが空', 'url': _issue},
            ],
          }),
        ),
      );

      final issue = (result as SendNeedsChoice).issues.single;
      expect(issue.number, 6071);
      expect(issue.title, 'グラフが空');
      expect(issue.url.toString(), _issue);
    });

    const codes = {
      'invalid': (RelayError.invalid, 400, false),
      'blocked': (RelayError.blocked, 403, false),
      'text_mismatch': (RelayError.textMismatch, 409, false),
      'target_closed': (RelayError.targetClosed, 409, false),
      'log_refused': (RelayError.logRefused, 413, false),
      'rate_limited': (RelayError.rateLimited, 429, false),
      'github_unavailable': (RelayError.githubUnavailable, 503, true),
    };
    for (final MapEntry(key: code, value: (error, status, unknown))
        in codes.entries) {
      test('reads the error code $code', () async {
        await expectLater(
          send(client((_) => json({'error': code}, status))),
          failsWith(error, resultUnknown: unknown),
        );
      });
    }

    test('names the field an invalid answer is about', () async {
      await expectLater(
        send(
          client(
            (_) => json({'error': 'invalid', 'field': 'githubUsername'}, 400),
          ),
        ),
        failsWith(
          RelayError.invalid,
          field: 'githubUsername',
          resultUnknown: false,
        ),
      );
    });

    test(
      'does not know the result after a timeout or lost connection',
      () async {
        await expectLater(
          send(client((_) => Completer<http.Response>().future)),
          failsWith(RelayError.offline, resultUnknown: true),
        );
        await expectLater(
          send(client((_) => throw http.ClientException('reset'))),
          failsWith(RelayError.offline, resultUnknown: true),
        );
      },
    );

    test('treats an answer it cannot read as unexpected', () async {
      for (final response in [
        http.Response('<html>Bad gateway</html>', 502),
        http.Response('<html>Hotel login</html>', 200),
        json({'result': 'published'}),
        json({...published, 'issueUrl': 'https://evil.example/issues/1'}),
        json({
          ...published,
          'issueUrl': 'https://github.com/submersion-app/submersion.evil/1',
        }),
      ]) {
        await expectLater(
          send(client((_) => response)),
          failsWith(RelayError.unexpected, resultUnknown: true),
        );
      }
    });
  });

  Map<String, Object> status(String token, {String state = 'open'}) => {
    'token': token,
    'issueNumber': 6071,
    'issueUrl': _issue,
    'isComment': false,
    'textHash': 'abc',
    'state': state,
  };

  group('status', () {
    test('leaves out tokens the relay no longer knows', () async {
      final result = await client(
        (_) => json({
          'reports': [status('a'), status('b', state: 'closed')],
        }),
      ).status(['a', 'b', 'gone']);

      expect(result, {'a': SentReportState.open, 'b': SentReportState.closed});
    });

    test('asks for at most 100 tokens at a time', () async {
      await client(
        (_) => json({'reports': <Object>[]}),
      ).status([for (var i = 0; i < 150; i++) '$i']);

      expect(
        [
          for (final r in requests)
            ((jsonDecode(r.body) as Map)['tokens'] as List).length,
        ],
        [100, 50],
      );
    });

    test('asks nothing without tokens', () async {
      await client((_) => json({})).status([]);

      expect(requests, isEmpty);
    });
  });

  test('find returns a published report, or null for an unknown one', () async {
    final found = await client(
      (_) => json({
        'reports': [status('a')],
      }),
    ).find('a');
    final missing = await client(
      (_) => json({'reports': <Object>[]}),
    ).find('a');

    expect(found?.issueNumber, 6071);
    expect(found?.textHash, 'abc');
    expect(missing, isNull);
  });

  test('delete sends the token and accepts an empty answer', () async {
    await client((_) => http.Response('', 204)).delete('a');

    expect(requests.single.url.path, '/v1/reports/delete');
    expect(jsonDecode(requests.single.body), {'token': 'a'});
  });
}
