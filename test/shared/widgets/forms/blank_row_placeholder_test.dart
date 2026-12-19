import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/forms/blank_row_placeholder.dart';
import 'package:submersion/shared/widgets/forms/enum_multi_picker_row.dart';
import 'package:submersion/shared/widgets/forms/enum_picker_row.dart';
import 'package:submersion/shared/widgets/forms/form_row.dart';
import 'package:submersion/shared/widgets/forms/suggestion_form_row.dart';

Widget _localized(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: Material(child: child)),
);

/// What a blank text field shows as its hint, read off its decoration.
String? _hintOf(WidgetTester tester) {
  final field = tester.widget<TextField>(find.byType(TextField));
  return field.decoration?.hintText;
}

bool _fieldHasFocus(WidgetTester tester) {
  final field = tester.widget<TextField>(find.byType(TextField));
  final editable = tester.widget<EditableText>(
    find.descendant(
      of: find.byWidget(field),
      matching: find.byType(EditableText),
    ),
  );
  return editable.focusNode.hasFocus;
}

void main() {
  late TextEditingController controller;

  setUp(() => controller = TextEditingController());
  tearDown(() => controller.dispose());

  group('a blank editable row says so (issue #5936)', () {
    testWidgets('a resting text row with no text reads Not set', (
      tester,
    ) async {
      await tester.pumpWidget(
        _localized(FormRow.text(label: 'Boat name', controller: controller)),
      );
      expect(find.text('Not set'), findsOneWidget);
    });

    testWidgets('a row with text shows the text, not the cue', (tester) async {
      controller.text = 'Sea Breeze';
      await tester.pumpWidget(
        _localized(FormRow.text(label: 'Boat name', controller: controller)),
      );
      expect(find.text('Sea Breeze'), findsOneWidget);
      expect(find.text('Not set'), findsNothing);
    });

    testWidgets("the row's own placeholder wins", (tester) async {
      await tester.pumpWidget(
        _localized(
          FormRow.text(
            label: 'Dive name',
            controller: controller,
            placeholder: 'Name this dive',
          ),
        ),
      );
      expect(find.text('Name this dive'), findsOneWidget);
      expect(find.text('Not set'), findsNothing);
    });

    testWidgets('an always-open row hints Not set in its field', (
      tester,
    ) async {
      await tester.pumpWidget(
        _localized(
          FormRow.text(
            label: 'Swell height',
            controller: controller,
            alwaysEditing: true,
          ),
        ),
      );
      expect(_hintOf(tester), 'Not set');
    });

    testWidgets('a suggestion row hints Not set in its field', (tester) async {
      await tester.pumpWidget(
        _localized(
          SuggestionFormRow(
            label: 'Boat captain',
            controller: controller,
            suggestions: const [],
          ),
        ),
      );
      expect(_hintOf(tester), 'Not set');
    });

    testWidgets("a suggestion row's own placeholder wins", (tester) async {
      await tester.pumpWidget(
        _localized(
          SuggestionFormRow(
            label: 'Site name',
            controller: controller,
            suggestions: const [],
            placeholder: 'Name this site',
          ),
        ),
      );
      expect(_hintOf(tester), 'Name this site');
    });

    testWidgets('a host without app localizations builds with no cue', (
      tester,
    ) async {
      final captain = TextEditingController();
      addTearDown(captain.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                FormRow.text(label: 'Boat name', controller: controller),
                SuggestionFormRow(
                  label: 'Boat captain',
                  controller: captain,
                  suggestions: const [],
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Not set'), findsNothing);
      expect(_hintOf(tester), isNull);
    });
  });

  group('FormRow.text openOnMount (issue #5936)', () {
    testWidgets('a resting row opens with the cursor in its field', (
      tester,
    ) async {
      await tester.pumpWidget(
        _localized(
          FormRow.text(
            label: 'Swell height',
            controller: controller,
            openOnMount: true,
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(TextField), findsOneWidget);
      expect(_fieldHasFocus(tester), isTrue);
    });

    testWidgets('an always-open row takes the focus', (tester) async {
      await tester.pumpWidget(
        _localized(
          FormRow.text(
            label: 'Swell height',
            controller: controller,
            alwaysEditing: true,
            openOnMount: true,
          ),
        ),
      );
      await tester.pump();
      expect(_fieldHasFocus(tester), isTrue);
    });

    testWidgets('without it a row rests and an open row stays unfocused', (
      tester,
    ) async {
      final swell = TextEditingController();
      addTearDown(swell.dispose);
      await tester.pumpWidget(
        _localized(
          Column(
            children: [
              FormRow.text(label: 'Boat name', controller: controller),
              FormRow.text(
                label: 'Swell height',
                controller: swell,
                alwaysEditing: true,
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(TextField), findsOneWidget);
      expect(_fieldHasFocus(tester), isFalse);
    });
  });

  group('a focused blank field gives the cue up to the caret', () {
    testWidgets('an always-open row drops Not set while focused', (
      tester,
    ) async {
      await tester.pumpWidget(
        _localized(
          FormRow.text(
            label: 'Swell height',
            controller: controller,
            suffixText: 'm',
            alwaysEditing: true,
          ),
        ),
      );
      expect(_hintOf(tester), 'Not set');

      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(_fieldHasFocus(tester), isTrue);
      expect(_hintOf(tester), isNull);

      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(_hintOf(tester), 'Not set');
    });

    testWidgets('a row opened on mount shows caret and unit only', (
      tester,
    ) async {
      await tester.pumpWidget(
        _localized(
          FormRow.text(
            label: 'Swell height',
            controller: controller,
            suffixText: 'm',
            openOnMount: true,
          ),
        ),
      );
      await tester.pump();
      expect(_fieldHasFocus(tester), isTrue);
      expect(_hintOf(tester), isNull);
    });

    testWidgets("a row's own placeholder stays while focused", (tester) async {
      await tester.pumpWidget(
        _localized(
          FormRow.text(
            label: 'Altitude',
            controller: controller,
            placeholder: 'From site: 1200 m',
            alwaysEditing: true,
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(_hintOf(tester), 'From site: 1200 m');
    });

    testWidgets('a suggestion row drops Not set while focused', (tester) async {
      await tester.pumpWidget(
        _localized(
          SuggestionFormRow(
            label: 'Boat captain',
            controller: controller,
            suggestions: const [],
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(_hintOf(tester), isNull);

      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(_hintOf(tester), 'Not set');
    });
  });

  group('BlankRowCue', () {
    testWidgets('turned off, blank rows below show no cue', (tester) async {
      final captain = TextEditingController();
      addTearDown(captain.dispose);
      await tester.pumpWidget(
        _localized(
          BlankRowCue(
            shown: false,
            child: Column(
              children: [
                FormRow.text(label: 'Boat name', controller: controller),
                SuggestionFormRow(
                  label: 'Boat captain',
                  controller: captain,
                  suggestions: const [],
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Not set'), findsNothing);
      expect(_hintOf(tester), isNull);
    });

    testWidgets('turned back on, the cue returns without a rebuild above', (
      tester,
    ) async {
      final shown = ValueNotifier(false);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        _localized(
          ValueListenableBuilder<bool>(
            valueListenable: shown,
            builder: (context, value, child) =>
                BlankRowCue(shown: value, child: child!),
            child: FormRow.text(label: 'Boat name', controller: controller),
          ),
        ),
      );
      expect(find.text('Not set'), findsNothing);

      shown.value = true;
      await tester.pump();
      expect(find.text('Not set'), findsOneWidget);
    });

    testWidgets("a row's own placeholder still shows", (tester) async {
      await tester.pumpWidget(
        _localized(
          BlankRowCue(
            shown: false,
            child: FormRow.text(
              label: 'Dive name',
              controller: controller,
              placeholder: 'Name this dive',
            ),
          ),
        ),
      );
      expect(find.text('Name this dive'), findsOneWidget);
    });
  });

  group('blank pickers say Not set too', () {
    testWidgets('an enum picker with nothing picked reads Not set', (
      tester,
    ) async {
      await tester.pumpWidget(
        _localized(
          EnumPickerRow<Axis>(
            label: 'Axis',
            value: null,
            values: Axis.values,
            displayName: (a) => a.name,
            onChanged: (_) {},
          ),
        ),
      );
      expect(find.text('Not set'), findsOneWidget);

      await tester.tap(find.text('Axis'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Not set'), findsOneWidget);
    });

    testWidgets('a multi picker with nothing picked reads Not set', (
      tester,
    ) async {
      await tester.pumpWidget(
        _localized(
          EnumMultiPickerRow<Axis>(
            label: 'Axes',
            value: const [],
            values: Axis.values,
            displayName: (a) => a.name,
            onChanged: (_) {},
          ),
        ),
      );
      expect(find.text('Not set'), findsOneWidget);
    });
  });

  group('Markdown rows (issue #5936)', () {
    testWidgets('a blank Markdown suggestion row hints Not set', (
      tester,
    ) async {
      await tester.pumpWidget(
        _localized(
          SuggestionFormRow(
            label: 'Notes',
            controller: controller,
            suggestions: const [],
            markdown: true,
          ),
        ),
      );
      expect(_hintOf(tester), 'Not set');
    });

    testWidgets('a Markdown row opened on mount takes the focus', (
      tester,
    ) async {
      await tester.pumpWidget(
        _localized(
          FormRow.text(
            label: 'Notes',
            controller: controller,
            markdown: true,
            openOnMount: true,
          ),
        ),
      );
      await tester.pump();
      expect(_fieldHasFocus(tester), isTrue);
    });

    testWidgets('a resting blank Markdown row reads Not set', (tester) async {
      await tester.pumpWidget(
        _localized(
          FormRow.text(label: 'Notes', controller: controller, markdown: true),
        ),
      );
      expect(find.text('Not set'), findsOneWidget);
    });
  });
}
