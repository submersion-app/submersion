import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/presentation/providers/plan_overlay_provider.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/test_database.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late ProviderContainer container;

  setUp(() async {
    await setUpTestDatabase();
    container = ProviderContainer(
      overrides: [
        currentDiverIdProvider.overrideWith(
          (ref) => MockCurrentDiverIdNotifier(),
        ),
        settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
      ],
    );
    addTearDown(container.dispose);
  });

  tearDown(() {
    DatabaseService.instance.resetForTesting();
  });

  test(
    'overlay resolves for a converted dive and maps the full profile',
    () async {
      final notifier = container.read(divePlanNotifierProvider.notifier);
      notifier.addSimplePlan(maxDepth: 45.0, bottomTimeMinutes: 25);
      notifier.updateName('Deco plan');

      final created = await container
          .read(diveRepositoryProvider)
          .createDive(
            Dive(
              id: 'planned',
              dateTime: DateTime.utc(2026, 10, 27, 9),
              isPlanned: true,
            ),
          );
      notifier.setLinkedDive(created.id);
      await notifier.save();

      final overlay = await container.read(
        plannedProfileOverlayProvider(created.id).future,
      );
      expect(overlay, isNotNull);
      expect(overlay!.name, 'Deco plan');
      expect(overlay.sourceId, startsWith('plan:'));
      // The overlay carries the full computed schedule: it descends to the
      // planned bottom and ends back at the surface.
      final depths = overlay.points.map((p) => p.depth);
      expect(depths.reduce((a, b) => a > b ? a : b), closeTo(45.0, 0.01));
      expect(overlay.points.last.depth, 0.0);
      // A 45 m / 25 min air plan carries deco, so the profile runs longer
      // than the bottom segments alone.
      expect(overlay.points.last.timestamp, greaterThan(25 * 60));
    },
  );

  test('overlay points sit close enough that the curve cannot overshoot', () {
    // The chart curves between points, so a flat bottom held by two far-apart
    // points bows past the plan's own depth.
    final notifier = container.read(divePlanNotifierProvider.notifier);
    notifier.addSimplePlan(maxDepth: 45.0, bottomTimeMinutes: 25);
    final plan = divePlanFromState(container.read(divePlanNotifierProvider));

    final points = buildPlannedOverlay(plan).points;

    expect(points.first.timestamp, 0);
    for (var i = 1; i < points.length; i++) {
      expect(
        points[i].timestamp - points[i - 1].timestamp,
        inInclusiveRange(1, kPlannedOverlayStepSeconds + 1),
      );
      expect(points[i].depth, lessThanOrEqualTo(45.01));
    }
    expect(points.last.depth, 0.0);
  });

  test('overlay is null for a dive with no linked plan', () async {
    final repository = container.read(divePlanRepositoryProvider);
    expect(await repository.getPlanByLinkedDiveId('no-such-dive'), isNull);

    final overlay = await container.read(
      plannedProfileOverlayProvider('no-such-dive').future,
    );
    expect(overlay, isNull);
  });
}
