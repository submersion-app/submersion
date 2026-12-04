import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_weight_field.dart';

import '../../../../helpers/test_app.dart';

/// A weight the diver can type (issue #5249).
void main() {
  const metric = UnitFormatter(AppSettings());
  const imperial = UnitFormatter(AppSettings(weightUnit: WeightUnit.pounds));

  String? previousLocale;
  setUp(() => previousLocale = Intl.defaultLocale);
  tearDown(() => Intl.defaultLocale = previousLocale);

  late List<double> reported;

  Widget host(double kg, UnitFormatter units, {Locale? locale}) => testApp(
    locale: locale ?? const Locale('en'),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TrimWeightField(kg: kg, units: units, onChanged: reported.add),
          // Somewhere else to put the focus.
          const SizedBox(width: 120, child: TextField()),
        ],
      ),
    ),
  );

  Future<void> pump(
    WidgetTester tester,
    double kg, {
    UnitFormatter units = metric,
    Locale? locale,
  }) async {
    reported = [];
    await tester.pumpWidget(host(kg, units, locale: locale));
    await tester.pumpAndSettle();
  }

  Finder field() => find.descendant(
    of: find.byType(TrimWeightField),
    matching: find.byType(EditableText),
  );
  String text(WidgetTester tester) =>
      tester.widget<EditableText>(field()).controller.text;

  testWidgets('shows the weight to one decimal in the diver unit', (
    tester,
  ) async {
    await pump(tester, 2);
    expect(text(tester), '2.0');
    expect(find.text('kg'), findsOneWidget);
    await pump(tester, 2, units: imperial);
    expect(text(tester), '4.4');
    expect(find.text('lbs'), findsOneWidget);
  });

  testWidgets('every valid keystroke reports kilograms', (tester) async {
    await pump(tester, 2, units: imperial);
    await tester.enterText(field(), '4');
    await tester.enterText(field(), '4.5');
    expect(reported, hasLength(2));
    expect(reported.first, closeTo(1.814, 1e-3));
    expect(reported.last, closeTo(2.041, 1e-3));
  });

  testWidgets('a decimal comma is read in a comma locale', (tester) async {
    Intl.defaultLocale = 'de';
    await pump(tester, 2, locale: const Locale('de'));
    expect(text(tester), '2,0');
    await tester.enterText(field(), '4,5');
    expect(reported.single, closeTo(4.5, 1e-9));
  });

  testWidgets('text that does not parse reports nothing and marks an error', (
    tester,
  ) async {
    await pump(tester, 2);
    for (final bad in ['', '-', '4..5']) {
      await tester.enterText(field(), bad);
      await tester.pump();
      expect(reported, isEmpty, reason: '"$bad"');
    }
    final decoration = tester
        .widget<InputDecorator>(
          find.descendant(
            of: find.byType(TrimWeightField),
            matching: find.byType(InputDecorator),
          ),
        )
        .decoration;
    expect(decoration.errorText ?? decoration.error, isNotNull);
  });

  testWidgets('leaving the field restores the last valid text', (tester) async {
    await pump(tester, 2);
    await tester.enterText(field(), '');
    await tester.pump();
    await tester.tap(find.byType(TextField).last);
    await tester.pumpAndSettle();
    expect(text(tester), '2.0');
  });

  testWidgets('a negative or over 50 kg entry is refused', (tester) async {
    await pump(tester, 2);
    for (final bad in ['-1', '50.1', '500']) {
      await tester.enterText(field(), bad);
      await tester.pump();
    }
    expect(reported, isEmpty);
    await tester.enterText(field(), '50');
    expect(reported.single, 50);

    await pump(tester, 2, units: imperial);
    await tester.enterText(field(), '111');
    expect(reported, isEmpty);
    await tester.enterText(field(), '110');
    expect(reported.single, closeTo(49.9, 0.05));
  });

  testWidgets('a new weight from outside updates the text', (tester) async {
    await pump(tester, 2);
    await tester.pumpWidget(host(3, metric));
    await tester.pump();
    expect(text(tester), '3.0');
  });

  testWidgets(
    'typing is not overwritten while the text already means that weight',
    (tester) async {
      await pump(tester, 2);
      await tester.tap(field());
      await tester.enterText(field(), '4.');
      expect(reported.single, 4);
      // The host takes the 4 and rebuilds with it.
      await tester.pumpWidget(host(4, metric));
      await tester.pump();
      expect(text(tester), '4.');
    },
  );

  testWidgets('it is no wider than its width', (tester) async {
    await pump(tester, 12.5, units: imperial);
    expect(
      tester.getSize(find.byType(TrimWeightField)).width,
      lessThanOrEqualTo(TrimWeightField.width),
    );
  });

  testWidgets('its label names what it sets', (tester) async {
    reported = [];
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Center(
          child: TrimWeightField(
            kg: 2,
            units: metric,
            onChanged: reported.add,
            label: 'Weight',
          ),
        ),
      ),
    );
    expect(find.text('Weight'), findsOneWidget);
  });

  group('at large text (issue #5249)', () {
    // A real font, so a width is a width; named for this file alone, as the
    // engine cannot unload a font.
    const family = 'TrimWeightFieldTestRoboto';
    setUpAll(() async {
      final bytes = ByteData.sublistView(
        await File(
          p.join(_materialFontsDir(), 'Roboto-Regular.ttf'),
        ).readAsBytes(),
      );
      await (FontLoader(family)..addFont(Future.value(bytes))).load();
    });

    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('a 10.4 lbs weight shows whole at ${scale}x', (tester) async {
        reported = [];
        await tester.pumpWidget(
          testApp(
            locale: const Locale('en'),
            child: Theme(
              data: ThemeData(fontFamily: family),
              child: MediaQuery.withClampedTextScaling(
                minScaleFactor: scale,
                maxScaleFactor: scale,
                child: Center(
                  child: TrimWeightField(
                    kg: 10.4 / 2.20462262,
                    units: imperial,
                    onChanged: reported.add,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(text(tester), '10.4');
        final inner = tester.state<ScrollableState>(
          find.descendant(
            of: find.byType(TrimWeightField),
            matching: find.byType(Scrollable),
          ),
        );
        expect(inner.position.maxScrollExtent, 0, reason: '${scale}x');
      });
    }
  });
}

/// The Flutter SDK's bundled Material fonts.
String _materialFontsDir() {
  String fontsUnder(String root) =>
      p.join(root, 'bin', 'cache', 'artifacts', 'material_fonts');
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) return fontsUnder(root);
  var dir = p.dirname(Platform.resolvedExecutable);
  while (p.dirname(dir) != dir) {
    if (Directory(fontsUnder(dir)).existsSync()) return fontsUnder(dir);
    dir = p.dirname(dir);
  }
  throw StateError('No Flutter SDK above ${Platform.resolvedExecutable}');
}
