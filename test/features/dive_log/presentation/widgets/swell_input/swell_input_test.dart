import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/presentation/widgets/swell_input/swell_entry.dart';
import 'package:submersion/features/dive_log/presentation/widgets/swell_input/swell_input.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/forms/enum_picker_row.dart';
import 'package:submersion/core/domain/swell/swell_band.dart';

void main() {
  late TextEditingController controller;

  setUp(() => controller = TextEditingController());
  tearDown(() => controller.dispose());

  /// Pumps the input with its owner holding the mode, as the dive editor
  /// and bulk edit do.
  Future<void> pump(
    WidgetTester tester, {
    required SwellInputMode mode,
    bool alwaysEditing = false,
  }) async {
    var current = mode;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ListView(
            children: [
              StatefulBuilder(
                builder: (context, setState) => SwellInput(
                  mode: current,
                  onModeChanged: (m) => setState(() => current = m),
                  controller: controller,
                  depthSymbol: 'm',
                  inputValidator: null,
                  onPreciseChanged: (_) {},
                  band: null,
                  onBandChanged: (_) {},
                  caption: null,
                  alwaysEditing: alwaysEditing,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool fieldHasFocus(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;

  group('tapping Precise shows where to type (issue #5936)', () {
    testWidgets('the height field opens with the cursor in it', (tester) async {
      await pump(tester, mode: SwellInputMode.range);
      expect(find.byType(EditableText), findsNothing);

      await tester.tap(find.text('Precise'));
      await tester.pumpAndSettle();

      expect(find.byType(EnumPickerRow<SwellBand>), findsNothing);
      expect(find.byType(EditableText), findsOneWidget);
      expect(fieldHasFocus(tester), isTrue);
    });

    testWidgets('bulk edit focuses its open field too', (tester) async {
      await pump(tester, mode: SwellInputMode.range, alwaysEditing: true);

      await tester.tap(find.text('Precise'));
      await tester.pumpAndSettle();

      expect(fieldHasFocus(tester), isTrue);
    });

    testWidgets('a form that opens in Precise rests, reading Not set', (
      tester,
    ) async {
      await pump(tester, mode: SwellInputMode.precise);

      expect(find.byType(EditableText), findsNothing);
      expect(find.text('Not set'), findsOneWidget);
    });

    testWidgets('a height already there rests, showing it (issue #4527)', (
      tester,
    ) async {
      // Only a blank row needs pointing at; one with a height shows where it
      // is, and a look at Range must not bring it back open for typing.
      controller.text = '0.8';
      await pump(tester, mode: SwellInputMode.range);

      await tester.tap(find.text('Precise'));
      await tester.pumpAndSettle();

      expect(find.byType(EditableText), findsNothing);
      expect(find.text('0.8 m'), findsOneWidget);
    });

    testWidgets('a tap the owner ignores does not open a later Precise', (
      tester,
    ) async {
      // The owner refuses the tap, then shows Precise on its own (a sitting
      // swapped in, say): that row rests, as any form opening in Precise.
      final mode = ValueNotifier(SwellInputMode.range);
      addTearDown(mode.dispose);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder<SwellInputMode>(
              valueListenable: mode,
              builder: (context, current, _) => SwellInput(
                mode: current,
                onModeChanged: (_) {},
                controller: controller,
                depthSymbol: 'm',
                inputValidator: null,
                onPreciseChanged: (_) {},
                band: null,
                onBandChanged: (_) {},
                caption: null,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Precise'));
      await tester.pumpAndSettle();

      mode.value = SwellInputMode.precise;
      await tester.pumpAndSettle();

      expect(find.byType(EditableText), findsNothing);
    });

    testWidgets('coming back to Precise after Range opens it again', (
      tester,
    ) async {
      await pump(tester, mode: SwellInputMode.range);
      await tester.tap(find.text('Precise'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Range'));
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsNothing);

      await tester.tap(find.text('Precise'));
      await tester.pumpAndSettle();

      expect(fieldHasFocus(tester), isTrue);
    });
  });
}
