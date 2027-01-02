import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_layout.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_environment_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../../../../../helpers/l10n_test_helpers.dart';
import '../../../../../helpers/material_fonts.dart';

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

  // A real font, as the test font's square glyphs are far wider than text.
  // The engine cannot unload a font, so the family is named for this file
  // alone. Read here: file reads in a testWidgets body deadlock.
  const fontFamily = 'EnvironmentCardRoboto';
  setUpAll(
    () => (FontLoader(
      fontFamily,
    )..addFont(materialFont('Roboto-Regular'))).load(),
  );

  // A minute each at 12, 16 and 20 degrees.
  final rising = [_p(0, 12), _p(60, 16), _p(120, 20), _p(180, 20)];

  Future<void> pump(
    WidgetTester tester,
    Dive dive, {
    List<DiveProfilePoint>? viewed,
    AppSettings settings = const AppSettings(),
    Locale locale = const Locale('en'),
    bool loading = false,
    RecordEditController<Dive>? controller,
    bool onPage = false,
  }) async {
    final Widget section = onPage
        ? Theme(
            data: ThemeData(fontFamily: fontFamily),
            child: Padding(
              padding: EdgeInsets.all(DiveDetailLayout.detailed.pagePadding),
              child: DiveEnvironmentSection(dive: dive),
            ),
          )
        : DiveEnvironmentSection(dive: dive);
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
                    isLoading: loading,
                  ),
          ),
        ],
        child: localizedMaterialApp(
          locale: locale,
          home: Scaffold(
            body: SingleChildScrollView(
              child: controller == null
                  ? section
                  : RecordEditScope<Dive>(
                      controller: controller,
                      child: section,
                    ),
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
      await pump(tester, dive.copyWith(profile: rising));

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
      dive.copyWith(profile: rising),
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
    await pump(tester, dive, viewed: rising);

    expect(find.text('20°C / 12°C / 16°C'), findsOneWidget);
    expect(find.textContaining('28°C'), findsNothing);
  });

  testWidgets('keeps the row while the viewed source loads', (tester) async {
    await pump(tester, dive, viewed: const [], loading: true);

    expect(find.text('28°C / 28°C / 28°C'), findsOneWidget);
  });

  testWidgets('keeps its rows while an editor is open', (tester) async {
    // Switching to a computer without temperatures must not take the row off
    // the page under an open editor, nor one with them bring it in.
    for (final (before, after, held) in [
      (rising, [_p(0, null)], '--'),
      ([_p(0, null)], rising, null),
    ]) {
      final logged = dive.copyWith(airTemp: 25);
      final controller = RecordEditController<Dive>(onSave: (_) async {})
        ..unlock(logged)
        ..openCard('details');
      addTearDown(controller.dispose);
      final row = find.text('Water Temp\n(max/min/avg)');

      await pump(tester, logged, viewed: before, controller: controller);
      await tester.pumpWidget(const SizedBox.shrink());
      await pump(tester, logged, viewed: after, controller: controller);
      expect(row, held == null ? findsNothing : findsOneWidget);
      if (held != null) expect(find.text(held), findsOneWidget);

      controller.closeCard('details');
      await tester.pump();
      expect(row, held == null ? findsOneWidget : findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('follows the diver\'s temperature unit', (tester) async {
    await pump(
      tester,
      dive.copyWith(profile: [_p(0, 10), _p(60, 20), _p(120, 20)]),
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

  // The widest values: three digits and a decimal in Fahrenheit, with the
  // room a 320 px phone leaves them under the page's own padding.
  for (final scale in [1.0, 2.0]) {
    testWidgets('keeps the three on one line on a narrow phone in every '
        'language at text size $scale', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 1600);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final locale in AppLocalizations.supportedLocales) {
        await pump(
          tester,
          dive.copyWith(
            profile: [_p(0, 38.2), _p(60, 38.3), _p(120, 38.4), _p(180, 38.4)],
          ),
          locale: locale,
          settings: const AppSettings(
            temperatureUnit: TemperatureUnit.fahrenheit,
          ),
          onPage: true,
        );
        final l10n = lookupAppLocalizations(locale);
        expect(tester.takeException(), isNull, reason: '$locale');
        expect(
          find.text(l10n.diveLog_detail_label_waterTempMaxMinAvg),
          findsOneWidget,
          reason: '$locale',
        );

        final value = tester.renderObject<RenderParagraph>(
          find.textContaining('101.1°F'),
        );
        final lines = {
          for (final box in value.getBoxesForSelection(
            TextSelection(
              baseOffset: 0,
              extentOffset: value.text.toPlainText().length,
            ),
          ))
            box.top.round(),
        };
        expect(lines, hasLength(1), reason: '$locale');
        final shown = tester.getRect(find.textContaining('101.1°F'));
        final card = tester.getRect(find.byType(Card));
        expect(shown.left, greaterThanOrEqualTo(card.left), reason: '$locale');
        expect(shown.right, lessThanOrEqualTo(card.right), reason: '$locale');
      }
    });
  }
}
