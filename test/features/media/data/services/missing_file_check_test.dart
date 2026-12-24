import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/media/data/services/local_failure.dart';
import 'package:submersion/features/media/data/services/missing_file_check.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';

/// A pretend share: the folders that are there, the ones that fail with an
/// error of their own, and what the root holds.
class _Share {
  final Set<String> folders = {};
  final Map<String, int> failing = {};
  final Set<String> notEmpty = {};
  final List<String> lookedUp = [];
  final List<String> listed = [];
  bool online = true;

  late final MissingFileCheck check = MissingFileCheck(
    volumeOnline: (_) async => online,
    lookUpFolder: (dir) async {
      lookedUp.add(dir);
      final code = failing[dir] ?? (folders.contains(dir) ? null : 2);
      if (code != null) {
        throw FileSystemException('realpath', dir, OSError('', code));
      }
    },
    hasEntries: (dir) async {
      listed.add(dir);
      return notEmpty.contains(dir);
    },
    isWindows: false,
  );

  Future<UnavailableKind> confirm(
    String path, {
    String? root = '/mnt/nas',
    bool? rootMounted,
    LocalFailure? again = LocalFailure.noSuchFile,
  }) => check.confirm(
    path,
    root: root,
    rootMounted: rootMounted,
    again: () async => again,
  );
}

void main() {
  const file = '/mnt/nas/trips/2026/reef.jpg';
  late _Share share;

  setUp(() => share = _Share());

  test('a file on the system volume needs no further look', () async {
    expect(
      await share.confirm('/home/a/reef.jpg', root: null),
      UnavailableKind.notFound,
    );
    expect(share.lookedUp, isEmpty);
  });

  test('is missing when its own folder answers', () async {
    share.folders.add('/mnt/nas/trips/2026');

    expect(await share.confirm(file), UnavailableKind.notFound);
    expect(share.lookedUp, ['/mnt/nas/trips/2026']);
  });

  test('is missing when its folder went too and the one above '
      'answers', () async {
    share.folders.add('/mnt/nas/trips');

    expect(await share.confirm(file), UnavailableKind.notFound);
  });

  test('is not missing when a folder answers with an error of its own, and '
      'nothing above that is asked', () async {
    share.failing['/mnt/nas/trips/2026'] = 60;
    share.folders.addAll(['/mnt/nas/trips', '/mnt/nas']);

    expect(await share.confirm(file), UnavailableKind.networkError);
    expect(share.lookedUp, ['/mnt/nas/trips/2026']);
  });

  group('when only the root of the volume is left', () {
    setUp(() => share.folders.add('/mnt/nas'));

    // An unmounted share leaves its mount folder behind, empty.
    test('an empty one proves nothing', () async {
      expect(await share.confirm(file), UnavailableKind.networkError);
    });

    test('one with something in it answers', () async {
      share.notEmpty.add('/mnt/nas');

      expect(await share.confirm(file), UnavailableKind.notFound);
    });

    // The macOS sandbox lets a folder be looked up and not listed.
    test('one the system says is mounted answers without being '
        'listed', () async {
      expect(
        await share.confirm('/mnt/nas/reef.jpg', rootMounted: true),
        UnavailableKind.notFound,
      );
      expect(share.listed, isEmpty);
    });

    test('one the system says is not mounted does not answer', () async {
      share.notEmpty.add('/mnt/nas');

      expect(
        await share.confirm(file, rootMounted: false),
        UnavailableKind.volumeOffline,
      );
    });
  });

  test('is not missing when even the root is gone', () async {
    expect(await share.confirm(file), UnavailableKind.networkError);
  });

  test('is offline when the volume is', () async {
    share.folders.add('/mnt/nas/trips/2026');
    share.online = false;

    expect(await share.confirm(file), UnavailableKind.volumeOffline);
  });

  group('is not missing when the second try', () {
    setUp(() => share.folders.add('/mnt/nas/trips/2026'));

    test('opens it', () async {
      expect(
        await share.confirm(file, again: null),
        UnavailableKind.networkError,
      );
    });

    test('fails another way', () async {
      expect(
        await share.confirm(file, again: LocalFailure.other),
        UnavailableKind.networkError,
      );
      expect(
        await share.confirm(file, again: LocalFailure.denied),
        UnavailableKind.networkError,
      );
    });
  });

  test('a volume probe that throws is not evidence', () async {
    final check = MissingFileCheck(
      volumeOnline: (_) async => throw const FileSystemException('stat'),
      lookUpFolder: (_) async {},
      isWindows: false,
    );

    expect(
      await check.confirm(
        file,
        root: '/mnt/nas',
        again: () async => LocalFailure.noSuchFile,
      ),
      UnavailableKind.networkError,
    );
  });

  test('a deleted folder of photos is looked up once, not once per '
      'photo', () async {
    share.folders.add('/mnt/nas/trips');

    final kinds = await Future.wait([
      for (var i = 0; i < 60; i++) share.confirm('/mnt/nas/trips/2026/$i.jpg'),
    ]);

    expect(kinds, everyElement(UnavailableKind.notFound));
    expect(share.lookedUp, ['/mnt/nas/trips/2026', '/mnt/nas/trips']);
  });

  // The drive may have been taken out since the folder last answered.
  test('a folder that has answered is asked again for the next file', () async {
    share.folders.add('/mnt/nas/trips/2026');
    expect(await share.confirm(file), UnavailableKind.notFound);

    share.failing['/mnt/nas/trips/2026'] = 57;
    expect(await share.confirm(file), UnavailableKind.networkError);
  });

  test('a mount folder that has answered is asked again, too', () async {
    share.folders.add('/mnt/nas');
    share.notEmpty.add('/mnt/nas');
    expect(await share.confirm(file), UnavailableKind.notFound);

    share.notEmpty.clear();
    expect(await share.confirm(file), UnavailableKind.networkError);
  });

  test('walks a Windows share up to its root', () async {
    final lookedUp = <String>[];
    final check = MissingFileCheck(
      volumeOnline: (_) async => true,
      lookUpFolder: (dir) async {
        lookedUp.add(dir);
        if (dir.contains('trips')) {
          throw FileSystemException('realpath', dir, const OSError('', 3));
        }
      },
      hasEntries: (_) async => true,
      isWindows: true,
    );

    expect(
      await check.confirm(
        r'\\nas\photos\trips\reef.jpg',
        root: r'\\nas\photos',
        again: () async => LocalFailure.noSuchFile,
      ),
      UnavailableKind.notFound,
    );
    expect(lookedUp.length, 2);
  });

  group('on the real file system', () {
    late Directory dir;
    setUp(
      () async =>
          dir = await Directory.systemTemp.createTemp('missing_file_check'),
    );
    tearDown(() => dir.delete(recursive: true));

    test('finds the folder above a deleted one, and knows an empty root '
        'from a full one', () async {
      Future<UnavailableKind> confirm() =>
          MissingFileCheck(volumeOnline: (_) async => true).confirm(
            File.fromUri(dir.uri.resolve('gone/reef.jpg')).path,
            root: dir.path,
            again: () async => LocalFailure.noSuchFile,
          );

      expect(await confirm(), UnavailableKind.networkError);
      File.fromUri(dir.uri.resolve('other.jpg')).writeAsStringSync('x');
      expect(await confirm(), UnavailableKind.notFound);
    });

    test('a root that cannot be listed proves nothing', () async {
      final root = Directory.fromUri(dir.uri.resolve('unlisted')).path;
      final check = MissingFileCheck(
        volumeOnline: (_) async => true,
        lookUpFolder: (_) async {},
      );

      expect(
        await check.confirm(
          p.join(root, 'reef.jpg'),
          root: root,
          again: () async => LocalFailure.noSuchFile,
        ),
        UnavailableKind.networkError,
      );
    });
  });
}
