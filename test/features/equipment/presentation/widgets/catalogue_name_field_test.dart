import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/presentation/widgets/catalogue_name_field.dart';

EquipmentCatalogueRecord _r(
  String id,
  String maker,
  String model, {
  EquipmentType type = EquipmentType.computer,
}) => EquipmentCatalogueRecord(
  id: id,
  manufacturer: maker,
  model: model,
  type: type,
);

final _catalogue = EquipmentCatalogue(
  EquipmentCatalogueFile(
    format: 1,
    generatedAt: DateTime.utc(2026, 11, 27),
    records: [
      const EquipmentCatalogueRecord(
        id: 'sw-perdix-2',
        manufacturer: 'Shearwater',
        manufacturerAliases: ['Shearwater Research'],
        model: 'Perdix 2',
        type: EquipmentType.computer,
      ),
      _r('sw-perdix', 'Shearwater', 'Perdix'),
      _r('sw-teric', 'Shearwater', 'Teric'),
      _r('hw-ostc-4', 'Heinrichs Weikamp', 'OSTC 4 hwOS Sport Edition Long'),
      _r('su-d5', 'Suunto', 'D5'),
      _r('lumo-quad', 'Lumo', 'Quad', type: EquipmentType.light),
    ],
  ),
);

List<String> _brands(
  EquipmentCatalogue catalogue,
  EquipmentType type,
  Iterable<String> diverBrands,
  String typed,
) => brandSuggestions(catalogue, type, diverBrands, typed).names;

List<String> _models(
  EquipmentCatalogue catalogue,
  EquipmentType type,
  String brand,
  String typed,
) => modelSuggestions(catalogue, type, brand, typed).names;

void main() {
  group('brandSuggestions', () {
    test("the diver's own brands come first", () {
      expect(_brands(_catalogue, EquipmentType.computer, ['Sherwood'], 'sh'), [
        'Sherwood',
        'Shearwater',
      ]);
    });

    test('prefix matches before contains matches', () {
      expect(_brands(_catalogue, EquipmentType.computer, const [], 'he'), [
        'Heinrichs Weikamp',
        'Shearwater',
      ]);
    });

    test('one entry per name, the diver spelling wins', () {
      expect(
        _brands(_catalogue, EquipmentType.computer, ['shearwater'], 'shear'),
        ['shearwater'],
      );
    });

    test("a maker's other name finds its own spelling", () {
      expect(
        _brands(_catalogue, EquipmentType.computer, const [], 'research'),
        ['Shearwater'],
      );
    });

    test('nothing for a blank field or another type', () {
      expect(
        _brands(_catalogue, EquipmentType.computer, const [], ' '),
        isEmpty,
      );
      expect(
        _brands(_catalogue, EquipmentType.light, const [], 'shear'),
        isEmpty,
      );
    });
  });

  group('modelSuggestions', () {
    test('is empty with no brand', () {
      expect(_models(_catalogue, EquipmentType.computer, '', 'per'), isEmpty);
    });

    test("lists the brand's models for the type", () {
      expect(_models(_catalogue, EquipmentType.computer, 'Shearwater', 'per'), [
        'Perdix',
        'Perdix 2',
      ]);
      expect(
        _models(_catalogue, EquipmentType.light, 'Shearwater', 'per'),
        isEmpty,
      );
    });

    test('leaves out the name already typed', () {
      expect(
        _models(_catalogue, EquipmentType.computer, 'Shearwater', 'perdix 2'),
        isEmpty,
      );
    });
  });

  group('typos (issue #5770)', () {
    final catalogue = EquipmentCatalogue(
      EquipmentCatalogueFile(
        format: 1,
        generatedAt: DateTime.utc(2026, 12, 23),
        records: [
          _r('sw-perdix-2', 'Shearwater', 'Perdix 2'),
          _r('sw-perdix-ai', 'Shearwater', 'Perdix AI'),
          _r('sw-perdix', 'Shearwater', 'Perdix'),
          _r('sw-petrel', 'Shearwater', 'Petrel'),
          _r('seabob', 'SEABOB', 'F5'),
          _r('crest', 'Crest', 'CR-4', type: EquipmentType.light),
          _r('crist', 'Crist', 'Wave'),
        ],
      ),
    );
    List<String> brands(String typed, {List<String> mine = const []}) =>
        _brands(catalogue, EquipmentType.computer, mine, typed);
    List<String> models(String brand, String typed) =>
        _models(catalogue, EquipmentType.computer, brand, typed);

    test('a misspelled brand suggests the maker, also half typed', () {
      expect(brands('Shearwatr'), ['Shearwater']);
      expect(brands('Shearwt'), ['Shearwater']);
    });

    test('close spellings wait until nothing contains what is typed', () {
      expect(brands('Shea'), ['Shearwater']);
    });

    test("the diver's own misspelled brand still suggests the maker", () {
      expect(brands('Shearwatr', mine: ['Shearwatr']), ['Shearwater']);
    });

    test("the diver's own brands are found through a typo too", () {
      expect(brands('Homebuitl', mine: ['Homebuilt']), ['Homebuilt']);
    });

    test('a name typed in full suggests nothing else', () {
      expect(brands('Shearwater'), isEmpty);
      // A maker of another type, one letter from Crist.
      expect(brands('Crest'), isEmpty);
      expect(models('Shearwater', 'Perdix 2'), isEmpty);
    });

    test('a misspelled model suggests the nearest models', () {
      expect(models('Shearwater', 'Perdx 2'), ['Perdix 2']);
      expect(models('Shearwater', 'Perdx'), [
        'Perdix',
        'Perdix 2',
        'Perdix AI',
      ]);
      expect(models('Shearwater', 'Perdx 3'), isEmpty);
    });

    test('a typo in a short word of a brand suggests the maker', () {
      final makers = EquipmentCatalogue(
        EquipmentCatalogueFile(
          format: 1,
          generatedAt: DateTime.utc(2026, 12, 23),
          records: [
            _r('al-i300', 'Aqua Lung', 'i300'),
            _r('dr-nitek', 'Dive Rite', 'Nitek'),
          ],
        ),
      );
      List<String> suggested(String typed) =>
          _brands(makers, EquipmentType.computer, const [], typed);
      expect(suggested('Aqua Lng'), ['Aqua Lung']);
      expect(suggested('Dive Rie'), ['Dive Rite']);
      expect(suggested('Die Rite'), ['Dive Rite']);
      expect(suggested('Aqua Dive'), isEmpty);
    });

    test('the models of a maker only guessed at are guesses too', () {
      CatalogueSuggestions of(String brand) =>
          modelSuggestions(catalogue, EquipmentType.computer, brand, 'Pet');
      expect(of('Shearwatr').names, ['Petrel']);
      expect(of('Shearwatr').areGuesses, isTrue);
      expect(of('Shearwater').areGuesses, isFalse);
    });

    test('a misspelled brand still suggests its models', () {
      expect(models('Shearwatr', 'Pet'), ['Petrel']);
      expect(models('Shearwatr', 'Perdx 2'), ['Perdix 2']);
      expect(models('Hollis', 'Pet'), isEmpty);
    });
  });

  Future<TextEditingController> pump(
    WidgetTester tester, {
    double width = 800,
    CatalogueSuggestions Function(String typed)? suggestionsFor,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 800);
    addTearDown(tester.view.reset);
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: CatalogueNameField(
              key: const ValueKey('gear-edit-model'),
              controller: controller,
              label: 'Model',
              icon: Icons.info_outline,
              suggestionsFor:
                  suggestionsFor ??
                  (typed) => modelSuggestions(
                    _catalogue,
                    EquipmentType.computer,
                    'Shearwater',
                    typed,
                  ),
            ),
          ),
        ),
      ),
    );
    return controller;
  }

  testWidgets('picking a suggestion sets exactly the catalogue spelling', (
    tester,
  ) async {
    final controller = await pump(tester);
    await tester.enterText(find.byType(TextField), 'perdix 2x');
    await tester.enterText(find.byType(TextField), 'per');
    await tester.pumpAndSettle();
    expect(find.text('Perdix 2'), findsOneWidget);
    await tester.tap(find.text('Perdix 2'));
    await tester.pumpAndSettle();
    expect(controller.text, 'Perdix 2');
  });

  Future<void> submit(WidgetTester tester) async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  testWidgets('Enter keeps a name that is only close to a suggestion '
      '(issue #5770)', (tester) async {
    final controller = await pump(tester);
    await tester.enterText(find.byType(TextField), 'Terik');
    await tester.pumpAndSettle();
    expect(find.text('Teric'), findsOneWidget);
    await submit(tester);
    expect(controller.text, 'Terik');
  });

  testWidgets('Enter takes a close suggestion the arrow keys chose '
      '(issue #5770)', (tester) async {
    final controller = await pump(tester);
    await tester.enterText(find.byType(TextField), 'Terik');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await submit(tester);
    expect(controller.text, 'Teric');
  });

  testWidgets('an arrow key pressed before more typing chooses nothing '
      '(issue #5770)', (tester) async {
    final controller = await pump(tester);
    await tester.enterText(find.byType(TextField), 'Teri');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.enterText(find.byType(TextField), 'Terik');
    await tester.pumpAndSettle();
    await submit(tester);
    expect(controller.text, 'Terik');
  });

  testWidgets('Enter keeps a model whose brand is only close to a maker '
      '(issue #5770)', (tester) async {
    final controller = await pump(
      tester,
      suggestionsFor: (typed) => modelSuggestions(
        _catalogue,
        EquipmentType.computer,
        'Shearwatr',
        typed,
      ),
    );
    await tester.enterText(find.byType(TextField), 'Per');
    await tester.pumpAndSettle();
    expect(find.text('Perdix'), findsOneWidget);
    await submit(tester);
    expect(controller.text, 'Per');
  });

  testWidgets('selecting text with Shift and an arrow key chooses nothing '
      '(issue #5770)', (tester) async {
    final controller = await pump(tester);
    await tester.enterText(find.byType(TextField), 'Terik');
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    await submit(tester);
    expect(controller.text, 'Terik');
  });

  for (final (platform, modifier) in [
    (TargetPlatform.macOS, LogicalKeyboardKey.metaLeft),
    (TargetPlatform.windows, LogicalKeyboardKey.controlLeft),
  ]) {
    testWidgets('Enter takes the last close suggestion jumped to on '
        '${platform.name} (issue #5770)', (tester) async {
      final controller = await pump(
        tester,
        suggestionsFor: (_) =>
            (names: ['Teric', 'Terica', 'Tericas'], areGuesses: true),
      );
      await tester.enterText(find.byType(TextField), 'Terik');
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
      await submit(tester);
      expect(controller.text, 'Tericas');
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('moving the caret keeps what the arrow keys chose '
      '(issue #5770)', (tester) async {
    final controller = await pump(tester);
    await tester.enterText(find.byType(TextField), 'Terik');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    controller.selection = const TextSelection.collapsed(offset: 2);
    await tester.pumpAndSettle();
    await submit(tester);
    expect(controller.text, 'Teric');
  });

  testWidgets('a list that was a guess stays one when only the caret moves '
      '(issue #5770)', (tester) async {
    var areGuesses = true;
    final controller = await pump(
      tester,
      suggestionsFor: (_) => (names: ['Teric'], areGuesses: areGuesses),
    );
    await tester.enterText(find.byType(TextField), 'Terik');
    await tester.pumpAndSettle();
    // The brand changed since, but the names on screen are the old ones.
    areGuesses = false;
    controller.selection = const TextSelection.collapsed(offset: 2);
    await tester.pumpAndSettle();
    await submit(tester);
    expect(controller.text, 'Terik');
  });

  testWidgets('a name typed again after a pick is judged afresh '
      '(issue #5770)', (tester) async {
    final controller = await pump(tester);
    await tester.enterText(find.byType(TextField), 'Terik');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await submit(tester);
    expect(controller.text, 'Teric');
    await tester.enterText(find.byType(TextField), 'Terik');
    await tester.pumpAndSettle();
    await submit(tester);
    expect(controller.text, 'Terik');
  });

  testWidgets('Enter still takes a suggestion that holds what is typed', (
    tester,
  ) async {
    final controller = await pump(tester);
    await tester.enterText(find.byType(TextField), 'ter');
    await tester.pumpAndSettle();
    await submit(tester);
    expect(controller.text, 'Teric');
  });

  testWidgets('typing free text is kept', (tester) async {
    final controller = await pump(tester);
    await tester.enterText(find.byType(TextField), 'My own model');
    await tester.pumpAndSettle();
    expect(controller.text, 'My own model');
    expect(find.text('Perdix'), findsNothing);
  });

  testWidgets('at 360 px a long model name wraps without overflow', (
    tester,
  ) async {
    await pump(
      tester,
      width: 360,
      suggestionsFor: (typed) => modelSuggestions(
        _catalogue,
        EquipmentType.computer,
        'Heinrichs Weikamp',
        typed,
      ),
    );
    await tester.enterText(find.byType(TextField), 'ostc');
    await tester.pumpAndSettle();
    expect(find.text('OSTC 4 hwOS Sport Edition Long'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no suggestions show from an empty catalogue', (tester) async {
    await pump(
      tester,
      suggestionsFor: (typed) => modelSuggestions(
        EquipmentCatalogue.empty,
        EquipmentType.computer,
        'Shearwater',
        typed,
      ),
    );
    await tester.enterText(find.byType(TextField), 'per');
    await tester.pumpAndSettle();
    expect(find.text('Perdix'), findsNothing);
  });

  testWidgets('at most eight suggestions show', (tester) async {
    await pump(
      tester,
      suggestionsFor: (_) =>
          (names: [for (var i = 0; i < 20; i++) 'Model $i'], areGuesses: false),
    );
    await tester.enterText(find.byType(TextField), 'model');
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.text('Model 7'), findsOneWidget);
    expect(find.text('Model 8'), findsNothing);
  });
}
