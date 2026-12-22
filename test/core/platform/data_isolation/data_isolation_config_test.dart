import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';

/// An absolute base that is valid on the platform running the test.
final String _base = p.join(p.rootPrefix(p.current), 'data');

void main() {
  final devRoot = p.join(_base, 'submersion-dev');
  final chosen = p.join(_base, 'chosen');

  Future<String?> root({
    Map<String, String> env = const {},
    String define = '',
    String liveDataDefine = '',
    bool release = false,
    bool desktop = true,
  }) async => (await resolveDataIsolation(
    environment: env,
    define: define,
    liveDataDefine: liveDataDefine,
    releaseMode: release,
    desktop: desktop,
    devDefaultRoot: () async => devRoot,
  ))?.root;

  group('resolveDataIsolation', () {
    test('environment wins over define and live data', () async {
      expect(
        await root(
          env: {kDataDirVariable: chosen, kLiveDataVariable: '1'},
          define: p.join(_base, 'define'),
        ),
        chosen,
      );
    });

    test('a release build ignores the folder and uses the normal '
        'locations', () async {
      expect(
        await root(env: {kDataDirVariable: chosen}, release: true),
        isNull,
      );
      expect(await root(define: chosen, release: true), isNull);
    });

    test('define applies when the environment is blank', () async {
      expect(
        await root(
          env: {kDataDirVariable: ' '},
          define: chosen,
          desktop: false,
        ),
        chosen,
      );
    });

    test('dev desktop build defaults to the dev folder', () async {
      expect(await root(), devRoot);
    });

    test('release, mobile and live-data runs use normal locations', () async {
      expect(await root(release: true), isNull);
      expect(await root(desktop: false), isNull);
      expect(await root(env: {kLiveDataVariable: 'true'}), isNull);
      expect(await root(liveDataDefine: '1'), isNull);
    });

    test('live data set to anything but an explicit yes keeps the dev '
        'folder', () async {
      for (final v in ['0', 'false', 'FALSE', '', ' ', 'no', 'off', 'nope']) {
        expect(await root(env: {kLiveDataVariable: v}), devRoot, reason: v);
      }
      for (final v in ['1', 'true', 'YES', 'on']) {
        expect(await root(env: {kLiveDataVariable: v}), isNull, reason: v);
      }
    });

    test('a leading ~ in the folder is the home folder', () async {
      final home = p.join(_base, 'home');
      expect(
        await root(env: {'HOME': home}, define: '~/dev-data'),
        p.join(home, 'dev-data'),
      );
    });

    test('a dev desktop build with no dev folder fails closed', () {
      // Falling back to the normal locations here would put the dev build
      // on the release app's data, which is what isolation is for.
      expect(
        () => resolveDataIsolation(
          environment: const {},
          releaseMode: false,
          desktop: true,
          devDefaultRoot: () async => null,
        ),
        throwsA(isA<DataIsolationException>()),
      );
    });

    test('a failing folder lookup fails closed and says why', () {
      expect(
        resolveDataIsolation(
          environment: const {},
          releaseMode: false,
          desktop: true,
          devDefaultRoot: () => throw StateError('no support path'),
        ),
        throwsA(
          isA<DataIsolationException>().having(
            (e) => e.message,
            'message',
            contains('no support path'),
          ),
        ),
      );
    });

    test('the folder lookup only runs when the default is needed', () async {
      for (final (env, release, expected) in [
        (const <String, String>{}, true, null),
        (const {kLiveDataVariable: '1'}, false, null),
        ({kDataDirVariable: chosen}, false, chosen),
      ]) {
        final isolation = await resolveDataIsolation(
          environment: env,
          releaseMode: release,
          desktop: true,
          devDefaultRoot: () => throw StateError('not needed'),
        );
        expect(isolation?.root, expected);
      }
    });
  });

  group('releaseIgnoresDataDir', () {
    test('is true only for a release build that was given a folder', () {
      expect(
        releaseIgnoresDataDir(
          environment: {kDataDirVariable: chosen},
          releaseMode: true,
        ),
        isTrue,
      );
      expect(
        releaseIgnoresDataDir(
          environment: const {},
          define: chosen,
          releaseMode: true,
        ),
        isTrue,
      );
      expect(
        releaseIgnoresDataDir(
          environment: {kDataDirVariable: chosen},
          releaseMode: false,
        ),
        isFalse,
      );
      expect(
        releaseIgnoresDataDir(
          environment: {kDataDirVariable: ' '},
          releaseMode: true,
        ),
        isFalse,
      );
    });
  });

  test('secure keys are apart per folder and the same from run to run', () {
    final a = DataIsolation(p.join(_base, 'a')).secureKeyPrefix;
    expect(a, startsWith(kIsolatedSecureKeyPrefix));
    expect(DataIsolation(p.join(_base, 'x', '..', 'a')).secureKeyPrefix, a);
    expect(
      DataIsolation(p.join(_base, 'b')).secureKeyPrefix,
      isNot(startsWith(a)),
    );
  });

  test('one Windows folder has one set of keys, whatever its case', () {
    final paths = p.Context(style: p.Style.windows, current: r'C:\');
    final prefix = secureKeyPrefixFor(r'C:\Dev\Branch', paths: paths);
    expect(secureKeyPrefixFor(r'c:\dev\branch', paths: paths), prefix);
    expect(secureKeyPrefixFor(r'C:\dev\other', paths: paths), isNot(prefix));
  });

  test('a report starts with no notes', () {
    expect(DataIsolationReport(DataIsolation(chosen)).notes, isEmpty);
  });

  test('every location is a separate folder under the root', () {
    final isolation = DataIsolation(chosen);
    final paths = [
      isolation.supportPath,
      isolation.documentsPath,
      isolation.tempPath,
      isolation.cachePath,
      isolation.libraryPath,
      isolation.sharedPreferencesPath,
    ];
    expect(paths.every((path) => p.isWithin(chosen, path)), isTrue);
    expect(paths.toSet(), hasLength(paths.length));
  });

  test('activeDataIsolation holds what startup set', () {
    final previous = activeDataIsolation;
    addTearDown(() => setActiveDataIsolation(previous));
    final isolation = DataIsolation(chosen);
    setActiveDataIsolation(isolation);
    expect(activeDataIsolation, same(isolation));
  });

  test('a relative root becomes absolute', () {
    expect(p.isAbsolute(DataIsolation('dev-data').root), isTrue);
  });

  test('dev default is a -dev sibling, never inside the release folder', () {
    final release = p.join(_base, 'Submersion', 'submersion');
    final dev = devDefaultDataRoot('$release${p.separator}');
    expect(dev, p.join(_base, 'Submersion', 'submersion-dev'));
    expect(p.isWithin(release, dev), isFalse);
  });

  group('switch values', () {
    test('isOff is only blank, 0, false, no or off', () {
      for (final v in ['', ' ', '0', 'false', 'No', 'OFF']) {
        expect(isOff(v), isTrue, reason: v);
      }
      for (final v in ['1', 'yes', '/data/submersion.db']) {
        expect(isOff(v), isFalse, reason: v);
      }
    });

    test('expandHome', () {
      final home = p.join(_base, 'home');
      final env = {'HOME': home};
      expect(expandHome('~', env), home);
      expect(expandHome('~/a/b.db', env), p.join(home, 'a/b.db'));
      expect(expandHome(r'~\a', {'USERPROFILE': home}), p.join(home, 'a'));
      expect(expandHome('~other/a', env), '~other/a');
      expect(expandHome('/abs/~/a', env), '/abs/~/a');
      expect(expandHome('~/a', const {}), '~/a');
    });

    test('expandHome means the real home folder in a macOS sandbox', () {
      const container = '/Users/me/Library/Containers/app.submersion/Data';
      const sandboxed = {
        'HOME': container,
        kSandboxContainerVariable: 'app.submersion',
      };
      expect(expandHome('~', sandboxed), '/Users/me');
      expect(
        expandHome(
          '~/Library/Containers/app.submersion/Data/tmp/my-branch',
          sandboxed,
        ),
        p.join(
          '/Users/me',
          'Library/Containers/app.submersion/Data/tmp/my-branch',
        ),
      );
      // Not a container after all, so the folder is taken as it is.
      expect(
        expandHome('~', const {
          'HOME': '/Users/me',
          kSandboxContainerVariable: 'app.submersion',
        }),
        '/Users/me',
      );
    });
  });
}
