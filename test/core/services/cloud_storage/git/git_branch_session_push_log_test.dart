import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_session.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_http_transport.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';
import 'package:submersion/core/services/cloud_storage/git/git_remote.dart';
import 'package:submersion/core/services/logger_service.dart';

import '../../../../helpers/git_cli.dart';
import '../../../../helpers/git_http_backend_server.dart';
import '../../../../helpers/git_test_session.dart';

/// An empty repository whose pushes fail with [error] after [pushTakes].
class _FailingPushTransport extends GitHttpTransport {
  _FailingPushTransport(this.error, {this.pushTakes = Duration.zero})
    : super(
        GitRemote(
          cloneUrl: Uri.parse('https://git.example.org/me/dives.git'),
          username: 'u',
          token: 't',
        ),
      );

  final Object error;
  final Duration pushTakes;

  @override
  Future<GitRefAdvertisement> lsRefs(String branch) async =>
      const GitRefAdvertisement(
        protocolVersion: 2,
        headSymref: null,
        branchTip: null,
        isEmpty: true,
        supportsFilter: true,
        supportsShallow: true,
      );

  @override
  Future<void> push({
    required String branch,
    required GitObjectId? oldTip,
    required GitObjectId newTip,
    required Stream<List<int>> pack,
    int packBytes = 0,
  }) async {
    await Future<void>.delayed(pushTakes);
    throw error;
  }
}

/// A real host's transport that runs [beforePush] ahead of every push.
class _HookedTransport extends GitHttpTransport {
  _HookedTransport(Uri url)
    : super(GitRemote(cloneUrl: url, username: 'u', token: 't'));

  Future<void> Function()? beforePush;

  @override
  Future<void> push({
    required String branch,
    required GitObjectId? oldTip,
    required GitObjectId newTip,
    required Stream<List<int>> pack,
    int packBytes = 0,
  }) async {
    await beforePush?.call();
    await super.push(
      branch: branch,
      oldTip: oldTip,
      newTip: newTip,
      pack: pack,
      packBytes: packBytes,
    );
  }
}

/// The push failures logged while [action] runs.
Future<List<LogEntry>> _pushLines(Future<void> Function() action) async {
  final seen = <LogEntry>[];
  final sub = LoggerService.logStream.listen(seen.add);
  addTearDown(sub.cancel);
  await action();
  await Future<void>.delayed(Duration.zero);
  await sub.cancel();
  return seen.where((l) => l.message.startsWith('Push of ')).toList();
}

/// The push failures logged while creating the branch over [transport],
/// which fails.
Future<List<LogEntry>> _linesOf(_FailingPushTransport transport) =>
    _pushLines(() async {
      final session = gitTestSession(
        transport.remote.cloneUrl,
        transport: transport,
      );
      await expectLater(session.open(), throwsA(same(transport.error)));
    });

Matcher _gitError(GitErrorCode code) =>
    throwsA(isA<GitException>().having((e) => e.code, 'code', code));

/// One line, with the size, the time and the host's stale-tip refusal.
void _expectOneStaleLine(List<LogEntry> lines) {
  expect(lines, hasLength(1));
  expect(lines.single.level, LogLevel.warning);
  expect(
    lines.single.message,
    matches(RegExp(r'^Push of [1-9]\d* bytes to \S+ failed after \d+\.\d s')),
  );
  expect(lines.single.message, contains('GitException(staleTip'));
}

void main() {
  test('a failed push logs its size, how long it ran and the cause', () async {
    final lines = await _linesOf(
      _FailingPushTransport(
        GitException(
          'Could not reach git.example.org.',
          code: GitErrorCode.unreachable,
          cause: const SocketException('Connection reset by peer'),
        ),
        pushTakes: const Duration(milliseconds: 250),
      ),
    );

    final line = lines.single;
    // A warning reaches the log file without debug mode.
    expect(line.level, LogLevel.warning);
    final match = RegExp(
      r'^Push of (\d+) bytes to https://git\.example\.org '
      r'failed after (\d+\.\d) s',
    ).firstMatch(line.message);
    expect(match, isNotNull, reason: line.message);
    expect(int.parse(match![1]!), greaterThan(0));
    expect(double.parse(match[2]!), greaterThanOrEqualTo(0.2));
    expect(line.message, contains('SocketException: Connection reset by peer'));
  });

  test('a stale tip on a branch nobody created is logged', () async {
    // Nothing to adopt, so the refusal is what the caller gets.
    _expectOneStaleLine(
      await _linesOf(
        _FailingPushTransport(
          GitException('The branch moved.', code: GitErrorCode.staleTip),
        ),
      ),
    );
  });

  group('against a real host', () {
    final skip = skipUnlessGit();

    /// A session with one file on its branch, and its repository.
    Future<
      ({
        GitBranchSession session,
        _HookedTransport transport,
        Directory repo,
        Uri url,
      })
    >
    start() async {
      final server = await startGitTestServer();
      final repo = await server.createBareRepo('sync');
      final url = server.repoUrl('sync');
      final transport = _HookedTransport(url);
      final session = gitTestSession(url, transport: transport);
      await session.open();
      await session.commit(
        GitChange(puts: {'Submersion Sync/x.json': gitText('x')}),
        messagePrefix: 'Sync',
      );
      return (session: session, transport: transport, repo: repo, url: url);
    }

    /// Another device that moves the tip each time it is called.
    Future<void> Function() peerOf(Uri url) {
      final peer = gitTestSession(url);
      var n = 0;
      return () async {
        await peer.commit(
          GitChange(puts: {'Submersion Sync/peer.json': gitText('${n++}')}),
          messagePrefix: 'Sync',
        );
      };
    }

    Future<void> commitMine(GitBranchSession session) => session.commit(
      GitChange(puts: {'Submersion Sync/mine.json': gitText('mine')}),
      messagePrefix: 'Sync',
    );

    test('a commit rebuilt on a moved tip logs no failure', () async {
      final (:session, :transport, repo: _, :url) = await start();
      final peer = peerOf(url);
      var raced = false;
      transport.beforePush = () async {
        if (raced) return;
        raced = true;
        await peer();
      };
      expect(await _pushLines(() => commitMine(session)), isEmpty);
      expect(raced, isTrue);
    }, skip: skip);

    test('a commit that runs out of attempts logs its last push', () async {
      final (:session, :transport, repo: _, :url) = await start();
      transport.beforePush = peerOf(url);
      _expectOneStaleLine(
        await _pushLines(
          () => expectLater(
            commitMine(session),
            _gitError(GitErrorCode.staleTip),
          ),
        ),
      );
    }, skip: skip);

    test('a history reset the host refuses is logged', () async {
      final (:session, transport: _, :repo, url: _) = await start();
      await runGit(repo, ['config', 'receive.denyNonFastForwards', 'true']);
      final lines = await _pushLines(
        () => expectLater(
          session.resetHistoryIfDue(force: true),
          _gitError(GitErrorCode.protectedBranch),
        ),
      );
      _expectOneStaleLine(lines);
      expect(lines.single.message, contains('non-fast-forward'));
    }, skip: skip);

    test('a forced reset that runs out of attempts is logged', () async {
      final (:session, :transport, repo: _, :url) = await start();
      transport.beforePush = peerOf(url);
      _expectOneStaleLine(
        await _pushLines(
          () => expectLater(
            session.resetHistoryIfDue(force: true),
            _gitError(GitErrorCode.staleTip),
          ),
        ),
      );
    }, skip: skip);

    test('a due reset left for the next sync logs no failure', () async {
      final (session: _, :transport, repo: _, :url) = await start();
      final due = gitTestSession(
        url,
        transport: transport,
        resetThresholdBytes: 1,
      );
      await due.open();
      transport.beforePush = peerOf(url);
      expect(
        await _pushLines(
          () async => expect(await due.resetHistoryIfDue(), isFalse),
        ),
        isEmpty,
      );
    }, skip: skip);
  });
}
