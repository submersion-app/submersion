import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/rendering.dart';
import 'package:submersion/features/unit_converter/domain/converter_category.dart';
import 'package:submersion/features/unit_converter/presentation/pages/unit_converter_page.dart';
import 'package:submersion/features/unit_converter/presentation/providers/unit_converter_providers.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/converter_category_grid.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';

/// Opens the converter on [category] at [size], in [locale].
Future<void> _open(
  WidgetTester tester,
  ConverterCategory category, {
  required Size size,
  Locale locale = const Locale('en'),
  bool embedded = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final overrides = await getBaseOverrides();
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(kUnitConverterCategoryPrefKey, category.id);
  await tester.pumpWidget(
    testApp(
      locale: locale,
      overrides: overrides,
      child: UnitConverterPage(embedded: embedded),
    ),
  );
  await tester.pumpAndSettle();
}

/// Types [text] into the first text field labelled [unit].
Future<void> _type(WidgetTester tester, String unit, String text) async {
  await tester.enterText(find.widgetWithText(TextField, unit).first, text);
  await tester.pump();
}

void main() {
  group('German at phone width with doubled text', () {
    for (final category in ConverterCategory.values) {
      testWidgets(category.name, (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        await _open(
          tester,
          category,
          size: const Size(360, 780),
          locale: const Locale('de'),
        );

        expect(tester.takeException(), isNull);
      });
    }
  });

  group('desktop detail pane', () {
    for (final category in ConverterCategory.values) {
      testWidgets(category.name, (tester) async {
        await _open(
          tester,
          category,
          size: const Size(1400, 900),
          embedded: true,
        );

        expect(tester.takeException(), isNull);
      });
    }
  });

  group('extreme values at phone width', () {
    testWidgets('6000 m of altitude', (tester) async {
      await _open(
        tester,
        ConverterCategory.altitude,
        size: const Size(360, 780),
      );
      await _type(tester, 'm', '6000');
      expect(tester.takeException(), isNull);
      expect(find.text('19685'), findsOneWidget);
    });

    testWidgets('300 bar', (tester) async {
      await _open(
        tester,
        ConverterCategory.pressure,
        size: const Size(360, 780),
      );
      await _type(tester, 'bar', '300');
      expect(tester.takeException(), isNull);
      expect(find.text('4351'), findsOneWidget);
    });

    testWidgets('a 50 L twinset at 300 bar', (tester) async {
      await _open(
        tester,
        ConverterCategory.cylinder,
        size: const Size(360, 780),
      );
      await _type(tester, 'bar', '300');
      await _type(tester, 'L', '50');
      expect(tester.takeException(), isNull);
      expect(find.text('529.7'), findsOneWidget);
    });

    testWidgets('a tiny 0.4 cuft/min RMV', (tester) async {
      await _open(tester, ConverterCategory.sacRmv, size: const Size(360, 780));
      await _type(tester, 'cuft/min', '0.4');
      expect(tester.takeException(), isNull);
      expect(find.text('11.3'), findsOneWidget);
    });
  });

  group('review fixes', () {
    testWidgets('German markers and errors wrap rather than clip at 2x', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(
        tester,
        ConverterCategory.sacRmv,
        size: const Size(360, 1600),
        locale: const Locale('de'),
      );
      await _type(tester, 'L/min', '-1');

      for (final text in ['Deine Einheit', 'Gib null oder mehr ein']) {
        expect(find.text(text), findsWidgets, reason: text);
        for (final e in find.text(text).evaluate()) {
          final paragraph = e.renderObject! as RenderParagraph;
          expect(paragraph.didExceedMaxLines, isFalse, reason: text);
        }
      }
    });

    testWidgets('every category is in view on a phone without scrolling', (
      tester,
    ) async {
      await _open(tester, ConverterCategory.sacRmv, size: const Size(360, 780));

      expect(
        find.byWidgetPredicate(
          (w) =>
              w is SingleChildScrollView &&
              w.scrollDirection == Axis.horizontal,
        ),
        findsNothing,
      );
      expect(find.byType(ConverterCategoryTile), findsNWidgets(9));
      for (final e in find.byType(ConverterCategoryTile).evaluate()) {
        final rect = tester.getRect(find.byWidget(e.widget));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(360));
        expect(rect.bottom, lessThanOrEqualTo(780));
      }
    });

    testWidgets('fields keep a readable width in a wide pane', (tester) async {
      await _open(
        tester,
        ConverterCategory.pressure,
        size: const Size(1400, 900),
        embedded: true,
      );

      final field = tester.getSize(find.widgetWithText(TextField, 'bar'));
      expect(field.width, lessThanOrEqualTo(kUnitConverterMaxBodyWidth));
    });
  });

  group('tile grid range', () {
    testWidgets('German tile names wrap rather than clip at 2x on a phone', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(
        tester,
        ConverterCategory.pressure,
        size: const Size(360, 780),
        locale: const Locale('de'),
      );

      expect(tester.takeException(), isNull);
      final tiles = find.byType(ConverterCategoryTile);
      for (final tile in tiles.evaluate()) {
        final tileRect = tester.getRect(find.byWidget(tile.widget));
        final name = find.descendant(
          of: find.byWidget(tile.widget),
          matching: find.byType(Text),
        );
        final paragraph = name.evaluate().single.renderObject!;
        expect((paragraph as RenderParagraph).didExceedMaxLines, isFalse);
        final nameRect = tester.getRect(name);
        expect(tileRect.contains(nameRect.topLeft), isTrue);
        expect(tileRect.contains(nameRect.bottomRight), isTrue);
      }
    });

    testWidgets('desktop keeps the grid inside the reading width', (
      tester,
    ) async {
      await _open(
        tester,
        ConverterCategory.pressure,
        size: const Size(1600, 1000),
        embedded: true,
      );

      final grid = tester.getSize(find.byType(ConverterCategoryGrid));
      expect(grid.width, lessThanOrEqualTo(kUnitConverterMaxBodyWidth));
    });
  });
}
