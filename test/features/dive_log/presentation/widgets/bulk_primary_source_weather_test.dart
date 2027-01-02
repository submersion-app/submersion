import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/bulk_primary_source_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/bulk_primary_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/bulk_primary_source_action.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/data/services/weather_service.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/selection/bulk_action.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// 36 km/h, 10 m/s, at every hour of the day asked for.
http.Response _archive(http.Request request) {
  final day = request.url.queryParameters['start_date'];
  List<num> all(num value) => [for (var h = 0; h < 24; h++) value];
  return http.Response(
    jsonEncode({
      'hourly': {
        'time': [
          for (var h = 0; h < 24; h++) '${day}T${'$h'.padLeft(2, '0')}:00',
        ],
        'temperature_2m': all(27),
        'relative_humidity_2m': all(70),
        'precipitation': all(0),
        'cloud_cover': all(10),
        'wind_speed_10m': all(36),
        'wind_direction_10m': all(90),
        'surface_pressure': all(1013),
        'weathercode': all(0),
      },
    }),
    200,
  );
}

/// Cannot put the switch back.
class _UndoFailsService extends BulkPrimarySourceService {
  _UndoFailsService(super.dives);

  @override
  Future<bool> undo(PrimarySourceSwitchResult result) async => false;
}

/// Cannot say which dives hold fetched weather once they are switched.
class _CountFailsService extends BulkConditionsService {
  _CountFailsService({
    required super.diveRepository,
    required super.weatherService,
  });

  @override
  Future<int> countFetched(Set<String> diveIds) async =>
      throw StateError('database is locked');
}

/// A bulk switch of the primary source gives each dive that computer's entry
/// time, so weather fetched for another hour is asked about (issue #6272).
void main() {
  final entry = DateTime.utc(2024, 6, 15, 10);
  late AppDatabase db;
  late DiveRepository repository;
  late WeatherService archive;

  /// A dive with fetched weather, showing 'file' and holding a 'dc' recording
  /// that started [dcOffset] later.
  Future<void> addDive(String id, {required Duration dcOffset}) async {
    await repository.createDive(
      Dive(
        id: id,
        dateTime: entry,
        entryTime: entry,
        maxDepth: 20,
        entryLocation: const GeoPoint(12.5, -68.25),
        windSpeed: 4,
        weatherSource: WeatherSource.openMeteo,
      ),
    );
    for (final (computer, at) in [
      ('file', entry),
      ('dc', entry.add(dcOffset)),
    ]) {
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: '$id-$computer',
              diveId: id,
              computerId: Value(computer),
              computerModel: Value(computer),
              isPrimary: Value(computer == 'file'),
              maxDepth: const Value(20),
              entryTime: Value(at),
              importedAt: entry,
              createdAt: entry,
            ),
          );
    }
  }

  setUp(() async {
    QualityScanScheduler.enabled = false;
    db = await setUpTestDatabase();
    repository = DiveRepository();
    archive = WeatherService(client: MockClient((r) async => _archive(r)));
    for (final id in ['file', 'dc']) {
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion.insert(
              id: id,
              name: id,
              createdAt: 0,
              updatedAt: 0,
            ),
          );
    }
    await addDive('moved', dcOffset: const Duration(hours: 2));
    await addDive('near', dcOffset: const Duration(minutes: 1));
  });
  tearDown(() {
    applyGlobalTestDefaults();
    return tearDownTestDatabase();
  });

  /// Entry time and wind of [id] as stored now.
  Future<(DateTime?, double?)> stored(String id) async {
    final dive = await repository.getDiveById(id);
    return (dive?.entryTime, dive?.windSpeed);
  }

  /// Switches both dives to 'dc', up to the question about the weather.
  Future<List<BulkActionOutcome>> switchBoth(
    WidgetTester tester, {
    BulkConditionsService? conditions,
    BulkPrimarySourceService? switches,
  }) async {
    final outcomes = <BulkActionOutcome>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...(await getBaseOverrides()).cast(),
          bulkConditionsServiceProvider.overrideWithValue(
            conditions ??
                BulkConditionsService(
                  diveRepository: repository,
                  weatherService: archive,
                ),
          ),
          if (switches != null)
            bulkPrimarySourceServiceProvider.overrideWithValue(switches),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () async => outcomes.add(
                  await setPrimarySourceBulkAction(
                    context,
                    ref,
                    selected: () => {'moved', 'near'},
                  ).onInvoke(),
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Set as primary'));
    await tester.pumpAndSettle();
    return outcomes;
  }

  testWidgets('asks about the dives moved to another hour, and one Undo puts '
      'times and weather back', (tester) async {
    final outcomes = await switchBoth(tester);

    expect(find.text('Weather for the new times?'), findsOneWidget);
    expect(find.textContaining('The weather of 1 dive '), findsOneWidget);
    await tester.tap(find.text('Replace'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(outcomes, [BulkActionOutcome.completed]);
    expect(await stored('moved'), (entry.add(const Duration(hours: 2)), 10));
    expect(await stored('near'), (entry.add(const Duration(minutes: 1)), 4));
    expect(find.text('Primary source set. Dives switched: 2'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(await stored('moved'), (entry, 4));
    expect(await stored('near'), (entry, 4));
    expect(find.text('Primary source put back'), findsOneWidget);
  });

  testWidgets('Keep leaves the weather, and Undo still puts the times back', (
    tester,
  ) async {
    await switchBoth(tester);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(await stored('moved'), (entry.add(const Duration(hours: 2)), 4));

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(await stored('moved'), (entry, 4));
  });

  testWidgets('an Undo that fails leaves the weather of the hour the dive is '
      'still at', (tester) async {
    await switchBoth(tester, switches: _UndoFailsService(repository));
    await tester.tap(find.text('Replace'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(tester.element(find.text('go')));
    expect(await stored('moved'), (entry.add(const Duration(hours: 2)), 10));
    expect(find.text(l10n.changeLog_undoIncomplete), findsOneWidget);
    expect(find.text('Primary source put back'), findsNothing);
  });

  testWidgets('reverting the switch from the change log puts the weather back '
      'too', (tester) async {
    await switchBoth(tester);
    await tester.tap(find.text('Replace'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(await stored('moved'), (entry.add(const Duration(hours: 2)), 10));

    final switched = await (db.select(
      db.changeLogOperations,
    )..where((o) => o.label.equals(ChangeLogLabels.setPrimarySource))).get();
    final reverted = undoChangeLogOperation(
      switched.single.id,
      includeChangedSince: false,
    );
    await tester.pumpAndSettle();
    expect(await reverted, isTrue);
    expect(await stored('moved'), (entry, 4));
  });

  testWidgets('an error about the weather is shown before the message of the '
      'switch', (tester) async {
    await switchBoth(
      tester,
      conditions: _CountFailsService(
        diveRepository: repository,
        weatherService: archive,
      ),
    );
    expect(find.textContaining('database is locked'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Primary source set. Dives switched: 2'), findsOneWidget);
  });
}
