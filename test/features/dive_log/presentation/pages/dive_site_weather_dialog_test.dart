import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/presentation/pages/dive_site_weather.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

import '../../../../helpers/l10n_test_helpers.dart';

/// The question a save asks before replacing a dive's weather with the
/// weather at its new site (#5427).
void main() {
  const site = DiveSite(
    id: 'b',
    name: 'North Wall',
    location: GeoPoint(13.0, -69.0),
  );

  Future<bool?> answer(WidgetTester tester, Future<void> Function() act) async {
    bool? result;
    await tester.pumpWidget(
      localizedMaterialApp(
        locale: const Locale('en'),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await askToReplaceWeather(context, site),
              child: const Text('save'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('save'));
    await tester.pumpAndSettle();
    await act();
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('names the new site and offers Keep and Replace', (tester) async {
    // Asked, not yet answered.
    expect(await answer(tester, () async {}), isNull);
    expect(find.text('Weather for the new site?'), findsOneWidget);
    expect(find.textContaining('North Wall'), findsOneWidget);
    expect(find.text('Keep'), findsOneWidget);
    expect(find.text('Replace'), findsOneWidget);
  });

  testWidgets('for a corrected time, asks about this dive alone', (
    tester,
  ) async {
    bool? result;
    await tester.pumpWidget(
      localizedMaterialApp(
        locale: const Locale('en'),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await askToReplaceWeatherForTime(context),
              child: const Text('save'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('save'));
    await tester.pumpAndSettle();
    expect(find.text('Weather for the new time?'), findsOneWidget);
    await tester.tap(find.text('Replace'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('Replace answers true', (tester) async {
    expect(
      await answer(tester, () => tester.tap(find.text('Replace'))),
      isTrue,
    );
  });

  testWidgets('Keep answers false', (tester) async {
    expect(await answer(tester, () => tester.tap(find.text('Keep'))), isFalse);
  });

  testWidgets('dismissing the question keeps the weather', (tester) async {
    expect(
      await answer(tester, () => tester.tapAt(const Offset(5, 5))),
      isFalse,
    );
  });
}
