import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_action.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_pane_header.dart';

Widget _host({
  bool canSave = true,
  bool isSaving = false,
  bool isBusy = false,
  VoidCallback? onCancel,
  VoidCallback? onSave,
  String? saveLabel,
  double textScale = 1,
  Locale locale = const Locale('en'),
}) {
  return MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: RecordEditPaneHeader(
        title: 'Editing Blue Hole',
        canSave: canSave,
        isSaving: isSaving,
        isBusy: isBusy,
        onCancel: onCancel ?? () {},
        onSave: onSave ?? () {},
        menu: const Icon(Icons.more_vert, key: ValueKey('menu')),
        saveLabel: saveLabel,
      ),
    ),
  );
}

RecordEditAction _action(WidgetTester tester, String label) =>
    tester.widget<RecordEditAction>(
      find.byWidgetPredicate((w) => w is RecordEditAction && w.label == label),
    );

/// The list pane's header row while its record is unlocked (issue #4527).
void main() {
  testWidgets('shows the title and the menu', (tester) async {
    await tester.pumpWidget(_host());

    expect(find.text('Editing Blue Hole'), findsOneWidget);
    expect(find.byKey(const ValueKey('menu')), findsOneWidget);
  });

  testWidgets('Cancel and Save call back', (tester) async {
    var cancelled = 0;
    var saved = 0;
    await tester.pumpWidget(
      _host(onCancel: () => cancelled++, onSave: () => saved++),
    );

    await tester.tap(find.text('Cancel'));
    await tester.tap(find.text('Save'));

    expect(cancelled, 1);
    expect(saved, 1);
  });

  testWidgets('Save waits for something to save', (tester) async {
    await tester.pumpWidget(_host(canSave: false));

    expect(_action(tester, 'Save').onPressed, isNull);
  });

  testWidgets('an operation running disables Cancel and Save', (tester) async {
    await tester.pumpWidget(_host(isBusy: true));

    expect(_action(tester, 'Save').onPressed, isNull);
    expect(_action(tester, 'Cancel').onPressed, isNull);
  });

  testWidgets('Cancel waits while saving', (tester) async {
    await tester.pumpWidget(_host(isSaving: true));

    expect(_action(tester, 'Cancel').onPressed, isNull);
  });

  // The same amber as the full page's bar (issue #5034).
  testWidgets('Cancel is a ring and Save is filled', (tester) async {
    await tester.pumpWidget(_host());

    expect(_action(tester, 'Cancel').style, RecordEditActionStyle.ring);
    expect(_action(tester, 'Save').style, RecordEditActionStyle.filled);

    await tester.pumpWidget(_host(saveLabel: 'Send'));

    expect(_action(tester, 'Send').style, RecordEditActionStyle.filled);
  });

  // A details pane beside the list, narrow, at 200% text and a long Save
  // (issue #5916): Cancel and Save shrink their words before the row runs
  // off its edge, and both stay whole on screen.
  testWidgets('the header fits a 360-wide pane at 200% text', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_host(textScale: 2, locale: const Locale('fr')));

    expect(tester.takeException(), isNull);
    final header = tester.getRect(find.byType(RecordEditPaneHeader));
    final l10n = lookupAppLocalizations(const Locale('fr'));
    for (final label in [l10n.forms_cancel, l10n.forms_save]) {
      final button = tester.getRect(
        find.byWidgetPredicate(
          (w) => w is RecordEditAction && w.label == label,
        ),
      );
      expect(button.left, greaterThanOrEqualTo(header.left), reason: label);
      expect(button.right, lessThanOrEqualTo(header.right), reason: label);
    }
    expect(
      tester.getRect(find.byKey(const ValueKey('menu'))).right,
      lessThanOrEqualTo(header.right),
    );
  });

  testWidgets('labels keep their full size when the header has room', (
    tester,
  ) async {
    await tester.pumpWidget(_host(textScale: 2));

    for (final label in ['Cancel', 'Save']) {
      final text = find.descendant(
        of: find.byWidgetPredicate(
          (w) => w is RecordEditAction && w.label == label,
        ),
        matching: find.text(label),
      );
      final box = tester.renderObject<RenderBox>(text);
      expect(
        tester.getRect(text).width,
        closeTo(box.size.width, 0.01),
        reason: label,
      );
    }
  });

  testWidgets('a save label replaces Save', (tester) async {
    var saved = 0;
    await tester.pumpWidget(_host(saveLabel: 'Send', onSave: () => saved++));

    expect(find.text('Send'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    await tester.tap(find.text('Send'));
    expect(saved, 1);
  });
}
