import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/data_isolation/path_lookup.dart';
import 'package:submersion/core/services/same_folder_probe.dart';

import '../../../helpers/silent_files.dart';

void main() {
  late Directory temp;
  late String here;
  late String share;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('path_lookup_');
    here = p.join(temp.path, 'here');
    share = p.join(temp.path, 'share');
    Directory(here).createSync();
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Future<FolderIdentity> compare(String path, String other) => withSilentFiles(
    (path) => path == share || p.isWithin(share, path),
    () => PathLookup(
      timeout: const Duration(milliseconds: 100),
    ).compare(path, other),
  );

  test('tells one folder under two names from another folder', () async {
    final link = p.join(temp.path, 'link');
    Link(link).createSync(here);
    final other = p.join(temp.path, 'other');
    Directory(other).createSync();

    expect(await compare(link, here), FolderIdentity.same);
    expect(await compare(other, here), FolderIdentity.different);
    expect(
      await compare(p.join(temp.path, 'missing'), here),
      FolderIdentity.different,
    );
  });

  test('a share that does not answer is unknown, or another place than one '
      'that does', () async {
    expect(await compare(share, here), FolderIdentity.unknown);
    expect(await compare(here, share), FolderIdentity.different);
    // The same name needs no answer.
    expect(await compare(share, share), FolderIdentity.same);
  });

  test('many comparisons with one silent share wait for it once', () async {
    final watch = Stopwatch()..start();
    await withSilentFiles((path) => p.isWithin(share, path), () async {
      final lookup = PathLookup(timeout: const Duration(milliseconds: 300));
      await Future.wait([
        for (var i = 0; i < 20; i++)
          lookup.compare(here, p.join(share, 'folder$i')),
      ]);
    });
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
  });
}
