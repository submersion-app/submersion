@TestOn('browser')
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/platform/web/cors_diagnoser.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_host_resolver.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_client.dart';
import 'package:submersion/core/services/cloud_storage/git/git_config.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';

const _giteaUrl = String.fromEnvironment('GIT_API_GITEA_URL');
const _giteaToken = String.fromEnvironment('GIT_API_GITEA_TOKEN');
const _giteaReadToken = String.fromEnvironment('GIT_API_GITEA_READ_TOKEN');
const _forgejoUrl = String.fromEnvironment('GIT_API_FORGEJO_URL');
const _forgejoToken = String.fromEnvironment('GIT_API_FORGEJO_TOKEN');
const _forgejoReadToken = String.fromEnvironment('GIT_API_FORGEJO_READ_TOKEN');
const _noCorsUrl = String.fromEnvironment('GIT_API_NOCORS_URL');

/// The browser against real Gitea and Forgejo servers (issue #4163), found by
/// asking them which server they run, as a self-hosted one is.
///
/// Needs the GIT_API_* `--dart-define`s and servers started by
/// scripts/testing/start_git_host.sh; without them it skips, saying so.
void main() {
  GitBranchClient client(String url, String token, String device) {
    final client = gitBrowserClient(
      GitConfig(repoUrl: url, username: 'check', token: token),
      () async => GitCommitIdentity(name: device, messageLabel: device),
    );
    addTearDown(client.close);
    return client;
  }

  Uint8List noise(int length) {
    final random = Random(length);
    return Uint8List.fromList([
      for (var i = 0; i < length; i++) random.nextInt(256),
    ]);
  }

  GitChange put(String path, Uint8List bytes) =>
      GitChange(puts: {path: GitPut.bytes(bytes)});

  for (final (name, url, token, readToken) in [
    ('Gitea', _giteaUrl, _giteaToken, _giteaReadToken),
    ('Forgejo', _forgejoUrl, _forgejoToken, _forgejoReadToken),
  ]) {
    group(name, () {
      final skip = url.isEmpty
          ? 'GIT_API_${name.toUpperCase()}_URL not set'
          : null;
      const timeout = Timeout(Duration(minutes: 2));
      // The server outlives a local run, so each run has its own files.
      final run = DateTime.now().millisecondsSinceEpoch;

      test(
        'the push check writes nothing',
        () async {
          final writer = client(url, token, 'Writer');
          final before = await writer.inspect();
          await writer.checkPushAccess();
          expect(await writer.inspect(), before);
          final tip = (await writer.open()).tip;
          await writer.checkPushAccess();
          expect((await writer.refresh()).tip, tip);
        },
        skip: skip,
        timeout: timeout,
      );

      test(
        'a token that may only read fails the push check',
        () => expectLater(
          client(url, readToken, 'Reader').checkPushAccess(),
          throwsA(
            isA<GitException>().having(
              (e) => e.code,
              'code',
              GitErrorCode.forbidden,
            ),
          ),
        ),
        skip:
            skip ??
            (readToken.isEmpty
                ? 'GIT_API_${name.toUpperCase()}_READ_TOKEN not set'
                : null),
        timeout: timeout,
      );

      test(
        'a full-size part is written, read back and deleted',
        () async {
          final path = 'Submersion Sync/part-$run.bin';
          final bytes = noise(8 * 1024 * 1024);
          final writer = client(url, token, 'Writer');
          await writer.open();
          await writer.commit(put(path, bytes), messagePrefix: 'Sync');

          final reader = client(url, token, 'Reader');
          final seen = await reader.open();
          expect(seen.index.entries[path]?.size, bytes.length);
          expect(await reader.readFile(path), bytes);

          await reader.commit(
            GitChange(deletes: {path: null}),
            messagePrefix: 'Sync',
          );
          final after = await writer.refresh();
          expect(after.index.entries, isNot(contains(path)));
        },
        skip: skip,
        timeout: timeout,
      );

      test(
        'two devices committing at once keep both files',
        () async {
          final a = client(url, token, 'A');
          final b = client(url, token, 'B');
          await a.open();
          await b.open();
          final fromA = 'Submersion Sync/a-$run.json';
          final fromB = 'Submersion Sync/b-$run.json';
          await Future.wait([
            a.commit(put(fromA, noise(100)), messagePrefix: 'Sync'),
            b.commit(put(fromB, noise(200)), messagePrefix: 'Sync'),
          ]);
          final view = await client(url, token, 'C').open();
          expect(view.index.entries.keys, containsAll([fromA, fromB]));
        },
        skip: skip,
        timeout: timeout,
      );
    });
  }

  test('a server that refuses this site is diagnosed as blocked', () async {
    Object? failure;
    try {
      await client(_noCorsUrl, 'unused', 'A').open();
    } catch (error) {
      failure = error;
    }
    expect(
      failure,
      isA<GitException>().having(
        (e) => e.code,
        'code',
        GitErrorCode.unreachable,
      ),
    );
    final diagnosis = diagnoseGit(
      error: failure!,
      cloneUrl: Uri.parse(_noCorsUrl),
      origin: Uri.base.origin,
    );
    // The test server is on this machine, so a private address.
    expect(diagnosis?.verdict, CorsVerdict.blockedOrUntrusted);
    expect(diagnosis?.ruleTemplate, contains(Uri.base.origin));
  }, skip: _noCorsUrl.isEmpty ? 'GIT_API_NOCORS_URL not set' : null);
}
