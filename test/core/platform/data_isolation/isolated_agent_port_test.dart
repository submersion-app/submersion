import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/data_isolation/isolated_agent_port.dart';
import 'package:submersion/features/agent_access/domain/agent_access_settings.dart';

const _key = 'flutter.agent_access_port';

Future<Object?> _storedPort(InMemorySharedPreferencesStore prefs) async =>
    (await prefs.getAllWithParameters(
      GetAllParameters(filter: PreferencesFilter(prefix: _key)),
    ))[_key];

/// Keeps nothing, as a store whose folder cannot be written.
class _UnwritableStore extends InMemorySharedPreferencesStore {
  _UnwritableStore() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

void main() {
  final root = p.join(p.rootPrefix(p.current), 'data', 'submersion-dev');

  group('isolatedAgentPortCandidates', () {
    test('a folder always tries the same ports', () {
      expect(
        isolatedAgentPortCandidates(root),
        isolatedAgentPortCandidates(root),
      );
    });

    test('every candidate is distinct, above the release default and in '
        'range', () {
      final ports = isolatedAgentPortCandidates(root);
      expect(ports, hasLength(20));
      expect(ports.toSet(), hasLength(20));
      for (final port in ports) {
        expect(port, greaterThan(kAgentAccessDefaultPort));
        expect(
          port,
          lessThanOrEqualTo(kAgentAccessDefaultPort + kIsolatedAgentPortSpan),
        );
      }
    });

    test('two worktree folders start on different ports', () {
      expect(
        isolatedAgentPortCandidates(p.join(root, 'branch-a')).first,
        isNot(isolatedAgentPortCandidates(p.join(root, 'branch-b')).first),
      );
    });
  });

  group('seedAgentPort', () {
    test('stores the first free candidate', () async {
      final prefs = InMemorySharedPreferencesStore.empty();
      final candidates = isolatedAgentPortCandidates(root);
      await seedAgentPort(
        prefs,
        root,
        isFree: (port) async => port != candidates.first,
      );
      expect(await _storedPort(prefs), candidates[1]);
    });

    test('keeps a port already stored', () async {
      final prefs = InMemorySharedPreferencesStore.empty();
      await prefs.setValue('Int', _key, 50000);
      final note = await seedAgentPort(prefs, root, isFree: (_) async => true);
      expect(await _storedPort(prefs), 50000);
      expect(note, contains('50000'));
    });

    test('a port that cannot be saved stops startup', () {
      expect(
        seedAgentPort(_UnwritableStore(), root, isFree: (_) async => true),
        throwsA(isA<DataIsolationException>()),
      );
    });

    test('stores the first candidate when every one is taken, never the '
        "release app's default", () async {
      final prefs = InMemorySharedPreferencesStore.empty();
      await seedAgentPort(prefs, root, isFree: (_) async => false);
      expect(await _storedPort(prefs), isolatedAgentPortCandidates(root).first);
    });
  });

  test('loopbackPortIsFree tells a port in use from a free one', () async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    expect(await loopbackPortIsFree(port), isFalse);
    await socket.close();
    expect(await loopbackPortIsFree(port), isTrue);
  });
}
