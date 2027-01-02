import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<ProviderContainer> container() async {
    final c = ProviderContainer(overrides: [...await getBaseOverrides()]);
    addTearDown(c.dispose);
    return c;
  }

  final spring = MapTimeRange(
    DateTime.utc(2019, 3, 1),
    DateTime.utc(2019, 5, 31),
  );

  group('the map filter', () {
    test('with no range it is the Insights filter', () async {
      final c = await container();
      const filter = DiveFilterState(tagIds: ['t']);
      c.read(insightsFilterProvider.notifier).state = filter;
      expect(identical(c.read(insightsMapFilterProvider), filter), isTrue);
    });

    test('a range narrows the shown scope and leaves the ruler scope and the '
        'Insights filter alone', () async {
      final c = await container();
      const filter = DiveFilterState(tagIds: ['t']);
      c.read(insightsFilterProvider.notifier).state = filter;
      c.read(insightsMapTimeRangeProvider.notifier).state = spring;

      final shown = c.read(mapScopeFilterProvider(MapReadScope.shown));
      expect(shown.startDate, spring.start);
      expect(shown.endDate, spring.end);
      expect(shown.tagIds, ['t']);
      expect(shown, c.read(insightsMapFilterProvider));
      expect(c.read(mapScopeFilterProvider(MapReadScope.ruler)), filter);
      expect(c.read(insightsFilterProvider), filter);
    });

    test('the ruler is the shown scope until a range is set', () async {
      final c = await container();
      expect(c.read(mapRulerScopeProvider), MapReadScope.shown);
      c.read(insightsMapTimeRangeProvider.notifier).state = spring;
      expect(c.read(mapRulerScopeProvider), MapReadScope.ruler);
    });

    test('a new Insights filter or a new diver clears the range', () async {
      final c = await container();
      c.read(insightsMapTimeRangeProvider.notifier).state = spring;
      c.read(insightsFilterProvider.notifier).state = const DiveFilterState(
        tagIds: ['t'],
      );
      expect(c.read(insightsMapTimeRangeProvider), isNull);

      c.read(insightsMapTimeRangeProvider.notifier).state = spring;
      await c.read(currentDiverIdProvider.notifier).setCurrentDiver('other');
      expect(c.read(insightsMapTimeRangeProvider), isNull);
    });
  });
}
