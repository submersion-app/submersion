import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';

/// An absolute base that is valid on the platform running the test.
final String _base = p.join(p.rootPrefix(p.current), 'data');

void main() {
  final devRoot = p.join(_base, 'Submersion', 'submersion-dev');
  final chosen = p.join(_base, 'dev-data');

  DataIsolation? resolve({
    Map<String, String> environment = const {},
    String define = '',
    String liveDataDefine = '',
    bool releaseMode = false,
    bool desktop = true,
    String? devDefaultRoot,
  }) => resolveDataIsolation(
    environment: environment,
    define: define,
    liveDataDefine: liveDataDefine,
    releaseMode: releaseMode,
    desktop: desktop,
    devDefaultRoot: devDefaultRoot ?? devRoot,
  );

  group('resolveDataIsolation', () {
    test('the environment variable wins over everything else', () {
      final isolation = resolve(
        environment: {kDataDirVariable: chosen, kLiveDataVariable: '1'},
        define: p.join(_base, 'from-define'),
        releaseMode: true,
      );
      expect(isolation?.root, p.normalize(chosen));
      expect(isolation?.source, DataIsolationSource.environment);
    });

    test('the dart-define applies when the environment has no value', () {
      final isolation = resolve(
        environment: {kDataDirVariable: '   '},
        define: chosen,
        releaseMode: true,
        desktop: false,
      );
      expect(isolation?.root, p.normalize(chosen));
      expect(isolation?.source, DataIsolationSource.define);
    });

    test('an explicit folder works on a release build and on mobile', () {
      expect(
        resolve(
          environment: {kDataDirVariable: chosen},
          releaseMode: true,
          desktop: false,
        )?.root,
        p.normalize(chosen),
      );
    });

    test('a debug or profile desktop build defaults to the dev folder', () {
      final isolation = resolve();
      expect(isolation?.root, p.normalize(devRoot));
      expect(isolation?.source, DataIsolationSource.devBuildDefault);
    });

    test('a release build with no override uses the live data', () {
      expect(resolve(releaseMode: true), isNull);
    });

    test('a mobile dev build with no override uses the live data', () {
      expect(resolve(desktop: false), isNull);
    });

    test('a dev build with no release folder to derive from stays live', () {
      expect(
        resolveDataIsolation(
          environment: const {},
          define: '',
          liveDataDefine: '',
          releaseMode: false,
          desktop: true,
          devDefaultRoot: null,
        ),
        isNull,
      );
    });

    test('SUBMERSION_LIVE_DATA opts a dev build back in to live data', () {
      expect(resolve(environment: {kLiveDataVariable: '1'}), isNull);
      expect(resolve(environment: {kLiveDataVariable: 'true'}), isNull);
      expect(resolve(liveDataDefine: 'yes'), isNull);
    });

    test('SUBMERSION_LIVE_DATA set to 0, false or empty keeps the dev '
        'folder', () {
      for (final value in ['0', 'false', 'FALSE', '', ' ']) {
        expect(
          resolve(environment: {kLiveDataVariable: value})?.source,
          DataIsolationSource.devBuildDefault,
          reason: 'value "$value"',
        );
      }
    });
  });

  group('DataIsolation paths', () {
    final isolation = DataIsolation(
      root: chosen,
      source: DataIsolationSource.environment,
    );

    test('every location sits under the root, each in its own folder', () {
      final paths = [
        isolation.supportPath,
        isolation.documentsPath,
        isolation.tempPath,
        isolation.cachePath,
        isolation.libraryPath,
        isolation.sharedPreferencesPath,
      ];
      for (final path in paths) {
        expect(p.isWithin(isolation.root, path), isTrue, reason: path);
      }
      expect(paths.toSet(), hasLength(paths.length));
    });

    test('a relative root is made absolute and normalised', () {
      final relative = DataIsolation(
        root: p.join('a', '..', 'dev-data'),
        source: DataIsolationSource.environment,
      );
      expect(p.isAbsolute(relative.root), isTrue);
      expect(p.basename(relative.root), 'dev-data');
    });

    test('the secure-storage prefix is stable and differs per root', () {
      final same = DataIsolation(
        root: chosen,
        source: DataIsolationSource.define,
      );
      final other = DataIsolation(
        root: p.join(_base, 'other-dev-data'),
        source: DataIsolationSource.environment,
      );
      expect(isolation.secureKeyPrefix, same.secureKeyPrefix);
      expect(isolation.secureKeyPrefix, isNot(other.secureKeyPrefix));
      expect(
        isolation.secureKeyPrefix,
        matches(RegExp(r'^submersion-data-dir\.[0-9a-f]{8}\.$')),
      );
    });
  });

  group('devDefaultDataRoot', () {
    test('is a -dev sibling of the release support folder', () {
      final release = p.join(_base, 'Submersion', 'submersion');
      final dev = devDefaultDataRoot(release);
      expect(dev, p.join(_base, 'Submersion', 'submersion-dev'));
      expect(p.isWithin(release, dev), isFalse);
      expect(p.equals(release, dev), isFalse);
    });

    test('ignores a trailing separator', () {
      final release = p.join(_base, 'app.support');
      expect(
        devDefaultDataRoot('$release${p.separator}'),
        p.join(_base, 'app.support-dev'),
      );
    });
  });
}
