import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/accounts/account_identity.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_api_session.dart';
import 'package:submersion/core/services/cloud_storage/git/api/gitea_api.dart';
import 'package:submersion/core/services/cloud_storage/git/api/github_api.dart';
import 'package:submersion/core/services/cloud_storage/git/api/gitlab_api.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_host_api.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_client.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_files.dart';
import 'package:submersion/core/services/cloud_storage/git/git_config.dart';
import 'package:submersion/core/services/cloud_storage/git/git_credentials_store.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';
import 'package:submersion/core/services/cloud_storage/git/git_remote.dart';
import 'package:submersion/core/services/cloud_storage/git_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/store_write_seal.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';

import '../../../helpers/fake_git_server.dart';
import '../../../helpers/fake_gitea_server.dart';
import '../../../helpers/fake_github_server.dart';
import '../../../helpers/fake_gitlab_server.dart';
import '../../../helpers/git_bare_repo.dart';
import '../../../helpers/git_cli.dart';
import '../../../helpers/git_host_api_suite.dart';
import '../../../helpers/git_http_backend_server.dart';
import '../../../helpers/git_test_provider.dart';
import '../../../helpers/git_test_session.dart';
import '../../../helpers/global_test_defaults.dart';
import '../../../support/fake_keychain_storage.dart';

Uint8List _bytes(String s) => Uint8List.fromList(utf8.encode(s));

/// The provider as a browser runs it: on a host's API, not Git's protocol.
Future<(GitStorageProvider, GitConfig)> _provider(
  String url,
  GitHostApi Function(GitRemote remote) api, {
  int resetThresholdBytes = 1000,
}) async {
  final config = GitConfig(
    repoUrl: url,
    username: 'you',
    token: FakeGitServer.token,
  );
  final store = GitCredentialsStore(storage: InMemoryKeychain());
  await store.save(config);
  final provider = GitStorageProvider(
    store: store,
    clientFactory: (config, identity) => GitApiSession(
      connect: () async => api(config.toRemote()),
      branch: config.branch,
      identity: identity,
      retryDelay: (_) => Duration.zero,
      resetThresholdBytes: resetThresholdBytes,
    ),
    device: () async => (deviceId: gitTestDeviceId, deviceName: 'Browser'),
    encryptionEnabled: () async => false,
    deleteQuietPeriod: const Duration(minutes: 10),
    minPushSpacing: Duration.zero,
    resetThresholdBytes: resetThresholdBytes,
  );
  addTearDown(provider.dispose);
  return (provider, config);
}

/// A client on a slow uplink, whose requests are twice the file's size.
class _SlowClient extends Fake implements GitBranchClient {
  static const Duration takes = Duration(seconds: 75);

  @override
  final GitBranchView current = GitApiSnapshot(
    tip: GitObjectId.zero,
    index: GitIndex.empty,
    meta: const GitBranchMeta(),
    files: const {},
  );

  @override
  bool get canResetHistory => true;

  @override
  int bytesToSend(int size) => 2 * size;

  @override
  Future<bool> checkPubliclyReadable() async => false;

  @override
  Future<GitBranchView> commit(
    GitChange change, {
    required String messagePrefix,
  }) => Future.delayed(takes, () => current);

  @override
  void close() {}
}

void main() {
  const file = 'Submersion Sync/a.json';

  test('an upload gets the time its requests need, not its file', () {
    fakeAsync((async) {
      final store = GitCredentialsStore(storage: InMemoryKeychain());
      final provider = GitStorageProvider(
        store: store,
        clientFactory: (_, _) => _SlowClient(),
        minPushSpacing: Duration.zero,
      );
      Object? outcome;
      unawaited(() async {
        await store.save(
          GitConfig(
            repoUrl: 'https://github.com/you/logs',
            username: 'you',
            token: 't',
          ),
        );
        try {
          // At the 1 Mbit/s allowed for, the file alone takes 64 seconds.
          final part = Uint8List(8 * 1024 * 1024);
          outcome = await provider.uploadFile(part, 'a.json');
        } catch (error) {
          outcome = error;
        }
      }());
      async.elapse(_SlowClient.takes + const Duration(seconds: 1));
      expect(outcome, isA<UploadResult>());
      provider.dispose();
    });
  });

  test('settings changed while the client is made are the ones used', () async {
    GitConfig on(String repository) => GitConfig(
      repoUrl: 'https://github.com/you/$repository',
      username: 'you',
      token: 't',
    );
    final store = GitCredentialsStore(storage: InMemoryKeychain());
    await store.save(on('old'));
    final built = <String>[];
    final provider = GitStorageProvider(
      store: store,
      clientFactory: (config, _) {
        built.add(config.repoUrl);
        return _SlowClient();
      },
    );
    addTearDown(provider.dispose);
    await provider.loadConfig();
    await store.save(on('new'));
    final folder = provider.getOrCreateSyncFolder();
    provider.forgetCachedConfig();
    await folder;
    expect(built, [on('new').repoUrl]);
  });

  group('in a browser', () {
    late GitBareRepo repo;
    setUp(() async => repo = await GitBareRepo.create());
    tearDown(applyGlobalTestDefaults);

    Future<(GitStorageProvider, GitConfig)> onGitHub(FakeGitHubServer server) =>
        _provider(
          'https://github.com/you/logs.git',
          (remote) => GitHubApi(remote, client: server.client),
        );
    Future<(GitStorageProvider, GitConfig)> onGitea(FakeGiteaServer server) =>
        _provider(
          'https://codeberg.org/you/logs.git',
          (remote) => GiteaApi(remote, client: server.client),
        );

    test('a file is uploaded, listed, read back and deleted', () async {
      final (provider, _) = await onGitHub(FakeGitHubServer(repo));
      final folder = await provider.getOrCreateSyncFolder();
      await provider.uploadFile(_bytes('one'), 'a.json', folderId: folder);
      expect((await provider.listFiles()).single.id, file);
      expect(utf8.decode(await provider.downloadFile(file)), 'one');
      await provider.deleteFile(file);
      await provider.flush();
      expect(await provider.listFiles(), isEmpty);
    });

    test('a history only an installed app can reset is reported until it '
        'was', () async {
      final git = await startGitTestServer();
      final served = GitBareRepo(await git.createBareRepo('sync'));
      final (provider, config) = await onGitea(FakeGiteaServer(served));
      final records = GitStorageProvider.resetRecords;
      bool pending() => records.statusFor(gitNaturalKey(config)).removalPending;
      await provider.uploadFile(_bytes('x' * 2000), 'a.json');
      await provider.listFiles();
      expect(pending(), isFalse);

      await provider.deleteFile(file);
      await provider.resetHistoryNow();
      expect(pending(), isTrue);

      // An installed app that syncs the branch next resets it.
      final app = gitTestSession(git.repoUrl('sync'));
      await app.open();
      expect(await app.resetHistoryIfDue(force: true), isTrue);
      await provider.listFiles();
      expect(pending(), isFalse);
    });

    test('a host that resets history itself never reports one', () async {
      final (provider, config) = await onGitHub(FakeGitHubServer(repo));
      await provider.uploadFile(_bytes('x' * 2000), 'a.json');
      await provider.deleteFile(file);
      await provider.resetHistoryNow();
      final status = GitStorageProvider.resetRecords.statusFor(
        gitNaturalKey(config),
      );
      expect(status.removalPending, isFalse);
      expect(status.lastResetAt, isNotNull);
    });
  }, skip: skipUnlessGit());

  group('view only (issue #4165)', () {
    late GitBareRepo repo;
    late FakeGitLabServer server;
    setUp(() async {
      repo = await GitBareRepo.create();
      // A token that may only read, on a public project: neither matters to
      // a browser that commits nothing.
      server = FakeGitLabServer(repo, accessLevel: 20)..public = true;
      ViewOnlyMode.instance.debugActive = true;
    });
    tearDown(applyGlobalTestDefaults);

    Future<(GitStorageProvider, GitConfig)> viewing() => _provider(
      'https://gitlab.com/group/sub/logs.git',
      (remote) => GitLabApi(remote, client: server.client),
    );
    void expectOnlyReads() =>
        expect({for (final r in server.requests) r.method}, {'GET'});

    test('an empty repository reads as a store without a logbook, and gets '
        'no branch', () async {
      final (provider, config) = await viewing();
      final report = await provider.testConnection(config);
      expect(report.branchExists, isFalse);
      expect(report.willBecomeDefault, isFalse);
      await provider.authenticate();
      await provider.getOrCreateSyncFolder();
      expect(await provider.listFiles(), isEmpty);
      expect(await provider.fileExists(file), isFalse);
      await expectLater(
        provider.downloadFile(file),
        failsWithGitCode(GitErrorCode.notFound),
      );
      expectOnlyReads();
      expect(await repo.isEmpty(), isTrue);
    });

    test('a logbook is read, and a branch made later is found', () async {
      final (provider, config) = await viewing();
      expect(await provider.listFiles(), isEmpty);

      ViewOnlyMode.instance.debugActive = false;
      final peer = FakeGitLabServer(repo);
      final (writer, _) = await _provider(
        'https://gitlab.com/group/sub/logs.git',
        (remote) => GitLabApi(remote, client: peer.client),
      );
      await writer.uploadFile(_bytes('one'), 'a.json');
      ViewOnlyMode.instance.debugActive = true;

      expect((await provider.testConnection(config)).branchExists, isTrue);
      expect((await provider.listFiles()).single.id, file);
      expect(utf8.decode(await provider.downloadFile(file)), 'one');
      expectOnlyReads();
    });

    test('every write is refused', () async {
      final (provider, _) = await viewing();
      final refused = throwsA(isA<StoreIsReadOnly>());
      await expectLater(provider.uploadFile(_bytes('x'), 'a.json'), refused);
      await expectLater(provider.deleteFile(file), refused);
      await expectLater(provider.resetHistoryNow(), refused);
      expect(server.requests, isEmpty);
    });
  }, skip: skipUnlessGit());
}
