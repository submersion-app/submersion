import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

void main() {
  const dive1 = MediaOwnerRef(MediaOwnerKind.dive, 'd1');
  const dive2 = MediaOwnerRef(MediaOwnerKind.dive, 'd2');
  const trip = MediaOwnerRef(MediaOwnerKind.trip, 't1');
  const site = MediaOwnerRef(MediaOwnerKind.site, 's1');

  test('adding a dive drops trip refs', () {
    final owners = const MediaOwners([trip, site]).adding(dive1);

    expect(owners.refs, [site, dive1]);
  });

  test('refs keep link order', () {
    final owners = const MediaOwners([site, dive2, dive1]);

    expect(owners.idsOf(MediaOwnerKind.dive), ['d2', 'd1']);
    expect(owners.firstOf(MediaOwnerKind.dive), 'd2');
    expect(owners.firstOf(MediaOwnerKind.equipment), isNull);
  });

  test('adding an owner already there changes nothing', () {
    const owners = MediaOwners([dive1]);

    expect(owners.adding(dive1), owners);
  });

  test('removing drops only that owner', () {
    final owners = const MediaOwners([dive1, dive2]).removing(dive1);

    expect(owners.refs, [dive2]);
    expect(owners.has(dive1), isFalse);
  });

  test('fromColumns builds one ref per set column', () {
    final owners = MediaOwners.fromColumns(diveId: 'd1', siteId: 's1');

    expect(owners.refs, [dive1, site]);
    expect(MediaOwners.fromColumns().isEmpty, isTrue);
  });

  test('replacingKind keeps the other kinds', () {
    final owners = const MediaOwners([
      dive1,
      site,
      dive2,
    ]).replacingKind(MediaOwnerKind.dive, 'd3');

    expect(owners.refs, [site, const MediaOwnerRef(MediaOwnerKind.dive, 'd3')]);
    expect(
      const MediaOwners([dive1, site]).replacingKind(MediaOwnerKind.dive, null),
      const MediaOwners([site]),
    );
  });

  test('an owner kind knows its link column and storage name', () {
    expect(MediaOwnerKind.diveCenter.column, 'dive_center_id');
    expect(MediaOwnerKind.diveCenter.storage, 'diveCenter');
  });
}
