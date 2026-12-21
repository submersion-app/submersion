import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';

/// An absolute base that is valid on the platform running the test.
final String _base = p.join(p.rootPrefix(p.current), 'data');

void main() {
  final devRoot = p.join(_base, 'submersion-dev');
  final chosen = p.join(_base, 'chosen');

  String? root({
    Map<String, String> env = const {},
    String define = '',
    String liveDataDefine = '',
    bool release = false,
    bool desktop = true,
  }) => resolveDataIsolation(
    environment: env,
    define: define,
    liveDataDefine: liveDataDefine,
    releaseMode: release,
    desktop: desktop,
    devDefaultRoot: devRoot,
  )?.root;

  group('resolveDataIsolation', () {
    test('environment wins over define and live data', () {
      expect(
        root(
          env: {kDataDirVariable: chosen, kLiveDataVariable: '1'},
          define: p.join(_base, 'define'),
          release: true,
        ),
        chosen,
      );
    });

    test('define applies when the environment is blank', () {
      expect(
        root(env: {kDataDirVariable: ' '}, define: chosen, desktop: false),
        chosen,
      );
    });

    test('dev desktop build defaults to the dev folder', () {
      expect(root(), devRoot);
    });

    test('release, mobile and live-data runs use normal locations', () {
      expect(root(release: true), isNull);
      expect(root(desktop: false), isNull);
      expect(root(env: {kLiveDataVariable: 'true'}), isNull);
      expect(root(liveDataDefine: '1'), isNull);
    });

    test('live data set to 0, false or blank keeps the dev folder', () {
      for (final v in ['0', 'false', 'FALSE', '', ' ']) {
        expect(root(env: {kLiveDataVariable: v}), devRoot, reason: v);
      }
    });

    test('a dev desktop build with no dev folder fails closed', () {
      // Falling back to the normal locations here would put the dev build
      // on the release app's data, which is what isolation is for.
      expect(
        () => resolveDataIsolation(
          environment: const {},
          releaseMode: false,
          desktop: true,
          devDefaultRoot: null,
        ),
        throwsA(isA<DataIsolationException>()),
      );
    });

    test('a release or live-data run needs no dev folder', () {
      for (final (env, release) in [
        (const <String, String>{}, true),
        (const {kLiveDataVariable: '1'}, false),
      ]) {
        expect(
          resolveDataIsolation(
            environment: env,
            releaseMode: release,
            desktop: true,
            devDefaultRoot: null,
          ),
          isNull,
        );
      }
    });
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
}
