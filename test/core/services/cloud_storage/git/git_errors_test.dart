import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';

/// A cause whose own text cannot be produced.
class _Unprintable {
  @override
  String toString() => throw StateError('no text');
}

void main() {
  group('GitException.toString', () {
    test('names the underlying cause', () {
      final e = GitException(
        'Could not reach git.example.org.',
        code: GitErrorCode.unreachable,
        host: 'git.example.org',
        cause: const SocketException('Connection reset by peer'),
      );
      expect(
        e.toString(),
        'GitException(unreachable): Could not reach git.example.org. '
        '(SocketException: Connection reset by peer)',
      );
    });

    test('tells a timeout from a dropped connection', () {
      final e = GitException(
        'Could not reach git.example.org.',
        code: GitErrorCode.unreachable,
        cause: TimeoutException(null, const Duration(seconds: 60)),
      );
      expect(e.toString(), contains('TimeoutException after 0:01:00'));
    });

    test('names the HTTP status, which a proxy may send with no text', () {
      final e = GitException(
        'The Git host reported an error.',
        code: GitErrorCode.server,
        statusCode: 504,
      );
      expect(
        e.toString(),
        'GitException(server, HTTP 504): The Git host reported an error.',
      );
    });

    test('keeps the host\'s own words next to the cause', () {
      final e = GitException(
        'The Git host refused to reset the branch history.',
        code: GitErrorCode.protectedBranch,
        serverReason: 'non-fast-forward',
        cause: 'the first refusal',
      );
      expect(
        e.toString(),
        'GitException(protectedBranch): The Git host refused to reset the '
        'branch history. (the first refusal) [non-fast-forward]',
      );
    });

    test('adds nothing when there is nothing more to say', () {
      final e = GitException('Not there.', code: GitErrorCode.notFound);
      expect(e.toString(), 'GitException(notFound): Not there.');
    });

    test('never throws for a cause that cannot be printed', () {
      final e = GitException(
        'Could not reach git.example.org.',
        code: GitErrorCode.unreachable,
        cause: _Unprintable(),
      );
      expect(e.toString(), contains('Could not reach git.example.org.'));
    });
  });
}
