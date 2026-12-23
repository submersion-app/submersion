import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_route_providers.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';

void main() {
  final start = DateTime.utc(2025, 3, 10, 9);

  test(
    'the line providers are released when no layer watches them, so '
    'the decoded tracks they hold are not kept for the app\'s life',
    () async {
      var hydrations = 0;
      final container = ProviderContainer(
        overrides: [
          mapRoutesProvider.overrideWith(
            (ref) async => MapRoutes(
              [
                MapRouteRef(
                  id: 'n1',
                  start: start,
                  anchor: const LatLng(12, -68),
                ),
              ],
              1,
              0,
            ),
          ),
          navTrackByIdProvider.overrideWith((ref, id) async {
            hydrations++;
            return null as NavTrack?;
          }),
          mapTracksProvider.overrideWith((ref) async => MapTracks.empty),
        ],
      );
      addTearDown(container.dispose);

      final routes = container.listen(mapRouteLinesProvider, (_, _) {});
      final tracks = container.listen(mapTrackLinesProvider, (_, _) {});
      await container.read(mapRoutesProvider.future);
      await Future<void>.delayed(Duration.zero);
      expect(hydrations, 1);
      expect(container.exists(mapRouteLinesProvider), isTrue);

      routes.close();
      tracks.close();
      await Future<void>.delayed(Duration.zero);
      expect(container.exists(mapRouteLinesProvider), isFalse);
      expect(container.exists(mapTrackLinesProvider), isFalse);
    },
  );

  test('a track\'s drawn line is worked out once, not again each time '
      'another track arrives', () async {
    NavTrack track(String id) => NavTrack(
      id: id,
      source: NavTrackSource.seacraftEnc,
      startTime: start.millisecondsSinceEpoch,
      endTime: start.add(const Duration(minutes: 40)).millisecondsSinceEpoch,
      pointCount: 0,
      createdAt: start,
      updatedAt: start,
    );
    final late = Completer<NavTrack?>();
    final container = ProviderContainer(
      overrides: [
        mapRoutesProvider.overrideWith(
          (ref) async => MapRoutes(
            [
              for (final id in ['a', 'b'])
                MapRouteRef(
                  id: id,
                  start: start,
                  anchor: const LatLng(12, -68),
                ),
            ],
            2,
            0,
          ),
        ),
        navTrackByIdProvider.overrideWith(
          (ref, id) => id == 'a' ? Future.value(track('a')) : late.future,
        ),
      ],
    );
    addTearDown(container.dispose);

    final lines = container.listen(mapRouteLinesProvider, (_, _) {});
    await container.read(mapRoutesProvider.future);
    await Future<void>.delayed(Duration.zero);
    final first = lines.read();
    expect(first.keys, ['a']);

    late.complete(track('b'));
    await Future<void>.delayed(Duration.zero);
    final second = lines.read();
    expect(second.keys, ['a', 'b']);
    // The same list object: the first track was not corrected again.
    expect(identical(second['a'], first['a']), isTrue);
  });
}
