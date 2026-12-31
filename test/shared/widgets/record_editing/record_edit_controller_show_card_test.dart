import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

@immutable
class _Rec {
  const _Rec({this.notes = ''});

  final String notes;

  @override
  bool operator ==(Object other) => other is _Rec && other.notes == notes;

  @override
  int get hashCode => notes.hashCode;
}

final _notes = EditField<_Rec, String>(
  id: 'notes',
  cardId: 'notes',
  read: (r) => r.notes,
  write: (r, v) => _Rec(notes: v),
);

RecordEditController<_Rec> _controller() {
  final controller = RecordEditController<_Rec>(onSave: (_) async {});
  addTearDown(controller.dispose);
  return controller;
}

/// A link on one card to another, such as the dive's mode on the Dive card
/// (issue #5577), must scroll there however the card got onto the page.
void main() {
  test('brings in a card the page left out, as addCard does', () {
    final controller = _controller()..unlock(const _Rec());

    controller.showCard('tags');

    expect(controller.addedCardIds, contains('tags'));
    expect(controller.openCardIds, contains('tags'));
    expect(controller.revealRequest!.cardId, 'tags');
  });

  test('asks again for a card already added and open', () {
    final controller = _controller()
      ..unlock(const _Rec())
      ..addCard('tags');
    final first = controller.revealRequest!.serial;

    controller.showCard('tags');

    expect(controller.revealRequest!.cardId, 'tags');
    expect(controller.revealRequest!.serial, greaterThan(first));
  });

  // Changed, it stays brought in when it closes, but is no longer open: a
  // link must open it again and go there.
  test('opens again and asks for a card added, changed and closed', () {
    final controller = _controller()
      ..unlock(const _Rec())
      ..addCard('notes');
    controller.session!.set(_notes, 'Drift dive');
    controller.closeCard('notes');
    expect(controller.addedCardIds, contains('notes'));
    expect(controller.openCardIds, isNot(contains('notes')));
    final first = controller.revealRequest!.serial;

    controller.showCard('notes');

    expect(controller.openCardIds, contains('notes'));
    expect(controller.revealRequest!.cardId, 'notes');
    expect(controller.revealRequest!.serial, greaterThan(first));
  });

  test('asks for a card opened from its pencil without counting it as '
      'added', () {
    final controller = _controller()
      ..unlock(const _Rec())
      ..openCard('notes');
    var told = 0;
    controller.addListener(() => told++);

    controller.showCard('notes');

    expect(controller.revealRequest!.cardId, 'notes');
    expect(controller.addedCardIds, isNot(contains('notes')));
    expect(told, 1);
  });

  test('does nothing with no sitting', () {
    final controller = _controller();

    controller.showCard('tags');

    expect(controller.revealRequest, isNull);
    expect(controller.openCardIds, isEmpty);
  });
}
