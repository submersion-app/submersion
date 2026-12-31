import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/rendering.dart';
import 'package:submersion/features/unit_converter/domain/converter_category.dart';
import 'package:submersion/features/unit_converter/presentation/pages/unit_converter_page.dart';
import 'package:submersion/features/unit_converter/presentation/providers/unit_converter_providers.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/converter_category_grid.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/converter_number_field.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/cylinder_converter.dart';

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
  await tester.enterText(
    find
        .descendant(
          of: find.widgetWithText(ConverterNumberField, unit),
          matching: find.byType(TextField),
        )
        .first,
    text,
  );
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

      final field = tester.getSize(
        find.widgetWithText(ConverterNumberField, 'bar'),
      );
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

  group('redesign review fixes', () {
    Future<void> scaled(WidgetTester tester, double scale) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }

    for (final (label, size, locale, scale) in [
      ('German at 2x on a 360 px phone', const Size(360, 900), 'de', 2.0),
      ('English on a 412 px phone', const Size(412, 900), 'en', 1.0),
      ('French on a 412 px phone', const Size(412, 900), 'fr', 1.0),
    ]) {
      testWidgets('a card label never covers its figure: $label', (
        tester,
      ) async {
        await scaled(tester, scale);
        await _open(
          tester,
          ConverterCategory.cylinder,
          size: size,
          locale: Locale(locale),
        );

        for (final card in find.byType(ConverterNumberField).evaluate()) {
          final inCard = find.byWidget(card.widget);
          final labelRect = tester.getRect(
            find.descendant(of: inCard, matching: find.byType(Wrap)).first,
          );
          final figure = tester.getRect(
            find.descendant(of: inCard, matching: find.byType(EditableText)),
          );
          expect(labelRect.bottom, lessThanOrEqualTo(figure.top + 0.5));
        }
      });
    }

    testWidgets('the cylinder sheet scrolls to Custom at 2x in German', (
      tester,
    ) async {
      await scaled(tester, 2);
      await _open(
        tester,
        ConverterCategory.sacRmv,
        size: const Size(360, 780),
        locale: const Locale('de'),
      );

      final change = find.widgetWithText(TextButton, 'Ändern');
      await tester.ensureVisible(change);
      await tester.pumpAndSettle();
      await tester.tap(change);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final custom = find.widgetWithText(ChoiceChip, 'Eigene');
      await tester.ensureVisible(custom);
      await tester.pumpAndSettle();
      await tester.tap(custom);
      await tester.pumpAndSettle();

      expect(find.text('Gemessen an Eigene'), findsOneWidget);
    });

    testWidgets('a nonlinear text scaler never breaks a name mid-word', (
      tester,
    ) async {
      // Android 14 and later: small text doubles, sizes near 100 barely grow.
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const _NonlinearScaler()),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: ConverterCategoryGrid(
                  selected: ConverterCategory.depth,
                  onSelected: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final tile in find.byType(ConverterCategoryTile).evaluate()) {
        final paragraph =
            find
                    .descendant(
                      of: find.byWidget(tile.widget),
                      matching: find.byType(Text),
                    )
                    .evaluate()
                    .single
                    .renderObject!
                as RenderParagraph;
        final plain = paragraph.text.toPlainText();
        final lines = paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: plain.length),
            )
            .map((box) => box.top.round())
            .toSet()
            .length;
        expect(
          lines,
          lessThanOrEqualTo(plain.split(' ').length),
          reason: plain,
        );
      }
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets('no German tile name breaks inside a word at ${scale}x', (
        tester,
      ) async {
        await scaled(tester, scale);
        await _open(
          tester,
          ConverterCategory.depth,
          size: const Size(360, 780),
          locale: const Locale('de'),
        );

        for (final tile in find.byType(ConverterCategoryTile).evaluate()) {
          final text = find.descendant(
            of: find.byWidget(tile.widget),
            matching: find.byType(Text),
          );
          final paragraph =
              text.evaluate().single.renderObject! as RenderParagraph;
          final words = (paragraph.text.toPlainText()).split(' ').length;
          final plain = paragraph.text.toPlainText();
          final lines = paragraph
              .getBoxesForSelection(
                TextSelection(baseOffset: 0, extentOffset: plain.length),
              )
              .map((box) => box.top.round())
              .toSet()
              .length;
          expect(lines, lessThanOrEqualTo(words), reason: plain);
        }
      });
    }

    testWidgets('one-per-row tiles keep a 48 px tap target', (tester) async {
      await scaled(tester, 2);
      await _open(
        tester,
        ConverterCategory.depth,
        size: const Size(360, 780),
        locale: const Locale('de'),
      );

      for (final tile in find.byType(ConverterCategoryTile).evaluate()) {
        expect(
          tester.getSize(find.byWidget(tile.widget)).height,
          greaterThanOrEqualTo(kMinInteractiveDimension),
        );
      }
    });

    testWidgets('a sheet pick after the converter closed does not throw', (
      tester,
    ) async {
      await _open(
        tester,
        ConverterCategory.sacRmv,
        size: const Size(800, 1600),
      );
      await tester.tap(find.widgetWithText(TextButton, 'Change'));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(UnitConverterPage)),
      );
      await container
          .read(unitConverterCategoryProvider.notifier)
          .select(ConverterCategory.pressure);
      await tester.pump();
      await tester.tap(find.widgetWithText(ChoiceChip, 'HP100'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group('third review fixes', () {
    /// How many lines the name of each tile in view takes, against how many
    /// words it has: more lines than words means a word was broken.
    void expectNoBrokenWord(WidgetTester tester) {
      for (final tile in find.byType(ConverterCategoryTile).evaluate()) {
        final paragraph =
            find
                    .descendant(
                      of: find.byWidget(tile.widget),
                      matching: find.byType(Text),
                    )
                    .evaluate()
                    .single
                    .renderObject!
                as RenderParagraph;
        final plain = paragraph.text.toPlainText();
        final lines = paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: plain.length),
            )
            .map((box) => box.top.round())
            .toSet()
            .length;
        expect(
          lines,
          lessThanOrEqualTo(plain.split(' ').length),
          reason: plain,
        );
      }
    }

    testWidgets('one column keeps the icon above a name too long beside it', (
      tester,
    ) async {
      // Wide enough for "Temperature" under its icon, too narrow for two
      // columns, and too narrow for it beside the icon.
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 170,
                child: ConverterCategoryGrid(
                  selected: ConverterCategory.depth,
                  onSelected: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expectNoBrokenWord(tester);
    });

    testWidgets('a nonlinear text scaler stacks a pair its labels outgrow', (
      tester,
    ) async {
      // Android 14 and later: the labels nearly double while a width near
      // 160 scaled like a font would barely grow, leaving the pair side by
      // side in cards too narrow for them.
      tester.view.physicalSize = const Size(412, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: overrides,
          child: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const _NonlinearScaler()),
              child: const SingleChildScrollView(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CylinderConverter(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final water = tester.getRect(
        find.widgetWithText(ConverterNumberField, 'L'),
      );
      final cuft = tester.getRect(
        find.widgetWithText(ConverterNumberField, 'cuft'),
      );
      expect(cuft.top, greaterThan(water.bottom));
    });
  });
}

/// Android 14's large-text curve in miniature: 2x at body sizes, fading to
/// 1x by 100, so a layout width scaled like a font barely moves.
class _NonlinearScaler extends TextScaler {
  const _NonlinearScaler();

  @override
  double scale(double fontSize) =>
      fontSize >= 100 ? fontSize : fontSize * (2 - fontSize / 100);

  @override
  double get textScaleFactor => 2;
}
