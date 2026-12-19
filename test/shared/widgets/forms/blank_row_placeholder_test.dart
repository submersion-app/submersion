import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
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
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                FormRow.text(label: 'Boat name', controller: controller),
                SuggestionFormRow(
                  label: 'Boat captain',
                  controller: TextEditingController(),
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
      await tester.pumpWidget(
        _localized(
          Column(
            children: [
              FormRow.text(label: 'Boat name', controller: controller),
              FormRow.text(
                label: 'Swell height',
                controller: TextEditingController(),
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
}
