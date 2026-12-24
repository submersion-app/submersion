import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_day/domain/dive_day_dives.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// Dive times are the dive's wall clock flagged UTC, as stored.
DateTime at(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour, minute);

Dive dive(
  String id, {
  required DateTime entry,
  DateTime? exit,
  bool isDraft = false,
  bool isPlanned = false,
  GeoPoint? entryLocation,
  Duration? runtime,
}) => Dive(
  id: id,
  dateTime: entry,
  entryTime: entry,
  exitTime: exit,
  isDraft: isDraft,
  isPlanned: isPlanned,
  entryLocation: entryLocation,
  runtime: runtime,
);

/// The dives of a dive day (#6052).
void main() {
  final today = at(22, 14, 30);

  group('diveDayDives', () {
    test('keeps a dive entered today and drops the days either side', () {
      final dives = [
        dive('yesterday', entry: at(21, 10), exit: at(21, 11)),
        dive('today', entry: at(22, 9), exit: at(22, 10)),
        dive('tomorrow', entry: at(23, 9)),
      ];
      expect(diveDayDives(dives, today: today).map((d) => d.id), ['today']);
    });

    test('keeps a dive entered late yesterday that surfaced today', () {
      final night = dive('night', entry: at(21, 23, 40), exit: at(22, 0, 30));
      expect(diveDayDives([night], today: today), [night]);
    });

    test('drops a dive still open from yesterday: it has no exit today', () {
      final open = dive('open', entry: at(21, 23, 40));
      expect(diveDayDives([open], today: today), isEmpty);
    });

    test('keeps a dive logged by hand late yesterday whose runtime ends '
        'today, though it has no exit time', () {
      final night = dive(
        'night',
        entry: at(21, 23, 40),
        runtime: const Duration(minutes: 50),
      );
      final evening = dive(
        'evening',
        entry: at(21, 20),
        runtime: const Duration(minutes: 50),
      );
      expect(diveDayDives([evening, night], today: today), [night]);
    });

    test('drops a plan not yet dived, keeps a draft and a logged dive', () {
      final dives = [
        dive('plan', entry: at(22, 15), isPlanned: true),
        dive('draft', entry: at(22, 9), exit: at(22, 10), isDraft: true),
        dive('logged', entry: at(22, 11), exit: at(22, 12)),
      ];
      expect(diveDayDives(dives, today: today).map((d) => d.id), [
        'draft',
        'logged',
      ]);
    });

    test('orders oldest entry first, whatever order they came in', () {
      final dives = [
        dive('c', entry: at(22, 13)),
        dive('a', entry: at(22, 8), exit: at(22, 9)),
        dive('b', entry: at(22, 10), exit: at(22, 11)),
      ];
      expect(diveDayDives(dives, today: today).map((d) => d.id), [
        'a',
        'b',
        'c',
      ]);
    });

    test('the time of day in today does not matter', () {
      final early = dive('early', entry: at(22, 0, 1), exit: at(22, 0, 40));
      final late = dive('late', entry: at(22, 23, 50));
      expect(diveDayDives([late, early], today: at(22, 0)), [early, late]);
      expect(diveDayDives([late, early], today: at(22, 23, 59)), [early, late]);
    });
  });

  group('lastSurfaced', () {
    test('is the dive with the latest exit', () {
      final first = dive('first', entry: at(22, 8), exit: at(22, 9));
      final second = dive('second', entry: at(22, 10), exit: at(22, 11));
      expect(lastSurfaced([first, second]), second);
    });

    test('ignores a dive still open', () {
      final first = dive('first', entry: at(22, 8), exit: at(22, 9));
      final open = dive('open', entry: at(22, 10));
      expect(lastSurfaced([first, open]), first);
    });

    test('is null with no dive surfaced', () {
      expect(lastSurfaced(const []), isNull);
      expect(lastSurfaced([dive('open', entry: at(22, 10))]), isNull);
    });

    test('counts a dive logged by hand with a runtime and no exit time', () {
      final marked = dive(
        'marked',
        entry: at(22, 8),
        exit: at(22, 9),
        isDraft: true,
      );
      final byHand = dive(
        'by hand',
        entry: at(22, 10),
        runtime: const Duration(minutes: 45),
      );
      expect(lastSurfaced([marked, byHand]), byHand);
      expect(lastSurfaced([byHand, marked]), byHand);
    });
  });

  group('surfacedAt', () {
    test('is the exit time when the dive has one', () {
      final marked = dive(
        'marked',
        entry: at(22, 8),
        exit: at(22, 9),
        runtime: const Duration(minutes: 40),
      );
      expect(surfacedAt(marked), at(22, 9));
    });

    test('is the entry plus the runtime for a logged dive with no exit', () {
      final byHand = dive(
        'by hand',
        entry: at(22, 10),
        runtime: const Duration(minutes: 45),
      );
      expect(surfacedAt(byHand), at(22, 10, 45));
    });

    test('is null for a draft still in the water, whatever runtime the plan '
        'it adopted left it', () {
      final open = dive(
        'open',
        entry: at(22, 10),
        isDraft: true,
        runtime: const Duration(minutes: 45),
      );
      expect(surfacedAt(open), isNull);
    });

    test('is null for a logged dive with neither an exit nor a runtime', () {
      expect(surfacedAt(dive('bare', entry: at(22, 10))), isNull);
    });
  });

  group('DiveDaySummary', () {
    test('counts dives, positions and drafts waiting for a download', () {
      final summary = DiveDaySummary.of([
        dive(
          'a',
          entry: at(22, 8),
          exit: at(22, 9),
          isDraft: true,
          entryLocation: const GeoPoint(24.95, -80.45),
        ),
        dive(
          'b',
          entry: at(22, 10),
          exit: at(22, 11),
          entryLocation: const GeoPoint(24.96, -80.46),
        ),
        dive('c', entry: at(22, 13), exit: at(22, 14)),
      ]);
      expect(summary.dives, 3);
      expect(summary.withPosition, 2);
      expect(summary.awaitingDownload, 1);
    });

    test('an empty day counts nothing', () {
      final summary = DiveDaySummary.of(const []);
      expect(summary.dives, 0);
      expect(summary.withPosition, 0);
      expect(summary.awaitingDownload, 0);
    });
  });
}
