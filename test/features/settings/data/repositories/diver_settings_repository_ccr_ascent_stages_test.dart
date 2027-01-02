import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

void main() {
  const stages = [
    SetpointStage(depthMeters: 21, setpointBar: 1.4),
    SetpointStage(depthMeters: 6, setpointBar: 1.5),
  ];

  test('no ascent stages by default, and copyWith carries them', () {
    const settings = AppSettings();
    expect(settings.ccrAscentSetpointStages, isEmpty);
    expect(
      settings
          .copyWith(ccrAscentSetpointStages: stages)
          .ccrAscentSetpointStages,
      stages,
    );
  });

  test('the notifier stores stages on the Settings grids, deepest first', () {
    expect(
      SettingsNotifier.ccrAscentStagesOnGrid(const [
        SetpointStage(depthMeters: 6.00049, setpointBar: 1.54),
        SetpointStage(depthMeters: 21, setpointBar: 2.2),
      ]),
      const [
        SetpointStage(depthMeters: 21, setpointBar: 1.6),
        SetpointStage(depthMeters: 6, setpointBar: 1.5),
      ],
    );
  });

  group('DiverSettingsRepository CCR ascent stage persistence', () {
    late AppDatabase db;
    late DiverSettingsRepository repository;

    setUp(() async {
      db = await setUpTestDatabase();
      repository = DiverSettingsRepository();
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: 'd1',
              name: 'Test Diver',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
    });

    test('the bailout gradient factors round-trip (#5924)', () async {
      await repository.createSettingsForDiver('d1');
      var loaded = (await repository.getSettingsForDiver('d1'))!;
      expect(loaded.plannerBailoutGfEnabled, isFalse);
      expect(
        (loaded.plannerBailoutGfLow, loaded.plannerBailoutGfHigh),
        (100, 100),
      );

      await repository.updateSettingsForDiver(
        'd1',
        const AppSettings(
          plannerBailoutGfEnabled: true,
          plannerBailoutGfLow: 85,
          plannerBailoutGfHigh: 95,
        ),
      );
      loaded = (await repository.getSettingsForDiver('d1'))!;
      expect(loaded.plannerBailoutGfEnabled, isTrue);
      expect(
        (loaded.plannerBailoutGfLow, loaded.plannerBailoutGfHigh),
        (85, 95),
      );
    });

    test('new settings have none', () async {
      await repository.createSettingsForDiver('d1');
      final loaded = await repository.getSettingsForDiver('d1');
      expect(loaded!.ccrAscentSetpointStages, isEmpty);
    });

    test('changed stages round-trip, and clearing them sticks', () async {
      await repository.createSettingsForDiver('d1');
      await repository.updateSettingsForDiver(
        'd1',
        const AppSettings(ccrAscentSetpointStages: stages),
      );
      expect(
        (await repository.getSettingsForDiver('d1'))!.ccrAscentSetpointStages,
        stages,
      );

      await repository.updateSettingsForDiver('d1', const AppSettings());
      expect(
        (await repository.getSettingsForDiver('d1'))!.ccrAscentSetpointStages,
        isEmpty,
      );
    });
  });
}
