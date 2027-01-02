import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';

void main() {
  List<int> months(Map<int, int> byMonth) => [
    for (var m = 1; m <= 12; m++) byMonth[m] ?? 0,
  ];

  group('months', () {
    test('months add', () {
      expect(
        addMonths([
          months({1: 1}),
          months({1: 2, 2: 3}),
        ]),
        months({1: 3, 2: 3}),
      );
      expect(addMonths(const []), List.filled(12, 0));
    });

    test('a month steps against the site\'s own busiest', () {
      expect(monthStep(0, 22), 0);
      expect(monthStep(1, 22), 1);
      expect(monthStep(6, 22), 2);
      expect(monthStep(11, 22), 2);
      expect(monthStep(12, 22), 3);
      expect(monthStep(22, 22), 4);
      // A site with one dive in all is as strong as a busy site's best month.
      expect(monthStep(1, 1), 4);
      expect(monthStep(0, 0), 0);
    });

    test('a site with one month', () {
      final july = months({7: 5});
      expect(busiestMonthIndex(july), 6);
      expect(monthsWithDives(july), 1);
      expect(busiestMonthIndex(months({})), -1);
      expect(monthsWithDives(months({})), 0);
      // The first of two equally busy months.
      expect(busiestMonthIndex(months({3: 4, 9: 4})), 2);
    });
  });

  group('buddies', () {
    test('buddies rank by dives, then label, then id', () {
      final ranked = rankBuddies(
        {'a': 'Kim', 'b': 'Alex', 'c': 'Sam'},
        const [
          MapBuddySite(byBuddy: {'a': 2, 'b': 5}, dives: 6),
          MapBuddySite(byBuddy: {'a': 3, 'c': 9}, dives: 9),
        ],
      );
      expect([for (final b in ranked) b.id], ['c', 'b', 'a']);
      expect([for (final b in ranked) b.dives], [9, 5, 5]);
      expect(ranked.first.label, 'Sam');

      final namesakes = rankBuddies(
        {'z': 'Kim', 'y': 'Kim'},
        const [
          MapBuddySite(byBuddy: {'z': 1, 'y': 1}, dives: 1),
        ],
      );
      expect([for (final b in namesakes) b.id], ['y', 'z']);
    });

    test('equally frequent buddies rank by name as the app sorts names', () {
      final ranked = rankBuddies(
        {'1': 'Zoe', '2': '\u00c9lodie', '3': 'adam'},
        const [
          MapBuddySite(byBuddy: {'1': 1, '2': 1, '3': 1}, dives: 1),
        ],
      );
      expect([for (final b in ranked) b.id], ['3', '2', '1']);
    });

    test('only the first seven are coloured', () {
      final data = MapBuddies(
        diverId: 'me',
        buddies: [
          for (var i = 0; i < 9; i++)
            MapBuddy(id: '$i', label: 'B$i', dives: 9 - i),
        ],
        bySite: const {},
      );
      expect(data.colouredIds, ['0', '1', '2', '3', '4', '5', '6']);
    });

    test('arcs are shares of all the links', () {
      final arcs = buddyArcs(
        const MapBuddySite(
          byBuddy: {'b': 2, 'a': 6},
          unnamed: 1,
          noBuddy: 1,
          dives: 9,
        ),
        ['a'],
      );
      expect(
        [for (final a in arcs) a.kind],
        [
          MapBuddyArcKind.buddy,
          MapBuddyArcKind.others,
          MapBuddyArcKind.noBuddy,
        ],
      );
      expect(arcs[0].buddyId, 'a');
      expect(arcs[0].colourIndex, 0);
      expect(arcs[0].start, 0);
      expect(arcs[0].sweep, closeTo(0.6, 1e-9));
      expect(arcs[1].count, 3);
      expect(arcs[1].start, closeTo(0.6, 1e-9));
      expect(arcs[1].sweep, closeTo(0.3, 1e-9));
      expect(arcs[2].start, closeTo(0.9, 1e-9));
      expect(arcs[2].sweep, closeTo(0.1, 1e-9));
    });

    test('a dive under two buddies lengthens both arcs', () {
      final arcs = buddyArcs(
        const MapBuddySite(byBuddy: {'a': 4, 'b': 4}, dives: 4),
        ['a', 'b'],
      );
      expect([for (final a in arcs) a.sweep], [0.5, 0.5]);
      expect([for (final a in arcs) a.colourIndex], [0, 1]);
    });

    test('a site whose dives all have no buddy is one full pale arc', () {
      final arc = buddyArcs(const MapBuddySite(noBuddy: 3, dives: 3), [
        'a',
      ]).single;
      expect(arc.kind, MapBuddyArcKind.noBuddy);
      expect(arc.start, 0);
      expect(arc.sweep, 1);
      expect(buddyArcs(const MapBuddySite(dives: 0), ['a']), isEmpty);
    });

    test('no slice of the ring is thinner than the least, and together they '
        'still fill it', () {
      for (final shares in [
        [0.5, 0.5],
        [0.99, 0.01],
        [700 / 801, 2 / 801, 1 / 801, 1 / 801, 97 / 801],
        // Widening the thin ones brings 0.041 under as well.
        [0.941, 0.041, 0.009, 0.009],
      ]) {
        final slices = ringSlices(shares, 0.04);
        var end = 0.0;
        for (final slice in slices) {
          expect(slice.start, closeTo(end, 1e-9), reason: '$shares');
          expect(slice.sweep, greaterThan(0.04 - 1e-9), reason: '$shares');
          end = slice.start + slice.sweep;
        }
        expect(end, closeTo(1, 1e-9), reason: '$shares');
      }
      // Nothing thin: every slice keeps its share.
      expect(
        [
          for (final s in ringSlices([0.25, 0.75], 0.04)) s.sweep,
        ],
        [0.25, 0.75],
      );
      expect(ringSlices([1], 0.04).single.sweep, 1);
      // No room for every one at the least: as they are.
      expect(
        [
          for (final s in ringSlices([0.9, 0.1], 0.5)) s.sweep,
        ],
        [0.9, 0.1],
      );
    });

    test('the one-buddy share is of the site\'s dives', () {
      const site = MapBuddySite(byBuddy: {'a': 30}, noBuddy: 90, dives: 120);
      expect(buddyShare(site, 'a'), 0.25);
      expect(buddyShare(site, 'b'), isNull);
    });

    test('combining adds every count', () {
      expect(
        MapBuddySite.combine(const [
          MapBuddySite(byBuddy: {'a': 1}, unnamed: 1, noBuddy: 2, dives: 4),
          MapBuddySite(byBuddy: {'a': 2, 'b': 5}, noBuddy: 1, dives: 6),
        ]),
        const MapBuddySite(
          byBuddy: {'a': 3, 'b': 5},
          unnamed: 1,
          noBuddy: 3,
          dives: 10,
        ),
      );
      expect(MapBuddySite.combine(const []), const MapBuddySite(dives: 0));
    });
  });
}
