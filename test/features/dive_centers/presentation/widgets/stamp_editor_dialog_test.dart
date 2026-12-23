import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/features/dive_centers/domain/services/stamp_vectorizer.dart';
import 'package:submersion/features/dive_centers/domain/value_objects/stamp_svg.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/stamp_editor_dialog.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

const _svg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
    '<path d="M0 0L10 0L10 10Z" fill="#2a3f9c" fill-rule="evenodd"/></svg>';

final Uint8List _photo = Uint8List.fromList(
  img.encodePng(img.Image(width: 8, height: 8)),
);

/// Records each trace request and answers with [outcome].
class _FakeTracer {
  StampVectorOutcome? outcome;
  final adjusts = <double>[];
  final removes = <bool>[];

  /// Keeps a trace running until completed.
  Completer<void>? hold;

  /// Paper lines the traced photo is said to hold.
  int paperLines = 0;

  Future<StampVectorOutcome> call(
    Uint8List photo, {
    double inkAdjust = 0,
    int? inkOverride,
    bool removePaperLines = true,
  }) async {
    adjusts.add(inkAdjust);
    removes.add(removePaperLines);
    await hold?.future;
    return outcome ??
        StampVectorized(
          stamp: StampSvg.parse(_svg)!,
          detectedInk: 0xFF2A3F9C,
          paperLines: paperLines,
        );
  }
}

void main() {
  late _FakeTracer tracer;
  String? saved;
  var closed = false;

  setUp(() {
    tracer = _FakeTracer();
    saved = null;
    closed = false;
  });

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1200, 900),
    ThemeData? theme,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              saved = await showStampEditorDialog(
                context: context,
                photo: _photo,
                vectorize: tracer.call,
              );
              closed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('traces the photo on open and shows photo and stamp', (
    tester,
  ) async {
    await open(tester);

    expect(tracer.adjusts, [0]);
    expect(find.text('Adjust Stamp'), findsOneWidget);
    expect(find.text('Photo'), findsOneWidget);
    expect(find.text('Traced stamp'), findsOneWidget);
    expect(find.byKey(StampEditorDialog.tracedKey), findsOneWidget);
  });

  testWidgets('dragging the ink slider traces once, after it settles', (
    tester,
  ) async {
    await open(tester);

    final slider = find.byKey(StampEditorDialog.inkSliderKey);
    // Several steps of one drag, closer together than the trace delay.
    for (final value in [0.25, 0.5, 0.75]) {
      tester.widget<Slider>(slider).onChanged!(value);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(StampEditorDialog.traceDelay);
    await tester.pumpAndSettle();

    expect(tracer.adjusts, hasLength(2));
    expect(tester.widget<Slider>(slider).value, 0.75);
    expect(tracer.adjusts.last, 0.75);
  });

  testWidgets('Save waits from the first move of the ink slider, also while '
      'an older trace ends', (tester) async {
    await open(tester);
    final slider = find.byKey(StampEditorDialog.inkSliderKey);
    bool canSave() =>
        tester
            .widget<FilledButton>(find.byKey(StampEditorDialog.saveKey))
            .onPressed !=
        null;
    expect(canSave(), isTrue);

    tester.widget<Slider>(slider).onChanged!(0.5);
    await tester.pump();
    expect(canSave(), isFalse, reason: 'the stamp shown is the old one');

    final older = tracer.hold = Completer<void>();
    await tester.pump(StampEditorDialog.traceDelay);
    expect(tracer.adjusts, [0, 0.5]);
    tester.widget<Slider>(slider).onChanged!(1);
    tracer.hold = null;
    older.complete();
    await tester.pump();
    expect(canSave(), isFalse, reason: 'the older trace is not for 1');

    await tester.pump(StampEditorDialog.traceDelay);
    await tester.pumpAndSettle();
    expect(tracer.adjusts, [0, 0.5, 1]);
    expect(canSave(), isTrue);
  });

  testWidgets('a trace that blocks the page starts after the busy sign is '
      'drawn', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: StampEditorDialog(
          photo: _photo,
          vectorize: tracer.call,
          traceBlocksUi: true,
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tracer.adjusts, isEmpty);

    await tester.pump(StampEditorDialog.paintPause);
    await tester.pumpAndSettle();

    expect(tracer.adjusts, [0]);
    expect(find.byKey(StampEditorDialog.tracedKey), findsOneWidget);
  });

  testWidgets('a photo without paper lines has no paper lines switch', (
    tester,
  ) async {
    await open(tester);

    expect(find.byKey(StampEditorDialog.paperLinesKey), findsNothing);
    expect(tracer.removes, [true]);
  });

  testWidgets('paper lines: the switch is on, turning it off keeps them', (
    tester,
  ) async {
    tracer.paperLines = 6;
    await open(tester);

    final toggle = find.byKey(StampEditorDialog.paperLinesKey);
    expect(toggle, findsOneWidget);
    expect(find.text('Remove paper lines'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);

    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(tracer.removes, [true, false]);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(tracer.removes, [true, false, true]);
  });

  for (final failed in const [StampTooComplex(), StampNoInk()]) {
    testWidgets('${failed.runtimeType} with the lines kept: the switch stays '
        'and takes them out again', (tester) async {
      tracer.paperLines = 6;
      await open(tester);
      final toggle = find.byKey(StampEditorDialog.paperLinesKey);

      tracer.outcome = failed;
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

      tracer.outcome = null;
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(tracer.removes, [true, false, true]);
      expect(find.byKey(StampEditorDialog.tracedKey), findsOneWidget);
    });
  }

  testWidgets('a photo whose first trace leaves nothing but paper lines '
      'offers the switch', (tester) async {
    tracer.outcome = const StampNoInk(paperLines: 3);
    await open(tester);

    final toggle = find.byKey(StampEditorDialog.paperLinesKey);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
  });

  testWidgets('the ink slider keeps the paper lines choice', (tester) async {
    tracer.paperLines = 3;
    await open(tester);
    await tester.tap(find.byKey(StampEditorDialog.paperLinesKey));
    await tester.pumpAndSettle();

    tester
        .widget<Slider>(find.byKey(StampEditorDialog.inkSliderKey))
        .onChanged!(0.5);
    await tester.pump(StampEditorDialog.traceDelay);
    await tester.pumpAndSettle();

    expect(tracer.removes.last, isFalse);
    expect(tracer.adjusts.last, 0.5);
  });

  testWidgets('Save returns the stamp in the chosen ink, without a re-trace', (
    tester,
  ) async {
    await open(tester);

    await tester.tap(find.text('Red'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(StampEditorDialog.saveKey));
    await tester.pumpAndSettle();

    expect(tracer.adjusts, [0]);
    expect(closed, isTrue);
    final hex = (AppColors.stampInkRed.toARGB32() & 0xFFFFFF)
        .toRadixString(16)
        .padLeft(6, '0');
    expect(saved, contains('fill="#$hex"'));
    expect(StampSvg.parse(saved!), isNotNull);
  });

  testWidgets('Save keeps the photographed ink by default', (tester) async {
    await open(tester);

    await tester.tap(find.byKey(StampEditorDialog.saveKey));
    await tester.pumpAndSettle();

    expect(saved, _svg);
  });

  testWidgets('Cancel returns nothing', (tester) async {
    await open(tester);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(closed, isTrue);
    expect(saved, isNull);
  });

  for (final (outcome, message) in [
    (const StampNoInk(), 'No stamp found in this photo.'),
    (const StampTooComplex(), 'This stamp has too much detail to store.'),
    (const StampUnreadable(), 'This photo could not be read.'),
  ]) {
    testWidgets('${outcome.runtimeType} says why and cannot be saved', (
      tester,
    ) async {
      tracer.outcome = outcome;
      await open(tester);

      expect(find.textContaining(message), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      final save = tester.widget<FilledButton>(
        find.byKey(StampEditorDialog.saveKey),
      );
      expect(save.onPressed, isNull);
    });
  }

  testWidgets('no stamp found: the advice is not to move the ink slider', (
    tester,
  ) async {
    // Whether a photo holds a stamp at all is settled before the slider's
    // setting is used, so moving it cannot help.
    tracer.outcome = const StampNoInk();
    await open(tester);

    expect(find.textContaining('crop closer to the stamp'), findsOneWidget);
    expect(find.textContaining('move Ink'), findsNothing);
  });

  testWidgets('large text: the whole reason can be read in its panel', (
    tester,
  ) async {
    tracer.outcome = const StampTooComplex();
    await open(tester, size: const Size(360, 740), textScale: 2);

    expect(tester.takeException(), isNull);
    final message = find.textContaining('too much detail');
    final panel = tester.getRect(
      find.ancestor(of: message, matching: find.byType(DecoratedBox)).first,
    );
    expect(
      tester.getRect(message).bottom,
      greaterThan(panel.bottom),
      reason: 'the message is longer than its panel',
    );

    await tester.drag(message, const Offset(0, -2000));
    await tester.pumpAndSettle();

    expect(
      tester.getRect(message).bottom,
      lessThanOrEqualTo(
        tester
            .getRect(
              find
                  .ancestor(of: message, matching: find.byType(DecoratedBox))
                  .first,
            )
            .bottom,
      ),
    );
  });

  testWidgets('large text: the ink slider keeps room to be moved', (
    tester,
  ) async {
    await open(tester, size: const Size(375, 812), textScale: 3);

    expect(tester.takeException(), isNull);
    final slider = tester.getRect(find.byKey(StampEditorDialog.inkSliderKey));
    expect(slider.width, greaterThan(200));
    // Each label stays at its own end.
    final lighter = tester.getRect(find.text('Lighter'));
    final bolder = tester.getRect(find.text('Bolder'));
    expect(lighter.left, lessThan(bolder.left));
    expect(lighter.top, greaterThanOrEqualTo(slider.bottom));
  });

  testWidgets('a screen reader hears how far the ink slider is turned', (
    tester,
  ) async {
    await open(tester);
    SemanticsData slider() => find.semantics
        .byPredicate((node) => node.getSemanticsData().flagsCollection.isSlider)
        .evaluate()
        .single
        .getSemanticsData();

    var semantics = slider();
    expect(semantics.value, 'Ink');
    expect(semantics.increasedValue, 'Bolder 25%');
    expect(semantics.decreasedValue, 'Lighter 25%');

    tester
        .widget<Slider>(find.byKey(StampEditorDialog.inkSliderKey))
        .onChanged!(-0.5);
    await tester.pumpAndSettle();

    semantics = slider();
    expect(semantics.value, 'Lighter 50%');
    expect(semantics.increasedValue, 'Lighter 25%');
    expect(semantics.decreasedValue, 'Lighter 75%');
  });

  testWidgets('wide: photo and stamp side by side', (tester) async {
    await open(tester, size: const Size(1200, 900));

    final photo = tester.getCenter(find.text('Photo'));
    final traced = tester.getCenter(find.text('Traced stamp'));
    expect(traced.dx, greaterThan(photo.dx));
    expect((traced.dy - photo.dy).abs(), lessThan(1));
  });

  testWidgets('phone: the stamp and its ink slider first, the photo below', (
    tester,
  ) async {
    await open(tester, size: const Size(360, 740));

    final traced = tester.getCenter(find.text('Traced stamp'));
    final slider = tester.getCenter(find.byKey(StampEditorDialog.inkSliderKey));
    final photo = tester.getCenter(find.text('Photo'));
    expect(slider.dy, greaterThan(traced.dy));
    expect(photo.dy, greaterThan(slider.dy));
    expect(slider.dy, lessThan(740), reason: 'the slider is on screen');
    expect(tester.takeException(), isNull);
  });

  testWidgets('dark mode: the stamp still sits on light paper', (tester) async {
    await open(tester, theme: ThemeData.dark());

    final paper = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byKey(StampEditorDialog.tracedPaperKey),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final decoration = paper.decoration as BoxDecoration;
    expect(decoration.color, AppColors.stampPaper);
  });

  testWidgets('long German labels fit at phone width', (tester) async {
    tracer.paperLines = 4;
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showStampEditorDialog(
              context: context,
              photo: _photo,
              vectorize: tracer.call,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Nachgezeichneter Stempel'), findsOneWidget);
    expect(find.byKey(StampEditorDialog.paperLinesKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
