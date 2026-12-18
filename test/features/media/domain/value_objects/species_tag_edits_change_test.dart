import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/media/domain/entities/species_tag_chip.dart';
import 'package:submersion/features/media/domain/value_objects/photo_tag_edits.dart';

SpeciesTagChip chip(String id, {bool unconfirmed = false}) => SpeciesTagChip(
  speciesId: id,
  storedName: id,
  category: SpeciesCategory.fish,
  isBuiltIn: false,
  unconfirmed: unconfirmed,
);

void main() {
  final a = chip('a');
  final b = chip('b');
  final c = chip('c');

  test('a stored tag shows as the new species, remembering where it came '
      'from', () {
    final edits = SpeciesTagEdits.none.changing(a, b);

    final shown = edits.applyTo([a, c]);

    expect(shown.map((s) => s.speciesId), ['b', 'c']);
    expect(shown.first.changedFrom, 'a');
    expect(edits.isEmpty, isFalse);
  });

  test('changing again, or back, leaves one edit or none', () {
    final edits = SpeciesTagEdits.none.changing(a, b);
    final shownB = edits.applyTo([a]).single;

    final again = edits.changing(shownB, c);
    expect(again.applyTo([a]).single.speciesId, 'c');
    expect(again.applyTo([a]).single.changedFrom, 'a');
    expect(again.changed.keys, ['a']);

    final back = edits.changing(shownB, a);
    expect(back.isEmpty, isTrue);
    expect(back.applyTo([a]), [a]);
  });

  test('a tag the sitting added is replaced, not marked as changed', () {
    final edits = SpeciesTagEdits.none
        .toggled(a, tagged: true, stored: const [])
        .changing(a, b);

    expect(edits.changed, isEmpty);
    expect(edits.applyTo(const []).single.speciesId, 'b');
  });

  test('a change keeps the confirmed state', () {
    final app = chip('a', unconfirmed: true);
    final edits = SpeciesTagEdits.none.changing(app, b);
    expect(edits.applyTo([app]).single.unconfirmed, isTrue);

    final confirmedFirst = SpeciesTagEdits.none
        .confirming('a')
        .changing(app.copyWith(unconfirmed: false), b);
    expect(confirmedFirst.applyTo([app]).single.unconfirmed, isFalse);

    final confirmedAfter = edits.confirming('b');
    expect(confirmedAfter.applyTo([app]).single.unconfirmed, isFalse);
  });

  test('untagging a changed tag removes the stored tag it came from', () {
    final edits = SpeciesTagEdits.none
        .changing(a, b)
        .toggled(b, tagged: false, stored: [a]);

    expect(edits.changed, isEmpty);
    expect(edits.removed, {'a'});
    expect(edits.applyTo([a]), isEmpty);
  });

  test('changing to a species the photo already has absorbs that tag', () {
    final edits = SpeciesTagEdits.none.changing(a, b);

    final shown = edits.applyTo([a, b]);

    expect(shown.map((s) => s.speciesId), ['b']);
    expect(shown.single.changedFrom, 'a');
  });

  test('a change whose stored tag is gone is pruned', () {
    final edits = SpeciesTagEdits.none.changing(a, b);

    expect(edits.prunedTo([c]).isEmpty, isTrue);
    expect(edits.prunedTo([a]).changed.keys, ['a']);
  });
}
