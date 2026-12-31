import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_files.dart';
import 'package:submersion/core/services/cloud_storage/git/git_commit_plan.dart';
import 'package:submersion/core/services/cloud_storage/git/git_index_reconcile.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';
import 'package:submersion/core/services/cloud_storage/git/git_objects.dart';

GitObjectId _id(String text) =>
    hashGitObject(GitObjectType.blob, Uint8List.fromList(utf8.encode(text)));

GitIndexEntry _entry(String text, {int? size = 10}) =>
    GitIndexEntry(blobId: _id(text), size: size, modifiedMs: 1);

void main() {
  final index = GitIndex({'s/a': _entry('a'), 's/b': _entry('b', size: 20)});

  GitCommitPlan? plan({
    Map<String, GitPutInfo> puts = const {},
    Map<String, GitObjectId?> deletes = const {},
  }) => planGitCommit(
    index: index,
    meta: const GitBranchMeta(deletedBytesSinceReset: 1000),
    bookkeepingBytes: 7,
    puts: puts,
    deletes: deletes,
    nowMs: 99,
  );

  test('a put the branch already holds, and no deletes, is no commit', () {
    expect(plan(puts: {'s/a': (id: _id('a'), size: 10)}), isNull);
  });

  test('a delete of a file a peer has rewritten since is dropped', () {
    expect(plan(deletes: {'s/a': _id('older')}), isNull);
    expect(plan(deletes: {'s/a': _id('a')})!.deletes, {'s/a'});
  });

  test('a delete that never saw the file removes whatever is there', () {
    expect(plan(deletes: {'s/a': null, 's/gone': null})!.deletes, {'s/a'});
  });

  test('a path both written and deleted is written', () {
    final p = plan(
      puts: {'s/a': (id: _id('new'), size: 3)},
      deletes: {'s/a': null},
    )!;
    expect(p.puts, {'s/a'});
    expect(p.deletes, isEmpty);
    expect(p.index.entries['s/a']!.blobId, _id('new'));
    expect(p.index.entries['s/a']!.size, 3);
    expect(p.index.entries['s/a']!.modifiedMs, 99);
  });

  test('replaced, deleted and bookkeeping bytes all count as deleted', () {
    final p = plan(
      puts: {'s/a': (id: _id('new'), size: 3)},
      deletes: {'s/b': null},
    )!;
    expect(p.meta.deletedBytesSinceReset, 1000 + 10 + 20 + 7);
  });

  test('a change has landed only when every part of it shows', () {
    final puts = {'s/a': (id: _id('a'), size: 10)};
    expect(gitChangeLanded(index, puts, {'s/gone'}), isTrue);
    expect(gitChangeLanded(index, puts, {'s/b'}), isFalse);
    expect(
      gitChangeLanded(index, {'s/a': (id: _id('new'), size: 3)}, const {}),
      isFalse,
    );
  });

  test('a listed file the index misses takes the size the listing gives', () {
    final repaired = reconcileGitIndexEntries(
      [
        (path: 's/a', id: _id('a'), mode: kGitModeFile, size: 999),
        (path: 's/new', id: _id('new'), mode: kGitModeFile, size: 5),
        (path: 's/link', id: _id('l'), mode: 0xA000, size: 5),
        (
          path: '.submersion/index.json',
          id: _id('i'),
          mode: kGitModeFile,
          size: 5,
        ),
        (path: 'README.md', id: _id('r'), mode: kGitModeFile, size: 5),
      ],
      index,
      tipMs: 42,
    );
    expect(repaired.entries.keys, {'s/a', 's/new'});
    expect(repaired.entries['s/a']!.size, 10);
    expect(repaired.entries['s/new']!.size, 5);
    expect(repaired.entries['s/new']!.modifiedMs, 42);
  });
}
