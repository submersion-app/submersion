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

  test('a confirm of the stored tag survives a change taken back', () {
    final app = chip('a', unconfirmed: true);
    final edits = SpeciesTagEdits.none
        .confirming('a')
        .changing(app.copyWith(unconfirmed: false), b, stored: [app]);
    final shownB = edits.applyTo([app]).single;

    final back = edits.changing(shownB, a, stored: [app]);

    expect(back.changed, isEmpty);
    expect(back.confirmed, {'a'});
    expect(back.applyTo([app]).single.unconfirmed, isFalse);
    // Tagging the stored species again adds it next to the change, as the
    // diver's own tag.
    final retagged = edits.toggled(a, tagged: true, stored: [app]);
    final shown = retagged.applyTo([app]);
    expect(shown.map((s) => s.speciesId), ['b', 'a']);
    expect(shown.last.unconfirmed, isFalse);
  });

  group('a change merged onto a tag the photo keeps', () {
    test('untagging the chip removes the kept tag too', () {
      final edits = SpeciesTagEdits.none.changing(a, b, stored: [a, b]);
      final shown = edits.applyTo([a, b]).single;
      expect(shown.mergesStored, isTrue);

      final untagged = edits.toggled(shown, tagged: false, stored: [a, b]);

      expect(untagged.removed, {'a', 'b'});
      expect(untagged.changed, isEmpty);
      expect(untagged.applyTo([a, b]), isEmpty);
    });

    test('changing the chip moves the kept tag with it', () {
      final edits = SpeciesTagEdits.none.changing(a, b, stored: [a, b]);
      final shown = edits.applyTo([a, b]).single;

      final moved = edits.changing(shown, c, stored: [a, b]);

      final after = moved.applyTo([a, b]);
      expect(after.map((s) => s.speciesId), ['c']);
      expect(after.single.changedFromAll, unorderedEquals(['a', 'b']));
    });

    test('a tag of the species the sitting added goes with the chip', () {
      final edits = SpeciesTagEdits.none
          .toggled(b, tagged: true, stored: [a])
          .changing(a, b, stored: [a]);
      final shown = edits.applyTo([a]).single;
      expect(shown.speciesId, 'b');

      final untagged = edits.toggled(shown, tagged: false, stored: [a]);
      expect(untagged.applyTo([a]), isEmpty);

      final moved = edits.changing(shown, c, stored: [a]);
      expect(moved.added, isEmpty);
      expect(moved.applyTo([a]).map((s) => s.speciesId), ['c']);
    });

    test('the chip shows the state Save gives the merged tag', () {
      final appA = chip('a', unconfirmed: true);
      final appB = chip('b', unconfirmed: true);

      final ontoOwn = SpeciesTagEdits.none.changing(appA, b);
      expect(ontoOwn.applyTo([appA, b]).single.unconfirmed, isFalse);

      final ontoApps = SpeciesTagEdits.none.changing(appA, b);
      expect(ontoApps.applyTo([appA, appB]).single.unconfirmed, isTrue);

      final ontoConfirmed = SpeciesTagEdits.none
          .confirming('b')
          .changing(appA, b);
      expect(ontoConfirmed.applyTo([appA, appB]).single.unconfirmed, isFalse);
    });
  });

  test('a change whose stored tag is gone is pruned', () {
    final edits = SpeciesTagEdits.none.changing(a, b);

    expect(edits.prunedTo([c]).isEmpty, isTrue);
    expect(edits.prunedTo([a]).changed.keys, ['a']);
  });

  group('two stored tags changed to one species', () {
    SpeciesTagEdits both() =>
        SpeciesTagEdits.none.changing(a, c).changing(b, c);

    test('both origins are held as changed, none as removed', () {
      final edits = both();

      expect(edits.changed.keys, unorderedEquals(['a', 'b']));
      expect(edits.changed.values.every((e) => e.speciesId == 'c'), isTrue);
      expect(edits.removed, isEmpty);
    });

    test('the photo shows the species once, naming both origins', () {
      final shown = both().applyTo([a, b]);

      expect(shown, hasLength(1));
      expect(shown.single.speciesId, 'c');
      expect(shown.single.changedFrom, 'a');
      expect(shown.single.alsoChangedFrom, ['b']);
    });

    test('the merged tag is unconfirmed only when both were', () {
      final appA = chip('a', unconfirmed: true);
      final appB = chip('b', unconfirmed: true);
      final edits = SpeciesTagEdits.none.changing(appA, c).changing(appB, c);

      expect(edits.applyTo([appA, appB]).single.unconfirmed, isTrue);
      final mixed = SpeciesTagEdits.none.changing(appA, c).changing(b, c);
      expect(mixed.applyTo([appA, b]).single.unconfirmed, isFalse);
    });

    test('untagging the shown species removes both stored tags', () {
      final edits = both().toggled(c, tagged: false, stored: [a, b]);

      expect(edits.changed, isEmpty);
      expect(edits.removed, {'a', 'b'});
    });

    test('changing the shown species again moves both origins', () {
      final shown = both().applyTo([a, b]).single;
      final edits = both().changing(shown, const _D().chip);

      expect(edits.changed.keys, unorderedEquals(['a', 'b']));
      expect(edits.changed.values.every((e) => e.speciesId == 'd'), isTrue);
    });

    test('a tag the sitting added going to a held target goes away', () {
      final edits = SpeciesTagEdits.none
          .changing(a, c)
          .toggled(b, tagged: true, stored: const [])
          .changing(b, c);

      expect(edits.added, isEmpty);
      expect(edits.changed.keys, ['a']);
    });
  });

  test('a confirm given after a change survives the change taken back', () {
    final app = chip('a', unconfirmed: true);
    final edits = SpeciesTagEdits.none
        .changing(app, b, stored: [app])
        .confirming('b');
    final shownB = edits.applyTo([app]).single;
    expect(shownB.unconfirmed, isFalse);

    final back = edits.changing(shownB, a, stored: [app]);
    expect(back.changed, isEmpty);
    expect(back.applyTo([app]).single.unconfirmed, isFalse);
    // Tagging the stored species again adds it next to the change, as the
    // diver's own tag.
    final retagged = edits.toggled(a, tagged: true, stored: [app]);
    final shown = retagged.applyTo([app]);
    expect(shown.map((s) => s.speciesId), ['b', 'a']);
    expect(shown.last.unconfirmed, isFalse);
  });

  test('a stored app tag changed onto a species tagged by hand shows it '
      'confirmed', () {
    final app = chip('a', unconfirmed: true);
    final edits = SpeciesTagEdits.none
        .toggled(c, tagged: true, stored: [app])
        .changing(app, c, stored: [app]);

    final shown = edits.applyTo([app]).single;
    expect(shown.speciesId, 'c');
    expect(shown.changedFrom, 'a');
    expect(shown.unconfirmed, isFalse);
  });

  group('a tag added of a species whose stored tag changed away', () {
    // A changed to B, then a tag the sitting added changed to A.
    final edits = SpeciesTagEdits.none
        .changing(a, b, stored: [a])
        .toggled(c, tagged: true, stored: [a])
        .changing(c, a, stored: [a]);

    test('shows next to the changed tag', () {
      expect(edits.applyTo([a]).map((s) => s.speciesId), ['b', 'a']);
    });

    test('survives a prune against the stored tags', () {
      expect(edits.prunedTo([a]), edits);
    });

    test('can be untagged', () {
      final shownA = edits.applyTo([a]).last;
      final untagged = edits.toggled(shownA, tagged: false, stored: [a]);
      expect(untagged.applyTo([a]).map((s) => s.speciesId), ['b']);
      expect(untagged.changed.keys, ['a']);
    });
  });

  group('the species a stored tag changed away from, tagged again', () {
    // A changed to B, then A tagged from a chip or the picker.
    final edits = SpeciesTagEdits.none
        .changing(a, b, stored: [a])
        .toggled(a, tagged: true, stored: [a]);

    test('is added next to the changed tag, which keeps its change', () {
      expect(edits.applyTo([a]).map((s) => s.speciesId), ['b', 'a']);
      expect(edits.changed.keys, ['a']);
      expect(edits.added.keys, ['a']);
    });

    test('tagged once more adds nothing', () {
      expect(edits.toggled(a, tagged: true, stored: [a]), edits);
    });

    test('survives a prune against the stored tags', () {
      expect(edits.prunedTo([a]), edits);
    });
  });

  group('a species both untagged and tagged again in the sitting', () {
    test('an added tag changed to a species the sitting untagged survives '
        'a prune', () {
      final edits = SpeciesTagEdits.none
          .toggled(a, tagged: false, stored: [a])
          .toggled(c, tagged: true, stored: [a])
          .changing(c, a, stored: [a]);
      expect(edits.applyTo([a]).map((s) => s.speciesId), ['a']);

      final pruned = edits.prunedTo([a]);

      expect(pruned.applyTo([a]).map((s) => s.speciesId), ['a']);
    });

    test('a changed tag untagged after its old species was added again '
        'leaves the added tag through a prune', () {
      final edits = SpeciesTagEdits.none
          .changing(a, b, stored: [a])
          .toggled(c, tagged: true, stored: [a])
          .changing(c, a, stored: [a]);
      final shownB = edits.applyTo([a]).first;
      final untagged = edits.toggled(shownB, tagged: false, stored: [a]);
      expect(untagged.applyTo([a]).map((s) => s.speciesId), ['a']);

      final pruned = untagged.prunedTo([a]);

      expect(pruned.applyTo([a]).map((s) => s.speciesId), ['a']);
    });
  });
}

class _D {
  const _D();
  SpeciesTagChip get chip => const SpeciesTagChip(
    speciesId: 'd',
    storedName: 'd',
    category: SpeciesCategory.fish,
    isBuiltIn: false,
  );
}
