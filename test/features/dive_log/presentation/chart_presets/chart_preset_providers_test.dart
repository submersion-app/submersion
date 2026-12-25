import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_settings_bindings.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

void main() {
  group('chartPresetsProvider', () {
    setUp(() async {
      await setUpTestDatabase();
      final d = DatabaseService.instance.database;
      for (final id in ['me', 'other']) {
        await d
            .into(d.divers)
            .insert(
              db.DiversCompanion(
                id: Value(id),
                name: Value(id),
                createdAt: const Value(1),
                updatedAt: const Value(1),
              ),
            );
      }
    });
    tearDown(tearDownTestDatabase);

    ProviderContainer container(String? diverId) {
      final c = ProviderContainer(
        overrides: [
          validatedCurrentDiverIdProvider.overrideWith((ref) async => diverId),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('lists the active diver\'s presets in order', () async {
      final c = container('me');
      final repo = c.read(chartPresetRepositoryProvider);
      await repo.create(
        diverId: 'me',
        name: 'A',
        values: builtInChartPresetValues,
      );
      await repo.create(
        diverId: 'other',
        name: 'Theirs',
        values: builtInChartPresetValues,
      );
      await repo.create(
        diverId: 'me',
        name: 'B',
        values: builtInChartPresetValues,
      );

      final list = await c.read(chartPresetsProvider.future);

      expect(list.map((p) => p.name), ['A', 'B']);
    });

    test(
      'a switch a stored preset lacks reads as the built-in value',
      () async {
        final d = DatabaseService.instance.database;
        await d
            .into(d.chartPresets)
            .insert(
              const db.ChartPresetsCompanion(
                id: Value('p'),
                diverId: Value('me'),
                name: Value('Sparse'),
                config: Value('{"v":1,"values":{"ppO2":true}}'),
                createdAt: Value(1),
                updatedAt: Value(1),
              ),
            );

        final preset = (await container(
          'me',
        ).read(chartPresetsProvider.future)).single;

        expect(preset.values[ChartPresetSwitch.ppO2], isTrue);
        expect(
          preset.values,
          builtInChartPresetValues.withSwitch(ChartPresetSwitch.ppO2, true),
        );
      },
    );

    test('with no active diver there are none', () async {
      expect(await container(null).read(chartPresetsProvider.future), isEmpty);
    });

    test('reloads after a write', () async {
      final c = container('me');
      final loaded = Completer<List<ChartPreset>>();
      c.listen(chartPresetsProvider, (_, next) {
        final list = next.value;
        if (list != null && list.isNotEmpty && !loaded.isCompleted) {
          loaded.complete(list);
        }
      }, fireImmediately: true);
      expect(await c.read(chartPresetsProvider.future), isEmpty);

      await c
          .read(chartPresetRepositoryProvider)
          .create(diverId: 'me', name: 'New', values: builtInChartPresetValues);

      final list = await loaded.future.timeout(const Duration(seconds: 5));
      expect(list.single.name, 'New');
    });
  });

  group('defaultChartPresetValuesProvider', () {
    ({ProviderContainer container, MockSettingsNotifier settings}) build(
      AppSettings initial,
    ) {
      final settings = MockSettingsNotifier(initial);
      final c = ProviderContainer(
        overrides: [settingsProvider.overrideWith((ref) => settings)],
      );
      addTearDown(c.dispose);
      return (container: c, settings: settings);
    }

    test('is the diver\'s default switches and right axis metric', () {
      final t = build(
        const AppSettings(
          defaultShowPpO2: true,
          showNdlOnProfile: false,
          defaultRightAxisMetric: ProfileRightAxisMetric.ppO2,
        ),
      );

      final values = t.container.read(defaultChartPresetValuesProvider);

      expect(values[ChartPresetSwitch.ppO2], isTrue);
      expect(values[ChartPresetSwitch.ndl], isFalse);
      expect(values.rightAxisMetric, ProfileRightAxisMetric.ppO2);
    });

    test('follows a change to one of its switches', () async {
      final t = build(const AppSettings());
      final seen = <ChartPresetValues>[];
      t.container.listen(
        defaultChartPresetValuesProvider,
        (_, next) => seen.add(next),
      );

      await t.settings.updateChartDefaults(
        (s) => ChartPresetSwitch.gf.writeSetting(s, true),
      );
      await t.container.pump();

      expect(seen.single[ChartPresetSwitch.gf], isTrue);
    });

    test('does not notify for a setting it does not hold', () async {
      final t = build(const AppSettings());
      var notified = 0;
      t.container.listen(
        defaultChartPresetValuesProvider,
        (_, _) => notified++,
      );

      await t.settings.setDepthUnit(DepthUnit.feet);
      await t.container.pump();

      expect(t.container.read(settingsProvider).depthUnit, DepthUnit.feet);
      expect(notified, 0);
    });
  });

  test('a chart is a full preset surface unless a scope says otherwise', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);

    expect(c.read(chartPresetSurfaceProvider), ChartPresetSurface.full);
  });
}
