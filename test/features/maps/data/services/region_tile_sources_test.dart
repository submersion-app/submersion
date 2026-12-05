import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/maps/data/noaa_chart_wms.dart';
import 'package:submersion/features/maps/data/services/region_tile_sources.dart';

void main() {
  group('regionTileSources', () {
    test('Nautical with NOAA in feet saves base, labels and charts', () {
      final sources = regionTileSources(
        style: MapStyle.nautical,
        noaa: true,
        unit: DepthUnit.feet,
      );
      expect(sources, hasLength(3));
      expect(sources[0].urlTemplate, contains('World_Ocean_Base'));
      expect(sources[1].urlTemplate, contains('World_Ocean_Reference'));
      expect(sources[2].wms, isNotNull);
      expect(sources[2].cacheKey, noaaChartCacheKey(DepthUnit.feet));
      expect(sources.map((s) => s.maxNativeZoom), [13, 13, 17]);
    });

    test('a street map without NOAA saves the basemap alone', () {
      final sources = regionTileSources(
        style: MapStyle.openStreetMap,
        noaa: false,
        unit: DepthUnit.meters,
      );
      expect(sources, hasLength(1));
      expect(sources.single.urlTemplate, contains('openstreetmap'));
      expect(sources.single.maxNativeZoom, 19);
    });

    test('seamarks are never saved', () {
      for (final style in MapStyle.values) {
        for (final noaa in [true, false]) {
          final sources = regionTileSources(
            style: style,
            noaa: noaa,
            unit: DepthUnit.meters,
          );
          expect(
            sources.where((s) => s.cacheKey.contains('openseamap')),
            isEmpty,
          );
        }
      }
    });
  });

  group('sourceZoomRange', () {
    const ocean = RegionTileSource.template('o', maxNativeZoom: 13);

    test('keeps a range the source has tiles for', () {
      expect(sourceZoomRange(ocean, 8, 12), (min: 8, max: 12));
    });

    test('stops at the source\'s native zoom', () {
      expect(sourceZoomRange(ocean, 8, 16), (min: 8, max: 13));
    });

    test('a range wholly above the cap saves the cap level, which the map '
        'stretches to show those zooms', () {
      expect(sourceZoomRange(ocean, 14, 16), (min: 13, max: 13));
    });
  });

  group('RegionDownloadTally', () {
    test('adds each finished source to the next one\'s progress', () {
      final tally = RegionDownloadTally([100, 40]);
      expect(tally.totalTiles, 140);

      var p = tally.progressOf(0, attempted: 50, failed: 2, tilesPerSecond: 9);
      expect(p.downloadedTiles, 50);
      expect(p.totalTiles, 140);
      expect(p.failedTiles, 2);
      expect(p.isComplete, isFalse);

      p = tally.progressOf(0, attempted: 100, failed: 3, tilesPerSecond: 9);
      expect(p.isComplete, isFalse, reason: 'a second source is still to come');
      tally.finishSource(0);

      p = tally.progressOf(1, attempted: 40, failed: 1, tilesPerSecond: 4);
      expect(p.downloadedTiles, 140);
      expect(p.failedTiles, 4);
      expect(p.isComplete, isTrue);
    });

    test('a source with nothing to fetch adds nothing', () {
      final tally = RegionDownloadTally([0, 10]);
      tally.finishSource(0);
      final p = tally.progressOf(
        1,
        attempted: 10,
        failed: 0,
        tilesPerSecond: 1,
      );
      expect(p.downloadedTiles, 10);
      expect(p.isComplete, isTrue);
    });
  });

  group('RegionSourceSequence', () {
    ({
      RegionSourceSequence sequence,
      List<int> launched,
      List<void Function()> done,
      List<int> sourcesDone,
      List<String> events,
    })
    build({int count = 3, int? failAt}) {
      final launched = <int>[];
      final done = <void Function()>[];
      final sourcesDone = <int>[];
      final events = <String>[];
      final sequence = RegionSourceSequence(
        sourceCount: count,
        launch: (index, onDone) {
          if (index == failAt) throw StateError('no start');
          launched.add(index);
          done.add(onDone);
        },
        onSourceDone: sourcesDone.add,
        onFinished: () => events.add('finished'),
        onError: (e, _) => events.add('error'),
      );
      return (
        sequence: sequence,
        launched: launched,
        done: done,
        sourcesDone: sourcesDone,
        events: events,
      );
    }

    test('runs each source after the one before it ends', () {
      final run = build();
      run.sequence.start();
      expect(run.launched, [0]);
      run.done[0]();
      expect(run.launched, [0, 1]);
      run.done[1]();
      run.done[2]();
      expect(run.launched, [0, 1, 2]);
      expect(run.sourcesDone, [0, 1, 2]);
      expect(run.events, ['finished']);
    });

    test('a cancel stops the sequence even when the running source then '
        'reports its end', () {
      final run = build();
      run.sequence.start();
      run.sequence.cancel();
      // FMTC closes a cancelled download's stream, which ends the source.
      run.done[0]();
      expect(run.launched, [0]);
      expect(run.sourcesDone, isEmpty);
      expect(run.events, isEmpty);
      expect(run.sequence.isCancelled, isTrue);
    });

    test('a source that cannot start ends the sequence with its error', () {
      final run = build(failAt: 1);
      run.sequence.start();
      run.done[0]();
      expect(run.launched, [0]);
      expect(run.events, ['error', 'finished']);
    });
  });
}
