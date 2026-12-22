import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/chart_tank_pressures_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/media/presentation/providers/perdix_resolver_provider.dart';

DiveProfilePoint _at(int t, double depth) =>
    DiveProfilePoint(timestamp: t, depth: depth);

DiveDataSource _source(String id, {bool primary = false}) => DiveDataSource(
  id: id,
  diveId: 'd1',
  computerId: 'computer-$id',
  isPrimary: primary,
  importedAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
);

SourceProfile _profile(String id, List<DiveProfilePoint> points) =>
    SourceProfile(
      sourceId: id,
      computerId: 'computer-$id',
      isEdited: false,
      points: points,
    );

/// The face an export draws reads the same profile as the viewer's
/// (issue #5143).
void main() {
  // The dive's merged profile reaches 20 m at 60 s.
  final dive = Dive(
    id: 'd1',
    dateTime: DateTime.utc(2026),
    profile: [_at(0, 0), _at(60, 20), _at(120, 0)],
  );
  // Two computers that recorded the same minutes, differently.
  final sources = [_source('a', primary: true), _source('b')];
  final profiles = {
    'a': _profile('a', [_at(0, 0), _at(60, 10), _at(120, 0)]),
    'b': _profile('b', [_at(0, 0), _at(60, 30), _at(120, 0)]),
  };

  group('buildPerdixResolver', () {
    test('with no dive yet, it reads nothing', () {
      final resolver = buildPerdixResolver(
        dive: null,
        activeSourceId: null,
        analysis: null,
        sourceProfiles: const {},
        dataSources: const [],
        gasSwitches: const [],
        tankPressures: null,
      );
      expect(resolver.resolve(60).depthMeters, isNull);
    });

    test('a dive from one computer reads its own profile', () {
      final resolver = buildPerdixResolver(
        dive: dive,
        activeSourceId: null,
        analysis: null,
        sourceProfiles: {'a': profiles['a']!},
        dataSources: [sources.first],
        gasSwitches: const [],
        tankPressures: null,
      );
      expect(resolver.resolve(60).depthMeters, 20);
    });

    test('two overlapping computers read the one drawn', () {
      double? depthFor(String? active) => buildPerdixResolver(
        dive: dive,
        activeSourceId: active,
        analysis: null,
        sourceProfiles: profiles,
        dataSources: sources,
        gasSwitches: const [],
        tankPressures: null,
      ).resolve(60).depthMeters;

      // None chosen: the primary computer's.
      expect(depthFor(null), 10);
      expect(depthFor('b'), 30);
      // A source that has gone falls back to the primary.
      expect(depthFor('gone'), 10);
    });
  });

  test('perdixResolverProvider reads the dive\'s data once it loads', () async {
    final container = ProviderContainer(
      overrides: [
        diveProvider.overrideWith((ref, id) async => dive),
        sourceProfileAnalysisProvider.overrideWith((ref, key) async => null),
        sourceProfilesProvider.overrideWith((ref, id) async => profiles),
        diveDataSourcesProvider.overrideWith((ref, id) async => sources),
        gasSwitchesProvider.overrideWith((ref, id) async => const []),
        activeSourceTankPressuresProvider.overrideWith(
          (ref, id) async => const {},
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeDiveSourceProvider('d1').notifier).state = 'b';
    final sub = container.listen(perdixResolverProvider('d1'), (_, _) {});
    addTearDown(sub.close);

    final resolver = await container.read(perdixResolverProvider('d1').future);

    expect(resolver.resolve(60).depthMeters, 30);
  });
}
