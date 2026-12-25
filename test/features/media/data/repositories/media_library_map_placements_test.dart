import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/media/data/repositories/media_library_repository.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

import '../../../../helpers/test_database.dart';
import '../../../insights/data/repositories/map_test_seed.dart';

void main() {
  late MediaRepository media;
  late MediaLibraryRepository library;
  late MapTestSeed seed;
  var counter = 0;

  setUp(() async {
    final db = await setUpTestDatabase();
    media = MediaRepository();
    library = MediaLibraryRepository();
    seed = MapTestSeed(db);
    counter = 0;
  });

  tearDown(tearDownTestDatabase);

  final taken = DateTime.utc(2025, 3, 10, 9);

  Future<String> add({
    String? diveId,
    String? siteId,
    (double, double)? own,
    MediaType type = MediaType.photo,
    DateTime? takenAt,
  }) async {
    final saved = await media.createMedia(
      MediaItem(
        id: '',
        diveId: diveId,
        siteId: siteId,
        filePath: p.join('photos', 'p${counter++}.jpg'),
        mediaType: type,
        latitude: own?.$1,
        longitude: own?.$2,
        takenAt: takenAt ?? taken,
        createdAt: taken,
        updatedAt: taken,
      ),
    );
    return saved.id;
  }

  test('own GPS wins, then the dive\'s entry fix, then its site, then an '
      'attached site', () async {
    final site = await seed.site(lat: 12.08, lon: -68.28);
    final attached = await seed.site(lat: 12.5, lon: -68.5);
    final withEntry = await seed.dive(siteId: site, entryFix: (12.09, -68.29));
    final siteOnly = await seed.dive(siteId: site);

    final own = await add(diveId: withEntry, own: (12.1, -68.3));
    final entry = await add(diveId: withEntry);
    final bySite = await add(diveId: siteOnly);
    final byAttached = await add(siteId: attached);

    final result = await library.getMapPlacements(diverId: null);
    final points = {for (final p in result.placed) p.id: p.point};
    expect(points[own], const LatLng(12.1, -68.3));
    expect(points[entry], const LatLng(12.09, -68.29));
    expect(points[bySite], const LatLng(12.08, -68.28));
    expect(points[byAttached], const LatLng(12.5, -68.5));
    expect(result.unplaced, isEmpty);
  });

  test('an implausible own fix falls through to the dive\'s site', () async {
    final site = await seed.site(lat: 12.08, lon: -68.28);
    final dive = await seed.dive(siteId: site);
    final photo = await add(diveId: dive, own: (0, 0));

    final placed = (await library.getMapPlacements(diverId: null)).placed;
    expect(placed.single.id, photo);
    expect(placed.single.point, const LatLng(12.08, -68.28));
  });

  test('a row with no position is returned as unplaced with its '
      'dives', () async {
    final dive = await seed.dive(siteId: null);
    await add(diveId: dive);
    await add();

    final result = await library.getMapPlacements(diverId: null);
    expect(result.placed, isEmpty);
    expect(result.unplaced, hasLength(2));
    expect(result.unplaced.where((d) => d.isEmpty), hasLength(1));
    expect(result.unplaced.where((d) => d.contains(dive)), hasLength(1));
  });

  test('a video is a map row and a document is not', () async {
    final site = await seed.site();
    final dive = await seed.dive(siteId: site);
    final video = await add(diveId: dive, type: MediaType.video);
    await add(diveId: dive, type: MediaType.document);

    final result = await library.getMapPlacements(diverId: null);
    expect([for (final p in result.placed) p.id], [video]);
    expect(result.unplaced, isEmpty);
  });

  test('a photo on two dives carries both, and its taken date', () async {
    final site = await seed.site();
    final first = await seed.dive(siteId: site);
    final second = await seed.dive(siteId: site);
    final photo = await add(diveId: first, takenAt: DateTime.utc(2025, 4, 2));
    await MediaOwnerLinkRepository().link(
      photo,
      MediaOwnerRef(MediaOwnerKind.dive, second),
    );

    final placed = (await library.getMapPlacements(diverId: null)).placed;
    expect(placed.single.diveIds, {first, second});
    expect(placed.single.takenAt, DateTime.utc(2025, 4, 2));
  });

  test("another diver's dive photo is left out", () async {
    final me = await seed.diver();
    final other = await seed.diver(name: 'Other');
    final site = await seed.site();
    final mine = await add(
      diveId: await seed.dive(siteId: site, diverId: me),
    );
    await add(
      diveId: await seed.dive(siteId: site, diverId: other),
    );

    final placed = (await library.getMapPlacements(diverId: me)).placed;
    expect([for (final p in placed) p.id], [mine]);
  });

  test('the result matches getMapPoints for the same rows', () async {
    final site = await seed.site(lat: 12.08, lon: -68.28);
    final attached = await seed.site(lat: 12.5, lon: -68.5);
    final dive = await seed.dive(siteId: site, entryFix: (12.09, -68.29));
    await add(diveId: dive, own: (12.1, -68.3));
    await add(diveId: dive);
    await add(diveId: await seed.dive(siteId: site));
    await add(siteId: attached);
    await add(diveId: await seed.dive(siteId: null));

    final points = await library.getMapPoints(diverId: null);
    final placements = await library.getMapPlacements(diverId: null);
    expect(
      {for (final p in placements.placed) p.id: p.point},
      {for (final p in points) p.entry.item.id: p.point},
    );
    expect(placements.unplaced, hasLength(1));
  });
}
