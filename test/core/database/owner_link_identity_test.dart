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
      'm1:dive:d1',
    );
  });

  test('the owner kind is part of a media link id', () {
    expect(
      mediaOwnerLinkId('m1', 'dive', 'd1'),
      isNot(mediaOwnerLinkId('m1', 'site', 'd1')),
    );
  });

  test('a document owner link id names the document, kind and owner', () {
    expect(documentOwnerLinkId('x1', 'site', 's1'), 'x1:site:s1');
  });
}
