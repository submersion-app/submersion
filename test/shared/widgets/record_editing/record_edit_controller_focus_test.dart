import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

RecordEditController<String> _controller() {
  final controller = RecordEditController<String>(onSave: (_) async {});
  addTearDown(controller.dispose);
  return controller;
}

/// Which open card's editor may take the focus as it is built (issue
/// #5285): the one the diver opened, never every card laid out open.
void main() {
  test('locked, no card takes the focus', () {
    expect(_controller().focusCardId, isNull);
  });

  test('a new record\'s first laid-out card takes it, not the rest', () {
    final controller = _controller()
      ..unlock('seed', laidOut: ['header', 'notes']);

    expect(controller.openCardIds, {'header', 'notes'});
    expect(controller.focusCardId, 'header');
  });

  test('a sitting with nothing laid out has no card to focus', () {
    final controller = _controller()..unlock('stored');

    expect(controller.focusCardId, isNull);
  });

  test('the card the diver opens takes it', () {
    final controller = _controller()..unlock('stored', laidOut: ['header']);

    controller.openCard('notes');

    expect(controller.focusCardId, 'notes');
  });

  test('a card the page opens of its own accord leaves it where it was', () {
    final controller = _controller()..unlock('seed', laidOut: ['header']);

    controller.openCard('vessel', focus: false);

    expect(controller.openCardIds, contains('vessel'));
    expect(controller.focusCardId, 'header');
  });

  test('a card brought in from the Add strip takes it', () {
    final controller = _controller()..unlock('stored');

    controller.addCard('notes');

    expect(controller.focusCardId, 'notes');
  });

  test('reopening a card already open changes nothing', () {
    final controller = _controller()
      ..unlock('seed', laidOut: ['header', 'notes']);

    controller.openCard('notes');

    expect(controller.focusCardId, 'header');
  });

  test('locking forgets it', () {
    final controller = _controller()..unlock('seed', laidOut: ['header']);

    controller.lock();

    expect(controller.focusCardId, isNull);
  });

  test('a restart on a new stored record forgets it', () {
    final controller = _controller()..unlock('stored', laidOut: ['header']);

    controller.retake('newer');

    expect(controller.focusCardId, isNull);
  });
}
