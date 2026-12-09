import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/owner_link_identity.dart';

/// Owner link ids are derived from the link itself (issue #5272), so every
/// device that folds the same owner column mints the same id and a
/// tombstone written on one device matches the link another device makes.
void main() {
  test('a media owner link id is stable and pinned', () {
    expect(
      mediaOwnerLinkId('m1', 'dive', 'd1'),
      mediaOwnerLinkId('m1', 'dive', 'd1'),
    );
    // Frozen: changing the name string would fork every link in a fleet.
    expect(
      mediaOwnerLinkId('m1', 'dive', 'd1'),
      '3c8b1c40-4c06-5a37-9f47-2f0b9b6a0f11',
    );
  });

  test('the owner kind is part of a media link id', () {
    expect(
      mediaOwnerLinkId('m1', 'dive', 'd1'),
      isNot(mediaOwnerLinkId('m1', 'site', 'd1')),
    );
  });

  test('a document owner link id differs from a media one', () {
    expect(
      documentOwnerLinkId('x1', 'site', 's1'),
      isNot(mediaOwnerLinkId('x1', 'site', 's1')),
    );
  });
}
