import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/value_objects/media_owner_edits.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

/// The records a photo's sitting adds and removes (issue #5272).
void main() {
  const dive1 = MediaOwnerRef(MediaOwnerKind.dive, 'd1');
  const site1 = MediaOwnerRef(MediaOwnerKind.site, 's1');
  const site2 = MediaOwnerRef(MediaOwnerKind.site, 's2');

  test('adding and removing apply to the stored owners', () {
    final edits = MediaOwnerEdits.none.adding(site2).removing(site1);

    expect(
      edits.applyTo(const MediaOwners([dive1, site1])),
      const MediaOwners([dive1, site2]),
    );
  });

  test('removing an owner added in the sitting forgets it', () {
    final edits = MediaOwnerEdits.none.adding(site2).removing(site2);

    expect(edits.isEmpty, isTrue);
  });

  test('adding back a removed owner forgets the removal', () {
    final edits = MediaOwnerEdits.none.removing(site1).adding(site1);

    expect(edits.isEmpty, isTrue);
  });

  test('pruned to the stored owners, edits the store already made go', () {
    final edits = MediaOwnerEdits.none.adding(site2).removing(site1);

    expect(
      edits.prunedTo(const MediaOwners([dive1, site2])),
      MediaOwnerEdits.none,
    );
  });
}
