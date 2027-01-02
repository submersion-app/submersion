import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/features/data_quality/presentation/providers/quality_inbox_providers.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/import_wizard/domain/models/diver_import_outcome.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/import_conditions_tile.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/data/services/weather_service.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Records what each run is scoped to, without a database or the network.
class _RecordingService extends BulkConditionsService {
  _RecordingService()
    : super(
        diveRepository: DiveRepository(),
        weatherService: WeatherService(
          client: MockClient((_) async => http.Response('{}', 500)),
        ),
      );

  final runs = <({String? diverId, Set<String>? diveIds})>[];

  @override
  Future<int> countCandidates({String? diverId, Set<String>? diveIds}) async =>
      diveIds?.length ?? 0;

  @override
  Future<int> countWithoutLocation({
    String? diverId,
    Set<String>? diveIds,
  }) async => 0;

  @override
  Future<int> countLogged(Set<String> diveIds) async => diveIds.length;

  @override
  Future<BulkConditionsResult> run({
    String? diverId,
    Set<String>? diveIds,
    void Function(BulkConditionsProgress)? onProgress,
    bool Function()? isCancelled,
    Duration? requestTimeout,
    String? operationId,
    Future<bool> Function(String diveId)? isWanted,
  }) async {
    runs.add((diverId: diverId, diveIds: diveIds));
    return BulkConditionsResult(
      filled: 0,
      unavailable: diveIds?.length ?? 0,
      unchanged: 0,
      total: diveIds?.length ?? 0,
      cancelled: false,
    );
  }
}

/// The import summary's offer to fetch conditions for the imported dives
/// (#5336).
void main() {
  const ids = ['d2', 'd1', 'd3'];

  Future<StreamController<int>> pumpTile(
    WidgetTester tester, {
    BulkConditionsService? service,
  }) async {
    final counts = StreamController<int>();
    addTearDown(counts.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          importedDivesMissingConditionsCountProvider(
            importedDivesFindingsKey(ids),
          ).overrideWith((ref) => counts.stream),
          if (service != null)
            bulkConditionsServiceProvider.overrideWithValue(service),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ImportConditionsTile(importedDiveIds: ids)),
        ),
      ),
    );
    return counts;
  }

  /// Riverpod hands a stream value to its listeners a frame after it
  /// arrives, so one pump would still read the previous count.
  Future<void> emit(WidgetTester tester, StreamController<int> c, int n) async {
    c.add(n);
    await tester.pump();
    await tester.pump();
  }

  testWidgets('hidden while the count is loading or zero', (tester) async {
    final counts = await pumpTile(tester);
    await tester.pump();
    expect(find.byType(ListTile), findsNothing);

    await emit(tester, counts, 0);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('hidden when the count fails', (tester) async {
    final counts = await pumpTile(tester);
    await emit(tester, counts, 3);
    // A failure after a count must not leave the stale offer standing.
    counts.addError(StateError('database closed'));
    await tester.pump();
    await tester.pump();

    expect(find.byType(ListTile), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows the count and hides once it drops to zero', (
    tester,
  ) async {
    final counts = await pumpTile(tester);
    await emit(tester, counts, 3);
    expect(find.text('3 dives are missing conditions'), findsOneWidget);
    expect(find.text('Fetch conditions'), findsOneWidget);

    await emit(tester, counts, 1);
    expect(find.text('1 dive is missing conditions'), findsOneWidget);

    await emit(tester, counts, 0);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('Fetch conditions runs for the imported dives without '
      'confirming, whichever profile they went to', (tester) async {
    final service = _RecordingService();
    final counts = await pumpTile(tester, service: service);
    await emit(tester, counts, 3);

    await tester.tap(find.text('Fetch conditions'));
    await tester.pumpAndSettle();

    expect(find.text('Fetch conditions?'), findsNothing);
    expect(find.text('Conditions fetched'), findsOneWidget);
    expect(service.runs, hasLength(1));
    expect(service.runs.single.diveIds, {'d1', 'd2', 'd3'});
    expect(service.runs.single.diverId, isNull);
  });

  // The archive can have nothing for a place or day, which leaves those
  // dives counted; offering the same run again would only repeat it.
  testWidgets('hides once a run from it has completed, even when the archive '
      'had nothing for the dives', (tester) async {
    final service = _RecordingService();
    final counts = await pumpTile(tester, service: service);
    await emit(tester, counts, 3);

    await tester.tap(find.text('Fetch conditions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await emit(tester, counts, 3);

    expect(find.byType(ListTile), findsNothing);
  });

  group('ImportConditionsTile.forImport', () {
    Widget host(Widget tile, List<Override> overrides) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: tile),
      ),
    );

    testWidgets('counts the dives of every profile and the filled plans', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          ImportConditionsTile.forImport(
            importedDiveIds: const ['a'],
            diverOutcomes: const [
              DiverImportOutcome(
                diverId: 'other',
                name: 'Other',
                isNew: false,
                isActive: false,
                diveIds: ['b'],
              ),
            ],
            filledDiveIds: const ['p'],
          ),
          [
            importedDivesMissingConditionsCountProvider(
              importedDivesFindingsKey(['a', 'b', 'p']),
            ).overrideWith((ref) => Stream.value(3)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('3 dives are missing conditions'), findsOneWidget);
    });

    testWidgets('an import that saved no dives renders nothing', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          ImportConditionsTile.forImport(
            importedDiveIds: const [],
            diverOutcomes: const [],
            filledDiveIds: const [],
          ),
          const [],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ListTile), findsNothing);
    });
  });

  group('conditionsDiveIds', () {
    test('takes every saved dive in any profile, and the filled plans', () {
      expect(
        conditionsDiveIds(
          importedDiveIds: const ['a', 'b'],
          diverOutcomes: const [
            DiverImportOutcome(
              diverId: 'other',
              name: 'Other',
              isNew: false,
              isActive: false,
              diveIds: ['b', 'c'],
            ),
          ],
          filledDiveIds: const ['p'],
        ),
        ['a', 'b', 'c', 'p'],
      );
    });

    test('leaves out dives the computer sent without their time', () {
      expect(
        conditionsDiveIds(
          importedDiveIds: const ['a', 'b'],
          diverOutcomes: const [],
          filledDiveIds: const ['p'],
          undatedDiveIds: const {'b', 'p'},
        ),
        ['a'],
      );
    });
  });
}
