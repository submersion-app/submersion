import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/presentation/widgets/edit_sections/apply_edited_sighting.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';

/// Saving an edited sighting into the sitting's list (issue #5884): two rows
/// of one species are combined at once, so Save never stores a duplicate.
void main() {
  const ray = Sighting(
    id: 'ray1',
    diveId: 'd1',
    speciesId: 'ray',
    speciesName: 'Eagle Ray',
    abundance: SightingAbundance.exact,
    count: 2,
    notes: 'wall',
    seenAtSeconds: 600,
  );
  const turtle = Sighting(
    id: 'turtle1',
    diveId: 'd1',
    speciesId: 'turtle',
    speciesName: 'Green Turtle',
    abundance: SightingAbundance.exact,
    count: 3,
    notes: 'reef',
    seenAtSeconds: 300,
  );
  final rayToTurtle = ray.copyWith(
    speciesId: 'turtle',
    speciesName: 'Green Turtle',
  );

  test('no twin: the row is replaced in place', () {
    final out = applyEditedSighting(
      [ray, turtle.copyWith(speciesId: 'shark')],
      rayToTurtle,
      editedStored: true,
    );
    expect(out.map((s) => s.id), ['ray1', 'turtle1']);
    expect(out.first.speciesId, 'turtle');
  });

  test('both stored: the twin survives at once with the edit folded in, and '
      'names the edited row for Save to merge in the store', () {
    final out = applyEditedSighting(
      [ray, turtle],
      rayToTurtle,
      editedStored: true,
      storedTwinId: 'turtle1',
    );
    expect(out.map((s) => s.id), ['turtle1']);
    expect(out.single.count, 5);
    expect(out.single.notes, 'reef\nwall');
    expect(out.single.seenAtSeconds, 300);
    expect(out.single.mergedSightingIds, {'ray1'});
  });

  test('a row that absorbed others hands them on when it is merged itself', () {
    final out = applyEditedSighting(
      [
        ray.copyWith(mergedSightingIds: {'shark1'}),
        turtle,
      ],
      rayToTurtle.copyWith(mergedSightingIds: {'shark1'}),
      editedStored: true,
      storedTwinId: 'turtle1',
    );
    expect(out.single.id, 'turtle1');
    expect(out.single.mergedSightingIds, {'shark1', 'ray1'});
  });

  test('edited row not stored: the twin survives with the edit folded in', () {
    final out = applyEditedSighting(
      [ray, turtle],
      rayToTurtle,
      editedStored: false,
    );
    expect(out.map((s) => s.id), ['turtle1']);
    expect(out.single.count, 5);
    expect(out.single.notes, 'reef\nwall');
    expect(out.single.seenAtSeconds, 300);
  });

  test('only the edited row stored: it survives with the twin folded in', () {
    final out = applyEditedSighting(
      [ray, turtle],
      rayToTurtle,
      editedStored: true,
      storedTwinId: null,
    );
    expect(out.map((s) => s.id), ['ray1']);
    expect(out.single.speciesId, 'turtle');
    expect(out.single.count, 5);
    expect(out.single.seenAtSeconds, 300);
    expect(out.single.mergedSightingIds, {'turtle1'});
  });

  test('the twin is another stored row than the one in the list: the edited '
      'stored row survives', () {
    final out = applyEditedSighting(
      [ray, turtle],
      rayToTurtle,
      editedStored: true,
      storedTwinId: 'other',
    );
    expect(out.map((s) => s.id), ['ray1']);
  });

  test('a row a refresh removed is not written back', () {
    final out = applyEditedSighting([turtle], rayToTurtle, editedStored: true);
    expect(out, [turtle]);
  });
}
