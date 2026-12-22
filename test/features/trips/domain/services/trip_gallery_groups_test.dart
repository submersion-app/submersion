import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/features/trips/domain/entities/trip_gallery_group.dart';
import 'package:submersion/features/trips/domain/services/trip_gallery_groups.dart';

/// The trip gallery weaves the photos on the trip itself between its dives
/// by time (issue #1746).
void main() {
  MediaItem item(String id, DateTime at, {String? diveId}) => MediaItem(
    id: id,
    diveId: diveId,
    tripId: diveId == null ? 'T' : null,
    mediaType: MediaType.photo,
    takenAt: at,
    createdAt: at,
    updatedAt: at,
  );

  final dive1 = Dive(id: 'd1', dateTime: DateTime.utc(2026, 4, 12, 9));
  final dive2 = Dive(id: 'd2', dateTime: DateTime.utc(2026, 4, 12, 14));

  String describe(TripGalleryGroup g) => switch (g) {
    DiveGalleryGroup(:final dive) =>
      '${dive.id}:${g.items.map((i) => i.id).join(',')}',
    TripDayGalleryGroup(:final day) =>
      '${day.month}-${day.day}:${g.items.map((i) => i.id).join(',')}',
  };

  test('trip rows between two dives form one group between them', () {
    final groups = buildTripGalleryGroups(
      dives: [dive2, dive1],
      items: [
        item('r1', DateTime.utc(2026, 4, 12, 9, 10), diveId: 'd1'),
        item('lunch', DateTime.utc(2026, 4, 12, 12)),
        item('boat', DateTime.utc(2026, 4, 12, 12, 30)),
        item('r2', DateTime.utc(2026, 4, 12, 14, 10), diveId: 'd2'),
      ],
    );
    expect(groups.map(describe), ['d1:r1', '4-12:lunch,boat', 'd2:r2']);
  });

  test('breakfast before dive 1 and dinner after dive 2 on one day are two '
      'groups', () {
    final groups = buildTripGalleryGroups(
      dives: [dive1, dive2],
      items: [
        item('breakfast', DateTime.utc(2026, 4, 12, 7)),
        item('r1', DateTime.utc(2026, 4, 12, 9, 10), diveId: 'd1'),
        item('r2', DateTime.utc(2026, 4, 12, 14, 10), diveId: 'd2'),
        item('dinner', DateTime.utc(2026, 4, 12, 20)),
      ],
    );
    expect(groups.map(describe), [
      '4-12:breakfast',
      'd1:r1',
      'd2:r2',
      '4-12:dinner',
    ]);
    // Two groups for one day keep distinct keys.
    expect(groups.first.key, isNot(groups.last.key));
  });

  test('a dive with no photos still splits the run around it', () {
    final groups = buildTripGalleryGroups(
      dives: [dive1],
      items: [
        item('breakfast', DateTime.utc(2026, 4, 12, 7)),
        item('lunch', DateTime.utc(2026, 4, 12, 12)),
      ],
    );
    expect(groups.map(describe), ['4-12:breakfast', '4-12:lunch']);
  });

  test('a run crossing midnight splits into two day groups', () {
    final groups = buildTripGalleryGroups(
      dives: const [],
      items: [
        item('late', DateTime.utc(2026, 4, 12, 23, 30)),
        item('later', DateTime.utc(2026, 4, 13, 0, 30)),
      ],
    );
    expect(groups.map(describe), ['4-12:late', '4-13:later']);
  });

  test('a trip with only trip rows is all day groups', () {
    final groups = buildTripGalleryGroups(
      dives: const [],
      items: [
        item('a', DateTime.utc(2026, 4, 12, 8)),
        item('b', DateTime.utc(2026, 4, 12, 9)),
      ],
    );
    expect(groups.map(describe), ['4-12:a,b']);
    expect(groups.single.key, startsWith('day:2026-04-12'));
  });

  test("a dive's photo from before its entry keeps the dive ahead of a "
      'later trip photo', () {
    final groups = buildTripGalleryGroups(
      dives: [dive1],
      items: [
        // The pre-dive buffer: matched to the dive, before its 09:00 entry.
        item('kit-up', DateTime.utc(2026, 4, 12, 8, 35), diveId: 'd1'),
        item('boat', DateTime.utc(2026, 4, 12, 8, 50)),
      ],
    );
    expect(groups.map(describe), ['d1:kit-up', '4-12:boat']);
  });

  test('a trip photo at the exact entry time ends its run there', () {
    final groups = buildTripGalleryGroups(
      dives: [dive1],
      items: [
        item('at-entry', DateTime.utc(2026, 4, 12, 9)),
        item('later', DateTime.utc(2026, 4, 12, 9, 30)),
        item('r1', DateTime.utc(2026, 4, 12, 9, 10), diveId: 'd1'),
      ],
    );
    expect(groups.map(describe), ['4-12:at-entry', 'd1:r1', '4-12:later']);
  });

  test('two trip photos at one instant stay in one run', () {
    final groups = buildTripGalleryGroups(
      dives: [dive1],
      items: [
        item('a', DateTime.utc(2026, 4, 12, 9)),
        item('b', DateTime.utc(2026, 4, 12, 9)),
      ],
    );
    expect(groups.map(describe), ['4-12:a,b']);
  });

  // Issue #5272: a photo can be on a dive off the trip and one on it.
  test('a photo first on a dive off the trip shows under its trip dive', () {
    final both = item('both', DateTime.utc(2026, 4, 12, 14, 10)).copyWith(
      owners: const MediaOwners([
        MediaOwnerRef(MediaOwnerKind.dive, 'elsewhere'),
        MediaOwnerRef(MediaOwnerKind.dive, 'd2'),
      ]),
    );
    final groups = buildTripGalleryGroups(dives: [dive1, dive2], items: [both]);
    expect(groups.map(describe), ['d2:both']);
  });

  test('an empty trip is no groups', () {
    expect(buildTripGalleryGroups(dives: [dive1], items: const []), isEmpty);
  });

  test('a new earlier run on a day leaves the later run its key', () {
    // The gallery keeps a collapsed group by its key, so a photo that
    // arrives before the first dive must not hand the dinner run's key to
    // another run.
    final dinner = item('dinner', DateTime.utc(2026, 4, 12, 20));
    final r1 = item('r1', DateTime.utc(2026, 4, 12, 9, 10), diveId: 'd1');
    String dinnerKey(List<MediaItem> items) => buildTripGalleryGroups(
      dives: [dive1],
      items: items,
    ).whereType<TripDayGalleryGroup>().last.key;

    final before = dinnerKey([r1, dinner]);
    final after = dinnerKey([
      item('breakfast', DateTime.utc(2026, 4, 12, 7)),
      r1,
      dinner,
    ]);
    expect(after, before);
  });

  test('a dive group is keyed by its dive', () {
    final groups = buildTripGalleryGroups(
      dives: [dive1],
      items: [item('r1', DateTime.utc(2026, 4, 12, 9, 10), diveId: 'd1')],
    );
    expect(groups.single.key, 'dive:d1');
  });
}
