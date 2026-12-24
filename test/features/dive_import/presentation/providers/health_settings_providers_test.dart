import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The Apple Health switches (issue #637) live on this device and belong to
/// the diver who turned them on: nothing from Health is written to another
/// diver's dives, even after the app switches divers.
void main() {
  late SharedPreferences prefs;
  var divers = {'a', 'b'};

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    divers = {'a', 'b'};
  });

  HealthSettingsNotifier notifier() => HealthSettingsNotifier(
    prefs,
    diverExists: (id) async => divers.contains(id),
  );

  test('turning a switch on binds it to the diver', () async {
    final n = notifier();

    await n.enableAutoImport('a');
    await n.enableMetrics('b');

    expect(n.state.autoImportDiverId, 'a');
    expect(n.state.metricsDiverId, 'b');
  });

  test('the binding survives a restart, whoever the app shows', () async {
    await notifier().enableAutoImport('a');

    final reopened = notifier();
    await reopened.verifyBoundDivers();

    expect(reopened.state.autoImportDiverId, 'a');
  });

  test('turning a switch off forgets its diver', () async {
    final n = notifier();
    await n.enableAutoImport('a');
    await n.enableMetrics('a');

    await n.disableAutoImport();
    await n.disableMetrics();

    expect(n.state.autoImportDiverId, isNull);
    expect(n.state.metricsDiverId, isNull);
    expect(notifier().state.autoImportDiverId, isNull);
  });

  test('body composition binding persists and can be disabled', () async {
    final n = notifier();

    await n.enableBodyComposition('a');
    expect(n.state.bodyCompositionDiverId, 'a');
    expect(notifier().state.bodyCompositionDiverId, 'a');

    await n.disableBodyComposition();
    expect(n.state.bodyCompositionDiverId, isNull);
    expect(notifier().state.bodyCompositionDiverId, isNull);
  });

  test(
    'a switch turned on while the bound divers are checked stays on',
    () async {
      await notifier().enableAutoImport('a');
      final lookup = Completer<bool>();
      final n = HealthSettingsNotifier(
        prefs,
        diverExists: (_) => lookup.future,
      );

      final verifying = n.verifyBoundDivers();
      await n.enableMetrics('b');
      lookup.complete(true);
      await verifying;

      expect(n.state.autoImportDiverId, 'a');
      expect(n.state.metricsDiverId, 'b');
      expect(prefs.getString(SettingsKeys.healthMetricsDiver), 'b');
    },
  );

  test('a deleted bound diver turns the switches off', () async {
    final n = notifier();
    await n.enableAutoImport('a');
    await n.enableMetrics('a');
    divers = {'b'};

    await n.verifyBoundDivers();

    expect(n.state.autoImportDiverId, isNull);
    expect(n.state.metricsDiverId, isNull);
    expect(notifier().state.autoImportDiverId, isNull);
  });

  test('a deleted body-composition diver turns only that switch off', () async {
    final n = notifier();
    await n.enableAutoImport('b');
    await n.enableBodyComposition('a');
    divers = {'b'};

    await n.verifyBoundDivers();

    expect(n.state.autoImportDiverId, 'b');
    expect(n.state.bodyCompositionDiverId, isNull);
  });

  group('Save dives to Apple Health (issue #2931)', () {
    final since = DateTime.utc(2026, 11, 30);

    test('binds the diver and the first date, across a restart', () async {
      await notifier().enableExport('a', since: since);

      final reopened = notifier();
      expect(reopened.state.exportDiverId, 'a');
      expect(reopened.state.exportSince, since);
    });

    test('leaves the other switches alone', () async {
      final n = notifier();
      await n.enableAutoImport('b');

      await n.enableExport('a', since: since);
      await n.disableExport();

      expect(n.state.autoImportDiverId, 'b');
      expect(n.state.exportDiverId, isNull);
      expect(n.state.exportSince, isNull);
      expect(notifier().state.exportSince, isNull);
    });

    test('a backfill moves the first date back', () async {
      final n = notifier();
      await n.enableExport('a', since: since);

      await n.setExportSince(DateTime.utc(2025, 1, 1));

      expect(notifier().state.exportSince, DateTime.utc(2025, 1, 1));
    });

    test('keeps the last of overlapping changes, across a restart', () async {
      final previous = SharedPreferencesStorePlatform.instance;
      addTearDown(() => SharedPreferencesStorePlatform.instance = previous);
      final store = _FirstWriteLate();
      SharedPreferences.setMockInitialValues({});
      SharedPreferencesStorePlatform.instance = store;
      prefs = await SharedPreferences.getInstance();
      final n = notifier();

      final first = n.enableExport('a', since: since);
      final second = n.disableExport();
      store.release();
      await Future.wait([first, second]);

      final values = await store.getAll();
      expect(values['flutter.${SettingsKeys.healthExportDiver}'], isNull);
      expect(values['flutter.${SettingsKeys.healthExportSince}'], isNull);
    });

    test('turns off when its diver is gone', () async {
      await notifier().enableExport('a', since: since);
      divers = {'b'};

      final reopened = notifier();
      await reopened.verifyBoundDivers();

      expect(reopened.state.exportDiverId, isNull);
      expect(reopened.state.exportSince, isNull);
    });
  });
}

/// Holds its first write back until [release], so a later write lands first.
class _FirstWriteLate extends SharedPreferencesStorePlatform {
  final _values = <String, Object>{};
  final _held = Completer<void>();
  var _writes = 0;

  void release() => _held.complete();

  Future<void> _turn() async {
    if (_writes++ == 0) await _held.future;
  }

  @override
  Future<bool> clear() async {
    _values.clear();
    return true;
  }

  @override
  Future<Map<String, Object>> getAll() async => Map.of(_values);

  @override
  Future<bool> remove(String key) async {
    await _turn();
    _values.remove(key);
    return true;
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    await _turn();
    _values[key] = value;
    return true;
  }
}
