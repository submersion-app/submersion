import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/country_crossings.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/country_crossings_card.dart';
import 'package:submersion/shared/widgets/country_flag.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/semantics_finders.dart';
import '../../../../helpers/test_app.dart';

/// Issue #4850: the Geographic page's country borders card.
void main() {
  const germany = CrossedCountry(code: 'DE', name: 'Germany');
  const italy = CrossedCountry(code: 'IT', name: 'Italy');
  const atlantis = CrossedCountry(code: null, name: 'Atlantis');

  Future<void> pump(
    WidgetTester tester,
    Future<List<CountryCrossingYear>> Function() data, {
    Size size = const Size(1200, 900),
    Locale locale = const Locale('en'),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      testApp(
        locale: locale,
        overrides: [
          ...await getBaseOverrides(),
          countryCrossingsProvider.overrideWith((ref) => data()),
        ],
        child: const SingleChildScrollView(child: CountryCrossingsCard()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('draws a row of flags per year, in order', (tester) async {
    await pump(
      tester,
      () async => const [
        CountryCrossingYear(year: 2024, countries: [germany]),
        CountryCrossingYear(year: 2025, countries: [germany, italy, germany]),
      ],
    );

    expect(
      tester
          .widgetList<CountryFlag>(find.byType(CountryFlag))
          .map((flag) => flag.code),
      ['DE', 'DE', 'IT', 'DE'],
    );
    expect(
      tester.getTopLeft(find.text('2024')).dy,
      lessThan(tester.getTopLeft(find.text('2025')).dy),
    );
    expect(findSemanticsLabelled('2025: Germany, Italy, Germany'), findsOne);
    expect(find.byTooltip('Italy'), findsOneWidget);
  });

  testWidgets('a country without a flag shows a question mark', (tester) async {
    await pump(
      tester,
      () async => const [
        CountryCrossingYear(year: 2025, countries: [germany, atlantis]),
      ],
    );

    expect(find.byType(CountryFlag), findsOneWidget);
    expect(find.byIcon(Icons.question_mark), findsOneWidget);
    expect(find.byTooltip('Atlantis'), findsOneWidget);
    expect(findSemanticsLabelled('2025: Germany, Atlantis'), findsOne);
  });

  testWidgets('a known country is named in the app language', (tester) async {
    await pump(
      tester,
      () async => const [
        CountryCrossingYear(
          year: 2025,
          countries: [
            CrossedCountry(code: 'EG', name: null),
            CrossedCountry(code: 'MX', name: 'México'),
          ],
        ),
      ],
      locale: const Locale('de'),
    );

    expect(find.byTooltip('Ägypten'), findsOneWidget);
    expect(findSemanticsLabelled('2025: Ägypten, Mexiko'), findsOne);
  });

  for (final (name, locale) in [
    ('left to right', const Locale('en')),
    ('right to left', const Locale('ar')),
  ]) {
    testWidgets('a long year wraps on a phone with large text, $name', (
      tester,
    ) async {
      await pump(
        tester,
        () async => [
          CountryCrossingYear(
            year: 2025,
            countries: [
              for (var i = 0; i < 20; i++) ...const [germany, italy],
            ],
          ),
        ],
        size: const Size(360, 800),
        locale: locale,
        textScale: 2,
      );

      expect(tester.takeException(), isNull);
      final tops = {
        for (final flag in find.byType(CountryFlag).evaluate())
          tester.getTopLeft(find.byElementPredicate((e) => e == flag)).dy,
      };
      expect(tops.length, greaterThan(1));
    });
  }

  testWidgets('no country at all reads the empty message', (tester) async {
    await pump(tester, () async => const []);
    expect(find.text('No dives at a site with a country'), findsOneWidget);
  });

  testWidgets('a failed read shows the error', (tester) async {
    await pump(tester, () async => throw Exception('borders'));
    expect(find.text('Failed to load country borders'), findsOneWidget);
  });
}
