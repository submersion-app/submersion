import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_client.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_files.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';

import 'git_bare_repo.dart';
import 'git_cli.dart';
import 'git_test_session.dart';

/// A new, empty repository and a way to open clients on it.
typedef GitSuiteRepo = ({
  GitBareRepo repo,
  GitBranchClient Function({String branch}) newClient,
});

/// What `GitStorageProvider` relies on, checked the same way for every
/// [GitBranchClient].
void runGitBranchClientSuite(
  String name,
  Future<GitSuiteRepo> Function() setUpRepo,
) {
  const path = 'Submersion Sync/a file.json';
  final skip = skipUnlessGit();

  Future<void> put(GitBranchClient client, String path, String text) => client
      .commit(GitChange(puts: {path: gitText(text)}), messagePrefix: 'Sync');

  group(name, () {
    test('the first device creates the branch, the second adopts it', () async {
      final (:repo, :newClient) = await setUpRepo();
      final first = newClient();
      expect(await first.inspect(), (exists: false, willBecomeDefault: true));
      final created = await first.open();
      final commits = await repo.commitCount(gitTestBranch);
      final adopted = await newClient().open();
      expect(adopted.tip, created.tip);
      expect(adopted.index.entries, isEmpty);
      expect(await repo.commitCount(gitTestBranch), commits);
      expect(
        (await repo.files(created.tip.hex)).map((f) => f.path),
        unorderedEquals([kGitReadmePath, kGitMetaPath, kGitIndexPath]),
      );
    });

    test('a file is written, read by a peer, replaced and deleted', () async {
      final (:newClient, repo: _) = await setUpRepo();
      final a = newClient();
      await a.open();
      await put(a, path, 'one');
      final b = newClient();
      final seen = await b.open();
      expect(utf8.decode(await b.readFile(path)), 'one');
      expect(seen.index.entries[path]!.size, 3);

      await put(b, path, 'two!');
      await a.refresh();
      expect(utf8.decode(await a.readFile(path)), 'two!');

      await a.commit(GitChange(deletes: {path: null}), messagePrefix: 'Sync');
      expect((await b.refresh()).index.entries, isEmpty);
      await expectLater(
        b.readFile(path),
        throwsA(
          isA<GitException>().having(
            (e) => e.code,
            'code',
            GitErrorCode.notFound,
          ),
        ),
      );
    });

    test('a branch with other content is refused and left alone', () async {
      final (:repo, :newClient) = await setUpRepo();
      final before = await repo.commitFiles('main', {
        'notes.txt': utf8.encode('mine'),
      });
      final refused = throwsA(
        isA<GitException>().having(
          (e) => e.code,
          'code',
          GitErrorCode.branchHasOtherContent,
        ),
      );
      await expectLater(newClient(branch: 'main').open(), refused);
      await expectLater(newClient(branch: 'main').inspect(), refused);
      expect(await repo.tip('main'), before);
    });

    test('two devices committing at once keep both files', () async {
      final (:newClient, repo: _) = await setUpRepo();
      final a = newClient();
      await a.open();
      final b = newClient();
      await b.open();
      await put(a, 'Submersion Sync/a.json', 'a');
      await put(b, 'Submersion Sync/b.json', 'b');
      expect((await newClient().open()).index.entries.keys, {
        'Submersion Sync/a.json',
        'Submersion Sync/b.json',
      });
    });

    test('a delete is dropped when a peer rewrote the file', () async {
      final (:newClient, repo: _) = await setUpRepo();
      final a = newClient();
      await a.open();
      await put(a, path, 'old');
      final b = newClient();
      final seen = (await b.open()).index.entries[path]!.blobId;
      await put(a, path, 'new');
      await b.commit(GitChange(deletes: {path: seen}), messagePrefix: 'Sync');
      final fresh = newClient();
      await fresh.open();
      expect(utf8.decode(await fresh.readFile(path)), 'new');
    });

    test('a file the index does not name is still listed and read', () async {
      final (:repo, :newClient) = await setUpRepo();
      final a = newClient();
      await a.open();
      const stray = 'Submersion Sync/stray.json';
      await repo.commitFiles(gitTestBranch, {stray: utf8.encode('stray')});
      expect((await a.refresh()).index.entries.keys, {stray});
      expect(utf8.decode(await a.readFile(stray)), 'stray');
    });
  }, skip: skip);
}
