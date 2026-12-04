import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_card.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_frame.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_header.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

final _text = EditField<String, String>(
  id: 'text',
  cardId: 'a',
  read: (r) => r,
  write: (_, v) => v,
);

/// A card whose editor is one field that autofocuses as its frame allows.
EditCard<String> _card(String id) => EditCard<String>(
  id: id,
  title: (_) => id,
  isEmpty: (_) => false,
  editorBuilder: (context, _) => TextField(
    key: ValueKey('field-$id'),
    autofocus: RecordCardFrameScope.autofocusOf(context),
  ),
);

Widget _host(RecordEditController<String> controller) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: RecordEditScope<String>(
      controller: controller,
      child: Column(
        children: [
          for (final id in ['a', 'b'])
            RecordCardFrame<String>(card: _card(id), child: Text('read $id')),
        ],
      ),
    ),
  ),
);

RecordEditController<String> _controller({
  List<String> Function(dynamic session)? invalidCards,
}) {
  final controller = RecordEditController<String>(
    onSave: (_) async {},
    invalidCards: invalidCards,
  );
  addTearDown(controller.dispose);
  return controller;
}

bool _focused(WidgetTester tester, String id) => tester
    .widget<EditableText>(
      find.descendant(
        of: find.byKey(ValueKey('field-$id')),
        matching: find.byType(EditableText),
      ),
    )
    .focusNode
    .hasFocus;

/// A frame lets its editor take the focus only when its card is the one the
/// diver opened (issue #5285).
void main() {
  testWidgets('a new record focuses its first laid-out card, not the rest', (
    tester,
  ) async {
    final controller = _controller();
    await tester.pumpWidget(_host(controller));

    controller.unlock('seed', laidOut: ['a', 'b']);
    await tester.pumpAndSettle();

    expect(_focused(tester, 'a'), isTrue);
    expect(_focused(tester, 'b'), isFalse);
  });

  testWidgets('a laid-out card built after the focus is gone does not take '
      'it', (tester) async {
    final controller = _controller();
    await tester.pumpWidget(_host(controller));
    controller.unlock('seed', laidOut: ['a']);
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    controller.openCard('b', focus: false);
    await tester.pumpAndSettle();

    expect(_focused(tester, 'b'), isFalse);
  });

  testWidgets('the card the diver opens takes the focus', (tester) async {
    final controller = _controller();
    await tester.pumpWidget(_host(controller));
    controller.unlock('stored');
    await tester.pumpAndSettle();

    controller.openCard('b');
    await tester.pumpAndSettle();

    expect(_focused(tester, 'b'), isTrue);
  });

  testWidgets('a card a refused Save opens takes the focus', (tester) async {
    final controller = _controller(invalidCards: (_) => ['b']);
    await tester.pumpWidget(_host(controller));
    controller.unlock('stored');
    controller.session!.set(_text, 'changed');
    await tester.pumpAndSettle();

    expect(await controller.save(), isFalse);
    await tester.pumpAndSettle();

    expect(controller.openCardIds, contains('b'));
    expect(_focused(tester, 'b'), isTrue);
  });
}
