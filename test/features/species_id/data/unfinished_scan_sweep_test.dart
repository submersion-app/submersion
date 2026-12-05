import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/unfinished_scan_sweep.dart';

import 'media_identification_service_fixtures.dart';

/// Carrying on, after a restart, the video scans this device left
/// unfinished (issue #5334).
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('carryOnCutoff', () {
    test('is written on first use and never moved after', () async {
      final prefs = await SharedPreferences.getInstance();
      final first = await carryOnCutoff(
        prefs,
        () => DateTime.utc(2026, 12, 4, 10),
      );
      final later = await carryOnCutoff(prefs, () => DateTime.utc(2026, 12, 9));
      expect(first, DateTime.utc(2026, 12, 4, 10));
      expect(later, first);
      expect(
        prefs.getInt(carryOnCutoffKey),
        DateTime.utc(2026, 12, 4, 10).millisecondsSinceEpoch,
      );
    });
  });

  group('resumeUnfinishedScans', () {
    final cutoff = DateTime.utc(2026, 12, 4);
    const here = GeoPoint(20.5, -86.9);
    late List<CarryOnItem> queued;
    ({String? deviceId, DateTime since})? asked;

    setUp(() {
      queued = [];
      asked = null;
    });

    MediaItem video(String id) => photo(id, type: MediaType.video);

    var generation = 0;

    Future<int> sweep({
      bool available = true,
      List<String> unfinished = const ['v2', 'v1', 'gone'],
      bool switchLogbook = false,
      bool skipOne = false,
    }) => resumeUnfinishedScans(
      available: () async => available,
      databaseGeneration: () => generation,
      deviceId: () async => 'dev-a',
      cutoff: () async => cutoff,
      unfinished: ({required deviceId, required since}) async {
        asked = (deviceId: deviceId, since: since);
        return unfinished;
      },
      mediaByIds: (ids) async => [
        for (final id in ids)
          if (id != 'gone') video(id),
      ],
      locationOf: (item) async {
        if (switchLogbook) generation++;
        return item.id == 'v1' ? here : null;
      },
      carryOn: (items) {
        queued.addAll(items);
        return skipOne ? items.length - 1 : items.length;
      },
    );

    test('asks for this device scans since the cutoff', () async {
      await sweep();
      expect(asked, (deviceId: 'dev-a', since: cutoff));
    });

    test('queues them in the order found, with their places, skipping '
        'deleted media', () async {
      expect(await sweep(), 2);
      expect([for (final q in queued) q.item.id], ['v2', 'v1']);
      expect([for (final q in queued) q.location], [null, here]);
    });

    test('does nothing when scans are not carried on here', () async {
      expect(await sweep(available: false), 0);
      expect(asked, isNull);
      expect(queued, isEmpty);
    });

    test('queues nothing when another logbook opened meanwhile', () async {
      expect(await sweep(switchLogbook: true), 0);
      expect(queued, isEmpty);
    });

    test('counts only what the service queued', () async {
      expect(await sweep(skipOne: true), 1);
    });

    test('queues nothing with nothing unfinished', () async {
      expect(await sweep(unfinished: const []), 0);
      expect(queued, isEmpty);
    });
  });
}
