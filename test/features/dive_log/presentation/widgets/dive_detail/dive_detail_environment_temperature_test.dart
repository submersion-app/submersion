import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_environment_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../../helpers/l10n_test_helpers.dart';

DiveProfilePoint _p(int t, double? temp) =>
    DiveProfilePoint(timestamp: t, depth: 12, temperature: temp);

/// The average and maximum water temperature on the dive page's Environment
/// card (issue #5273).
void main() {
  final dive = Dive(
    id: 'dive',
    dateTime: DateTime.utc(2026, 6, 1, 9),
    profile: [_p(0, 28), _p(60, 28), _p(120, 28)],
  );

  Future<void> pump(
    WidgetTester tester,
    Dive dive, {
    List<DiveProfilePoint>? viewed,
    AppSettings settings = const AppSettings(),
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          unitFormatterProvider.overrideWithValue(UnitFormatter(settings)),
          activeSourceProfileProvider(dive.id).overrideWith(
            (ref) => viewed == null
                ? null
                : SourceProfile(
                    sourceId: 's',
                    computerId: 'c',
                    isEdited: false,
                    points: viewed,
                  ),
          ),
        ],
        child: localizedMaterialApp(
          locale: locale,
          home: Scaffold(
            body: SingleChildScrollView(
              child: DiveEnvironmentSection(dive: dive),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('shows both under Dive Conditions from the profile alone', (
    tester,
  ) async {
    await pump(
      tester,
      dive.copyWith(profile: [_p(0, 12), _p(60, 16), _p(120, 20)]),
    );

    final heading = tester.getTopLeft(find.text('Dive Conditions')).dy;
    final average = tester.getTopLeft(find.text('Avg Water Temp')).dy;
    final maximum = tester.getTopLeft(find.text('Max Water Temp')).dy;
    expect(average, greaterThan(heading));
    expect(maximum, greaterThan(average));
    expect(find.text('16°C'), findsOneWidget);
    expect(find.text('20°C'), findsOneWidget);
  });

  testWidgets('reads the viewed source, not the merged profile', (
    tester,
  ) async {
    await pump(tester, dive, viewed: [_p(0, 12), _p(60, 16), _p(120, 20)]);

    expect(find.text('16°C'), findsOneWidget);
    expect(find.text('20°C'), findsOneWidget);
    expect(find.text('28°C'), findsNothing);
  });

  testWidgets('follows the diver\'s temperature unit', (tester) async {
    await pump(
      tester,
      dive.copyWith(profile: [_p(0, 10), _p(60, 20)]),
      settings: const AppSettings(temperatureUnit: TemperatureUnit.fahrenheit),
    );

    expect(find.text('59°F'), findsOneWidget);
    expect(find.text('68°F'), findsOneWidget);
  });

  testWidgets('neither row without a temperature in the viewed profile', (
    tester,
  ) async {
    await pump(tester, dive.copyWith(airTemp: 25), viewed: [_p(0, null)]);

    expect(find.text('Air Temp'), findsOneWidget);
    expect(find.text('Dive Conditions'), findsNothing);
    expect(find.text('Avg Water Temp'), findsNothing);
    expect(find.text('Max Water Temp'), findsNothing);
  });

  testWidgets('fits a phone width in every language', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.reset);
    for (final locale in AppLocalizations.supportedLocales) {
      await pump(tester, dive, locale: locale);
      final l10n = lookupAppLocalizations(locale);
      expect(tester.takeException(), isNull, reason: '$locale');
      expect(
        find.text(l10n.diveLog_detail_label_avgWaterTemp),
        findsOneWidget,
        reason: '$locale',
      );
    }
  });
}
