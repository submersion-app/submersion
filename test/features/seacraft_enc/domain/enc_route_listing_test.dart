import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/seacraft_enc/domain/enc_route_listing.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_session.dart';

void main() {
  final listing = [
    const EncFileEntry('001.DAT', 3600),
    const EncFileEntry('001.LOC', 480),
    const EncFileEntry('001.T', 300),
    const EncFileEntry('002.DAT', 0),
    const EncFileEntry('002.LOC', 160),
    const EncFileEntry('013.DAT', 72000),
    const EncFileEntry('013.T', 200),
    const EncFileEntry('SETUP.CFG', 50),
  ];

  test('groups the files into routes, newest number first', () {
    final routes = encRoutesFrom(listing);

    expect(routes.map((r) => r.number), ['013', '002', '001']);
    final first = routes.last;
    expect(first.datSize, 3600);
    expect(first.locSize, 480);
    expect(first.settingsSize, 300);
    expect(first.hasGps, isTrue);
    expect(first.totalBytes, 4380);
    expect(routes[1].hasRecording, isFalse);
    expect(routes.first.hasGps, isFalse);
  });

  test('estimates the download from the block count', () {
    final route = encRoutesFrom(listing).last;
    // 50 DAT blocks, 10 LOC blocks, 7 settings blocks, a quarter second each.
    expect(route.estimatedDuration, const Duration(milliseconds: 67 * 250));
  });

  test('preselects every recording not yet imported', () {
    final routes = encRoutesFrom(listing);

    expect(preselectedEncRoutes(routes, const {}), {'013', '001'});
  });

  test('counts a route as imported only with all its samples', () {
    final routes = encRoutesFrom(listing);
    final stored = {
      'enc:001': {100},
      // Imported from the official CSV, which dropped records.
      'enc:013': {1990},
    };

    expect(isEncRouteImported(routes.last, stored), isTrue);
    expect(isEncRouteImported(routes.first, stored), isFalse);
    expect(preselectedEncRoutes(routes, stored), {'013'});
  });

  test('a GPS-only route is never selected nor imported', () {
    final gpsOnly = encRoutesFrom(listing)[1];
    expect(
      isEncRouteImported(gpsOnly, const {
        'enc:002': {0},
      }),
      isFalse,
    );
    expect(preselectedEncRoutes([gpsOnly], const {}), isEmpty);
  });

  test('a recording of a single sample counts as none', () {
    final routes = encRoutesFrom(const [
      EncFileEntry('004.DAT', 36),
      EncFileEntry('005.DAT', 72),
    ]);

    expect(routes.map((r) => r.hasRecording), [isTrue, isFalse]);
    expect(preselectedEncRoutes(routes, const {}), {'005'});
  });
}
