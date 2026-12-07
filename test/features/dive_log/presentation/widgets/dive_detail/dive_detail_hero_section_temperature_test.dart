import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/data_quality/presentation/providers/quality_inbox_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_hero_section.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../../helpers/l10n_test_helpers.dart';

DiveProfilePoint _p(int t, double temp) =>
    DiveProfilePoint(timestamp: t, depth: 12, temperature: temp);

void main() {
  // The merged union of two computers' samples: warm readings from one,
  // cold from the other.
  final dive = Dive(
    id: 'd1',
    diveNumber: 3,
    dateTime: DateTime.utc(2026, 6, 1, 9),
    waterTemp: 10,
    profile: [_p(0, 28), _p(60, 28), _p(120, 28)],
  );

  Future<void> pump(
    WidgetTester tester, {
    Dive? shown,
    SourceProfile? activeSource,
    List<DiveDataSource> sources = const [],
    String? viewedSourceId,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          unitFormatterProvider.overrideWithValue(
            const UnitFormatter(AppSettings()),
          ),
          diveTypesProvider.overrideWith(
            (ref) async => const <DiveTypeEntity>[],
          ),
          showDiveCountryFlagsProvider.overrideWithValue(false),
          diveDataSourcesProvider(dive.id).overrideWith((ref) async => sources),
          activeDiveSourceProvider(
            dive.id,
          ).overrideWith((ref) => viewedSourceId),
          sourceProfilesProvider(
            dive.id,
          ).overrideWith((ref) async => const <String, SourceProfile>{}),
          diveOpenFindingsCountProvider(
            dive.id,
          ).overrideWith((ref) => Stream.value(0)),
          activeSourceProfileProvider(
            dive.id,
          ).overrideWith((ref) => activeSource),
        ],
        child: localizedMaterialApp(
          locale: const Locale('en'),
          home: Scaffold(
            body: DiveDetailHeroSection(dive: shown ?? dive, embedded: false),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  group('hero water temperature (issue #5273)', () {
    testWidgets('shows no profile average or maximum (issue #5480)', (
      tester,
    ) async {
      await pump(
        tester,
        activeSource: SourceProfile(
          sourceId: 's1',
          computerId: 'c1',
          isEdited: false,
          points: [_p(0, 12), _p(60, 16), _p(120, 20)],
        ),
      );

      expect(find.text('Min Water Temp'), findsOneWidget);
      expect(find.text('10°C'), findsOneWidget);
      expect(find.textContaining('avg '), findsNothing);
      expect(find.textContaining('max '), findsNothing);
    });

    testWidgets('a dive with no minimum takes the viewed series\' coldest, '
        'not the union\'s', (tester) async {
      await pump(
        tester,
        shown: dive.copyWith(clearWaterTemp: true),
        activeSource: SourceProfile(
          sourceId: 's1',
          computerId: 'c1',
          isEdited: false,
          points: [_p(0, 12), _p(60, 16), _p(120, 20)],
        ),
      );

      expect(find.text('12°C'), findsOneWidget);
      expect(find.text('28°C'), findsNothing);
    });

    testWidgets('a viewed source with no minimum takes its own profile\'s '
        'coldest, not the dive\'s', (tester) async {
      final now = DateTime.utc(2026, 6, 1, 9);
      DiveDataSource source(String id, {required bool primary}) =>
          DiveDataSource(
            id: id,
            diveId: dive.id,
            computerId: 'c-$id',
            isPrimary: primary,
            importedAt: now,
            createdAt: now,
          );
      await pump(
        tester,
        sources: [source('s1', primary: true), source('s2', primary: false)],
        viewedSourceId: 's2',
        activeSource: SourceProfile(
          sourceId: 's2',
          computerId: 'c-s2',
          isEdited: false,
          points: [_p(0, 12), _p(60, 16), _p(120, 20)],
        ),
      );

      // The dive's own 10 C belongs to the other computer.
      expect(find.text('12°C'), findsOneWidget);
      expect(find.text('10°C'), findsNothing);
    });

    testWidgets('reads the dive\'s own profile on a single-source dive', (
      tester,
    ) async {
      await pump(tester, shown: dive.copyWith(clearWaterTemp: true));

      expect(find.text('28°C'), findsOneWidget);
    });

    testWidgets('shows -- without a stored or profile minimum', (tester) async {
      await pump(
        tester,
        shown: dive.copyWith(clearWaterTemp: true),
        activeSource: const SourceProfile(
          sourceId: 's1',
          computerId: 'c1',
          isEdited: false,
          points: [DiveProfilePoint(timestamp: 0, depth: 12)],
        ),
      );

      expect(find.textContaining('°C'), findsNothing);
      // The temperature column itself reads '--', not an empty value.
      final column = find.ancestor(
        of: find.text('Min Water Temp'),
        matching: find.byType(Column),
      );
      expect(
        find.descendant(of: column.first, matching: find.text('--')),
        findsOneWidget,
      );
    });
  });
}
