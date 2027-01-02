import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/settings/presentation/pages/fix_dive_times_page.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/data/services/weather_service.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

void main() {
  late String? previousLocale;

  setUp(() async {
    previousLocale = Intl.defaultLocale;
    Intl.defaultLocale = 'en_US';
    await setUpTestDatabase();
  });

  tearDown(() async {
    Intl.defaultLocale = previousLocale;
    await tearDownTestDatabase();
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    List<Object> extra = const [],
  }) async {
    final overrides = [...await getBaseOverrides(), ...extra];
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides.cast(),
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: FixDiveTimesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder offsetField() => find.widgetWithText(TextField, 'Hours (e.g. +7, -5)');

  testWidgets('a fractional offset says so instead of becoming a different '
      'whole number (#1900 review)', (tester) async {
    await pumpPage(tester);

    await tester.enterText(offsetField(), '2.5');
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(offsetField()).controller!.text,
      '2.5',
      reason: 'a digits-only filter turned "2.5" into 2',
    );
    expect(find.text('Enter a whole number'), findsOneWidget);
  });

  testWidgets('a whole offset, negative included, shows no error', (
    tester,
  ) async {
    await pumpPage(tester);

    await tester.enterText(offsetField(), '-5');
    await tester.pumpAndSettle();

    expect(find.text('Enter a whole number'), findsNothing);
  });

  group('weather of the moved dives (issue #6272)', () {
    /// One dive at 10:00 with a wind of 1 m/s from [source].
    Future<void> insertDive(WeatherSource source) async {
      final db = DatabaseService.instance.database;
      final at = DateTime.utc(2024, 6, 15, 10).millisecondsSinceEpoch;
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: 'd1',
              diveDateTime: at,
              createdAt: at,
              updatedAt: at,
              entryLatitude: const Value(21.1),
              entryLongitude: const Value(-86.7),
              windSpeed: const Value(1),
              weatherSource: Value(source.name),
            ),
          );
    }

    Future<double?> wind() async {
      final db = DatabaseService.instance.database;
      return (await db.select(db.dives).getSingle()).windSpeed;
    }

    /// Moves the dive a day on, with an archive that answers 18 km/h for the
    /// new day. Returns the days it was asked for.
    Future<List<String?>> moveADay(WidgetTester tester) async {
      final asked = <String?>[];
      final client = MockClient((request) async {
        asked.add(request.url.queryParameters['start_date']);
        return http.Response(
          jsonEncode({
            'hourly': {
              'time': ['2024-06-16T10:00'],
              'wind_speed_10m': [18.0],
            },
          }),
          200,
        );
      });
      await pumpPage(
        tester,
        extra: [
          bulkConditionsServiceProvider.overrideWithValue(
            BulkConditionsService(
              diveRepository: DiveRepository(),
              weatherService: WeatherService(client: client),
              requestDelay: Duration.zero,
            ),
          ),
        ],
      );
      await tester.enterText(offsetField(), '24');
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.check));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(FilledButton),
        ),
      );
      await tester.pumpAndSettle();
      return asked;
    }

    testWidgets('fetched weather is replaced when the diver says so', (
      tester,
    ) async {
      await insertDive(WeatherSource.openMeteo);
      final asked = await moveADay(tester);

      expect(find.text('Weather for the new times?'), findsOneWidget);
      expect(asked, isEmpty, reason: 'nothing is sent before the answer');
      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();

      expect(asked, ['2024-06-16']);
      expect(await wind(), 5.0);
    });

    testWidgets('replaced weather goes back with the times when the fix is '
        'reverted from the change log', (tester) async {
      await insertDive(WeatherSource.openMeteo);
      await moveADay(tester);
      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();
      expect(await wind(), 5.0);

      final db = DatabaseService.instance.database;
      final fix = await (db.select(
        db.changeLogOperations,
      )..where((o) => o.label.equals(ChangeLogLabels.bulkEdit))).get();
      final reverted = undoChangeLogOperation(
        fix.single.id,
        includeChangedSince: false,
      );
      await tester.pumpAndSettle();
      expect(await reverted, isTrue);
      final dive = await db.select(db.dives).getSingle();
      expect(
        (dive.diveDateTime, dive.windSpeed),
        (DateTime.utc(2024, 6, 15, 10).millisecondsSinceEpoch, 1),
      );
    });

    testWidgets('fetched weather stays when the diver keeps it', (
      tester,
    ) async {
      await insertDive(WeatherSource.openMeteo);
      final asked = await moveADay(tester);
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();

      expect(asked, isEmpty);
      expect(await wind(), 1);
    });

    testWidgets('weather the diver entered is not asked about', (tester) async {
      await insertDive(WeatherSource.manual);
      await moveADay(tester);

      expect(find.byType(AlertDialog), findsNothing);
      expect(await wind(), 1);
    });
  });
}
