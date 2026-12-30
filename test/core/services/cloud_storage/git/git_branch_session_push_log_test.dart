import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_http_transport.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';
import 'package:submersion/core/services/cloud_storage/git/git_remote.dart';
import 'package:submersion/core/services/logger_service.dart';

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

/// The lines logged while creating the branch over [transport], which fails.
Future<List<LogEntry>> _linesOf(_FailingPushTransport transport) async {
  final seen = <LogEntry>[];
  final sub = LoggerService.logStream.listen(seen.add);
  addTearDown(sub.cancel);
  final session = gitTestSession(
    transport.remote.cloneUrl,
    transport: transport,
  );
  await expectLater(session.open(), throwsA(same(transport.error)));
  await Future<void>.delayed(Duration.zero);
  return seen;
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

    final line = lines.singleWhere((l) => l.message.contains('Push of'));
    // A warning reaches the log file without debug mode.
    expect(line.level, LogLevel.warning);
    final match = RegExp(
      r'^Push of (\d+) bytes to git\.example\.org '
      r'failed after (\d+\.\d) s',
    ).firstMatch(line.message);
    expect(match, isNotNull, reason: line.message);
    expect(int.parse(match![1]!), greaterThan(0));
    expect(double.parse(match[2]!), greaterThanOrEqualTo(0.2));
    expect(line.message, contains('SocketException: Connection reset by peer'));
  });

  test('a stale tip is not logged: the change is simply rebuilt', () async {
    final lines = await _linesOf(
      _FailingPushTransport(
        GitException('The branch moved.', code: GitErrorCode.staleTip),
      ),
    );

    expect(lines.where((l) => l.message.contains('Push of')), isEmpty);
  });
}
