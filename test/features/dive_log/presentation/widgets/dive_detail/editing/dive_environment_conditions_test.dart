import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_text_suggestion_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_environment_section.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_environment_card_editor.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_environment_fields.dart';
import 'package:submersion/features/weather/data/services/elevation_service.dart';
import 'package:submersion/features/weather/data/services/weather_service.dart';
import 'package:submersion/features/weather/domain/entities/weather_data.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../../../../../../helpers/mock_providers.dart';
import '../../../../../../helpers/test_database.dart';
import 'package:submersion/shared/widgets/forms/enum_multi_picker_row.dart';
import '../../../../../../helpers/picker_row_tester.dart';

http.Client _noNetwork() => MockClient((_) async => http.Response('', 500));

/// Issue #5578: the weather conditions on the dive page's Environment card,
/// edited as four chips and read as one row.
void main() {
  final dive = Dive(id: 'dive', dateTime: DateTime(2024, 6, 1, 10));

  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<void> pumpApp(
    WidgetTester tester,
    Widget child, {
    double? width,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width ?? 800, 1600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(),
          weatherServiceProvider.overrideWithValue(
            WeatherService(client: _noNetwork()),
          ),
          elevationServiceProvider.overrideWithValue(
            ElevationService(client: _noNetwork()),
          ),
          diveTextSuggestionsProvider.overrideWith(
            (ref, field) async => const <String>[],
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<RecordEditController<Dive>> pumpEditor(
    WidgetTester tester,
    Dive start, {
    double? width,
  }) async {
    final edit = RecordEditController<Dive>(onSave: (_) async {})
      ..unlock(start)
      ..openCard('environment');
    addTearDown(edit.dispose);
    await pumpApp(
      tester,
      RecordEditScope<Dive>(
        controller: edit,
        child: DiveEnvironmentCardEditor(session: edit.session!),
      ),
      width: width,
    );
    return edit;
  }

  final conditionsRow = find.byType(EnumMultiPickerRow<WeatherCondition>);

  Finder option(String name) => find.widgetWithText(CheckboxListTile, name);

  group('the editor', () {
    testWidgets('ticking Fog and Storm saves {fog, storm}', (tester) async {
      final edit = await pumpEditor(tester, dive);
      expect(
        find.descendant(of: conditionsRow, matching: find.text('Not set')),
        findsOneWidget,
      );
      await openPickerSheet(tester, conditionsRow);
      await tester.tap(option('Fog'));
      await tester.pump();
      await tester.tap(option('Storm'));
      await tester.pump();
      expect(edit.session!.valueOf(diveWeatherConditionsField), {
        WeatherCondition.fog,
        WeatherCondition.storm,
      });
      await tester.tap(option('Fog'));
      await tester.pump();
      expect(edit.session!.valueOf(diveWeatherConditionsField), {
        WeatherCondition.storm,
      });
      await dismissSheet(tester);
      expect(
        find.descendant(of: conditionsRow, matching: find.text('Storm')),
        findsOneWidget,
      );
    });

    testWidgets('toggling a condition drops the fetched code', (tester) async {
      final fetched = dive.copyWith(
        weatherCode: 3,
        weatherSource: WeatherSource.openMeteo,
      );
      final edit = await pumpEditor(tester, fetched);
      await openPickerSheet(tester, conditionsRow);
      await tester.tap(option('Haze'));
      await tester.pump();
      expect(edit.session!.valueOf(diveWeatherCodeField), isNull);
      await tester.tap(option('Haze'));
      await tester.pump();
      expect(edit.session!.valueOf(diveWeatherCodeField), 3);
    });

    // The fetch updates the sitting at once, but the row shows it only from
    // the next frame, and a tick can land in between.
    testWidgets('a tick keeps a condition fetched since the last frame', (
      tester,
    ) async {
      final edit = await pumpEditor(tester, dive);
      await openPickerSheet(tester, conditionsRow);

      applyFetchedWeather(
        edit.session!,
        const WeatherData(weatherCode: 45),
        now: DateTime(2024, 6, 2),
      );
      await tester.tap(option('Storm'));
      await tester.pump();

      expect(edit.session!.valueOf(diveWeatherConditionsField), {
        WeatherCondition.fog,
        WeatherCondition.storm,
      });
    });

    testWidgets('every condition can be ticked at 360 px', (tester) async {
      final edit = await pumpEditor(tester, dive, width: 360);
      await openPickerSheet(tester, conditionsRow);
      for (final name in ['Fog', 'Haze', 'Storm', 'Thunderstorm']) {
        await tester.tap(option(name));
        await tester.pump();
      }
      expect(
        edit.session!.valueOf(diveWeatherConditionsField),
        WeatherCondition.values.toSet(),
      );
      expect(tester.takeException(), isNull);
    });

    test('a fetch swaps the code-implied conditions, keeping the diver\'s', () {
      final edit = RecordEditController<Dive>(onSave: (_) async {})
        ..unlock(
          dive.copyWith(
            weatherCode: 45,
            weatherConditions: {WeatherCondition.fog, WeatherCondition.storm},
          ),
        )
        ..openCard('environment');
      addTearDown(edit.dispose);
      applyFetchedWeather(
        edit.session!,
        const WeatherData(weatherCode: 95),
        now: DateTime(2024, 6, 2),
      );
      expect(edit.session!.valueOf(diveWeatherConditionsField), {
        WeatherCondition.storm,
        WeatherCondition.thunderstorm,
      });
    });
  });

  group('the read card', () {
    testWidgets('detail shows "Fog, Storm"', (tester) async {
      await pumpApp(
        tester,
        DiveEnvironmentSection(
          dive: dive.copyWith(
            weatherConditions: {WeatherCondition.storm, WeatherCondition.fog},
          ),
        ),
      );
      expect(find.text('Weather Conditions'), findsOneWidget);
      expect(find.text('Fog, Storm'), findsWidgets);
    });

    testWidgets('detail hides the row when empty', (tester) async {
      await pumpApp(
        tester,
        DiveEnvironmentSection(
          dive: dive.copyWith(cloudCover: CloudCover.clear),
        ),
      );
      expect(find.text('Weather Conditions'), findsNothing);
    });
  });
}
