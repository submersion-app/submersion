import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

/// The maximum, minimum and average water temperature on the dive page's Environment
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

  testWidgets(
    'shows all three on one line under Dive Conditions from the profile alone',
    (tester) async {
      await pump(
        tester,
        dive.copyWith(profile: [_p(0, 12), _p(60, 16), _p(120, 20)]),
      );

      final heading = tester.getTopLeft(find.text('Dive Conditions')).dy;
      final row = tester.getTopLeft(find.text('Water Temp\n(max/min/avg)')).dy;
      expect(row, greaterThan(heading));
      expect(find.text('20°C / 12°C / 16°C'), findsOneWidget);
    },
  );

  testWidgets('runs in the order of the label in right-to-left text', (
    tester,
  ) async {
    await pump(
      tester,
      dive.copyWith(profile: [_p(0, 12), _p(60, 16), _p(120, 20)]),
      locale: const Locale('ar'),
    );

    final paragraph = tester.renderObject<RenderParagraph>(
      find.textContaining('12°C'),
    );
    double left(String value) {
      final start = paragraph.text.toPlainText().indexOf(value);
      return paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: start + 2),
          )
          .first
          .left;
    }

    // Read from the right: maximum, minimum, average.
    expect(left('20'), greaterThan(left('12')));
    expect(left('12'), greaterThan(left('16')));
  });

  testWidgets('reads the viewed source, not the merged profile', (
    tester,
  ) async {
    await pump(tester, dive, viewed: [_p(0, 12), _p(60, 16), _p(120, 20)]);

    expect(find.text('20°C / 12°C / 16°C'), findsOneWidget);
    expect(find.textContaining('28°C'), findsNothing);
  });

  testWidgets('follows the diver\'s temperature unit', (tester) async {
    await pump(
      tester,
      dive.copyWith(profile: [_p(0, 10), _p(60, 20)]),
      settings: const AppSettings(temperatureUnit: TemperatureUnit.fahrenheit),
    );

    expect(find.text('68°F / 50°F / 59°F'), findsOneWidget);
  });

  testWidgets('no row without a temperature in the viewed profile', (
    tester,
  ) async {
    await pump(tester, dive.copyWith(airTemp: 25), viewed: [_p(0, null)]);

    expect(find.text('Air Temp'), findsOneWidget);
    expect(find.text('Dive Conditions'), findsNothing);
    expect(find.text('Water Temp\n(max/min/avg)'), findsNothing);
  });

  testWidgets('fits a phone width in every language', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.reset);
    for (final locale in AppLocalizations.supportedLocales) {
      // The widest values: three digits and a decimal in Fahrenheit.
      await pump(
        tester,
        dive.copyWith(profile: [_p(0, 38.2), _p(60, 38.3), _p(120, 38.4)]),
        locale: locale,
        settings: const AppSettings(
          temperatureUnit: TemperatureUnit.fahrenheit,
        ),
      );
      final l10n = lookupAppLocalizations(locale);
      expect(tester.takeException(), isNull, reason: '$locale');
      expect(
        find.text(l10n.diveLog_detail_label_waterTempMaxMinAvg),
        findsOneWidget,
        reason: '$locale',
      );
    }
  });
}
