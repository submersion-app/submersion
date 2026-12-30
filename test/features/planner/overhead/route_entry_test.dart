import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/overhead/route_entry_resolver.dart';

/// The route as the diver enters it, in the order it is dived (issue #6156):
/// what a row takes with it, what a segment takes over from before it, and
/// the markers the route is built from.
RouteJunction _t(String after, String label, {String? id}) => RouteJunction(
  id: id ?? '$label-$after',
  afterSegmentId: after,
  label: label,
);

List<String> _rows(RouteEntry entry, List<String> order) => [
  for (final row in entry.rows(order))
    switch (row) {
      SegmentRow(:final segmentId) => segmentId,
      JunctionRow(:final junction) => junction.label,
    },
];

void main() {
  const order = ['a', 'b', 'c', 'd'];

  group('rows', () {
    test(
      'Ts lie between the segments, in list order, and one at the start',
      () {
        final entry = RouteEntry(
          junctions: [
            _t('b', 'T1'),
            _t('b', 'T2'),
            _t('', 'T0'),
            _t('gone', 'X'),
          ],
        );
        expect(_rows(entry, order), ['T0', 'a', 'b', 'T1', 'T2', 'c', 'd']);
        expect(_rows(RouteEntry.empty, const []), isEmpty);
      },
    );

    test('a deleted segment leaves its T, reached that much earlier', () {
      final entry = RouteEntry(
        junctions: [_t('a', 'T1'), _t('b', 'T2')],
        segments: const {'b': SegmentRoute(headingDeg: 90)},
      );
      final without = entry.withoutSegment('b', order);
      expect(_rows(without, const ['a', 'c', 'd']), [
        'a',
        'T1',
        'T2',
        'c',
        'd',
      ]);
      expect(without.segments, isEmpty);
      // The first segment gone, its T is at the start.
      final first = entry.withoutSegment('a', order);
      expect(first.junctions.first.afterSegmentId, RouteJunction.atStart);
    });

    group('what later segments took over stays when one is deleted:', () {
      test('current and heading, with a T between them or not', () {
        final entry = RouteEntry(
          junctions: [_t('b', 'T1')],
          segments: const {
            'a': SegmentRoute(headingDeg: 90, againstMetersPerMinute: -10),
          },
        );
        final without = routeWithoutSegment(entry, 'a', order);
        expect(without.segments, const {
          'b': SegmentRoute(headingDeg: 90, againstMetersPerMinute: -10),
        });
        final r = resolveRouteEntry(without, const ['b', 'c', 'd']);
        expect(r['d']!.againstMetersPerMinute, -10);

        // The T itself then comes first: only the segment after it can keep
        // the current.
        final first = routeWithoutSegment(
          RouteEntry(junctions: [_t('a', 'T1')], segments: entry.segments),
          'a',
          order,
        );
        expect(first.segments, const {
          'b': SegmentRoute(againstMetersPerMinute: -10),
        });
      });

      test('still water after a current too', () {
        const entry = RouteEntry(
          segments: {
            'a': SegmentRoute(againstMetersPerMinute: 5),
            'b': SegmentRoute(againstMetersPerMinute: 0),
          },
        );
        final without = routeWithoutSegment(entry, 'b', order);
        expect(without.segment('c').againstMetersPerMinute, 0);
        expect(without.segment('d'), SegmentRoute.empty);
      });

      test('the T it started at, unless the next one has its own', () {
        RouteEntry entry({String? next, bool tBetween = false}) => RouteEntry(
          junctions: [
            _t('a', 'T1'),
            _t('a', 'T2'),
            if (tBetween) _t('c', 'T3'),
          ],
          segments: {
            'c': const SegmentRoute(startsAt: 'T1'),
            if (next != null) 'd': SegmentRoute(startsAt: next),
          },
        );
        String? start(RouteEntry e) =>
            routeWithoutSegment(e, 'c', order).segment('d').startsAt;
        expect(start(entry()), 'T1');
        expect(start(entry(next: 'T2')), 'T2');
        // A T between them is at T1 now, and the next one starts there.
        expect(start(entry(tBetween: true)), 'T3');
        expect(start(entry(next: 'T2', tBetween: true)), 'T2');
        // Nothing after it to hand anything to.
        expect(
          routeWithoutSegment(entry(next: 'T2'), 'd', order).segments.keys,
          ['c'],
        );
      });
    });

    group('a T after a deleted segment that started at a T', () {
      test('is reached there, not at the end of the passage before', () {
        final entry = RouteEntry(
          junctions: [_t('a', 'T1'), _t('c', 'T2'), _t('c', 'T3')],
          segments: const {
            'a': SegmentRoute(againstMetersPerMinute: 5),
            'b': SegmentRoute(againstMetersPerMinute: 0),
            'c': SegmentRoute(startsAt: 'T1', againstMetersPerMinute: 2),
          },
        );
        final without = routeWithoutSegment(entry, 'c', order);
        const left = ['a', 'b', 'd'];
        expect(_rows(without, left), ['a', 'T1', 'T2', 'T3', 'b', 'd']);
        expect(without.segment('d').startsAt, 'T3');
        // What they took over is theirs still.
        final r = resolveRouteEntry(without, left);
        expect(r['b']!.againstMetersPerMinute, 0);
        expect(r['d']!.againstMetersPerMinute, 2);
      });

      test('goes when it only closed the loop the segment swam', () {
        final entry = RouteEntry(
          junctions: [_t('a', 'T1'), _t('b', 'T2'), _t('c', 'T2')],
          segments: const {'c': SegmentRoute(startsAt: 'T1')},
        );
        final without = routeWithoutSegment(entry, 'c', order);
        expect(_rows(without, const ['a', 'b', 'd']), [
          'a',
          'T1',
          'b',
          'T2',
          'd',
        ]);
        expect(without.segment('d').startsAt, 'T2');
      });

      test('goes too when the segment carried on from another T', () {
        // From T1 by b to T2, and by c round to T1 again.
        final entry = RouteEntry(
          junctions: [_t('a', 'T1'), _t('b', 'T2'), _t('c', 'T1')],
        );
        final without = routeWithoutSegment(entry, 'c', order);
        expect(_rows(without, const ['a', 'b', 'd']), [
          'a',
          'T1',
          'b',
          'T2',
          'd',
        ]);
        expect(without.segment('d').startsAt, 'T1');
      });

      test('stays when the segment before leads to it as well', () {
        final entry = RouteEntry(junctions: [_t('a', 'T1'), _t('c', 'T1')]);
        final without = routeWithoutSegment(entry, 'c', order);
        expect(_rows(without, const ['a', 'b', 'd']), [
          'a',
          'T1',
          'b',
          'T1',
          'd',
        ]);
        expect(without.segment('d').startsAt, isNull);
      });

      test('takes a second name of the same place along', () {
        final entry = RouteEntry(
          junctions: [
            _t('a', 'T1'),
            _t('b', 'T2'),
            _t('c', 'T1'),
            _t('c', 'T3'),
          ],
        );
        final without = routeWithoutSegment(entry, 'c', order);
        expect(_rows(without, const ['a', 'b', 'd']), [
          'a',
          'T1',
          'T3',
          'b',
          'T2',
          'd',
        ]);
        expect(without.segment('d').startsAt, 'T3');
      });

      test('stays where it is when that T was never reached', () {
        final entry = RouteEntry(
          junctions: [_t('c', 'T2')],
          segments: const {'c': SegmentRoute(startsAt: 'T9')},
        );
        final without = routeWithoutSegment(entry, 'c', order);
        expect(_rows(without, const ['a', 'b', 'd']), ['a', 'b', 'T2', 'd']);
        expect(without.segment('d').startsAt, isNull);
      });
    });

    test('a split segment keeps its start, its heading and the T after it', () {
      final entry = RouteEntry(
        junctions: [_t('a', 'T1'), _t('c', 'T2')],
        segments: const {
          'c': SegmentRoute(
            headingDeg: 90,
            againstMetersPerMinute: 3,
            startsAt: 'T1',
          ),
        },
      );
      final split = entry.withSegmentReplaced('c', const ['c1', 'c2'], order);
      expect(_rows(split, const ['a', 'b', 'c1', 'c2', 'd']), [
        'a',
        'T1',
        'b',
        'c1',
        'c2',
        'T2',
        'd',
      ]);
      expect(split.segment('c1'), entry.segment('c'));
      expect(split.segment('c2'), const SegmentRoute(headingDeg: 90));
      expect(
        _rows(entry.withSegmentReplaced('c', const [], order), const [
          'a',
          'b',
          'd',
        ]),
        ['a', 'T1', 'b', 'T2', 'd'],
      );
    });

    test('segments that start at a T not reached before them are stranded', () {
      final entry = RouteEntry(
        junctions: [_t('b', 'T1')],
        segments: const {
          'b': SegmentRoute(startsAt: 'T1'),
          'c': SegmentRoute(startsAt: 'T1'),
          'd': SegmentRoute(startsAt: 'T9'),
        },
      );
      expect(entry.strandedSegments(order), ['b', 'd']);
      expect(entry.labelsBefore('b', order), isEmpty);
      expect(entry.labelsBefore('c', order), ['T1']);
      expect(entry.labelsBefore(null, order), ['T1']);
    });
  });

  group('names', () {
    final entry = RouteEntry(
      junctions: [
        _t('a', 'T1', id: 'first'),
        _t('c', 'T1', id: 'again'),
      ],
      segments: const {
        'b': SegmentRoute(startsAt: 'T1'),
        'd': SegmentRoute(startsAt: 'T1', headingDeg: 10),
      },
    );

    test('renaming a T takes its later rows and starts along', () {
      final renamed = entry.withJunctionRenamed('first', 'A', order);
      expect(renamed.junctions.map((j) => j.label), ['A', 'A']);
      expect(renamed.segment('b').startsAt, 'A');
      expect(
        renamed.segment('d'),
        const SegmentRoute(startsAt: 'A', headingDeg: 10),
      );
    });

    test('renaming a later row changes only that row', () {
      final renamed = entry.withJunctionRenamed('again', 'B', order);
      expect(renamed.junctions.map((j) => j.label), ['T1', 'B']);
      expect(renamed.segment('d').startsAt, 'T1');
      expect(entry.withJunctionRenamed('nobody', 'B', order), entry);
    });

    test('copies follow renamed segments, or leave the others out', () {
      final all = entry.withSegmentIds(const {'a': 'x', 'd': 'y'});
      expect(all.junctions.map((j) => j.afterSegmentId), ['x', 'c']);
      expect(all.segments.keys, ['b', 'y']);
      final some = entry.withSegmentIds(const {
        'a': 'x',
        'd': 'y',
      }, dropOthers: true);
      expect(some.junctions.map((j) => j.afterSegmentId), ['x']);
      expect(some.segments.keys, ['y']);
      final atStart = RouteEntry(junctions: [_t('', 'T0')]);
      expect(atStart.withSegmentIds(const {}, dropOthers: true), atStart);
    });
  });

  group('stored form', () {
    test('round-trips', () {
      final entry = RouteEntry(
        junctions: [_t('', 'T0'), _t('a', 'T1')],
        segments: const {
          'a': SegmentRoute(headingDeg: 90, againstMetersPerMinute: -3),
          'b': SegmentRoute(startsAt: 'T1', againstMetersPerMinute: 0),
        },
      );
      expect(RouteEntry.tryFromJson(entry.toJson()), entry);
      final overhead = PlanOverhead(entry: entry);
      expect(decodePlanOverhead(encodePlanOverhead(overhead)), overhead);
    });

    test('junk is skipped, and never read as whole', () {
      expect(RouteEntry.tryFromJson('x'), isNull);
      final read = RouteEntry.tryFromJson({
        'junctions': [
          1,
          {'id': 'j', 'after': 'a', 'label': '  '},
          {'id': 'k', 'after': 'a', 'label': ' T1 '},
        ],
        'segments': [
          {'heading': 90},
          {'id': 'a', 'heading': double.infinity, 'against': 'x'},
          {'id': 'b', 'heading': 450, 'startsAt': 5},
        ],
      })!;
      expect(read.junctions.single.label, 'T1');
      expect(read.segments, const {'b': SegmentRoute(headingDeg: 90)});

      bool whole(Object? route, {bool idsStored = false}) =>
          routeEntryMapIsWhole(
            route,
            placed: (after) => after == 'a',
            atStart: (after) => after == '',
            idsStored: idsStored,
          );
      // A plan file gives its Ts fresh ids; a stored one without is lost.
      const noId = {
        'junctions': [
          {'after': 'a', 'label': 'T1'},
        ],
      };
      expect(whole(noId), isTrue);
      expect(whole(noId, idsStored: true), isFalse);
      expect(
        storedOverheadIsWhole(jsonEncode({'enabled': true, 'route': noId})),
        isFalse,
      );
      expect(whole(const {}), isTrue);
      expect(whole(const RouteEntry().toJson()), isTrue);
      expect(whole('x'), isFalse);
      expect(whole(const {'junctions': 1}), isFalse);
      Map<String, Object?> junction(Object? after, Object? label) => {
        'junctions': [
          {'id': 'j', 'after': after, 'label': label},
        ],
      };
      expect(whole(junction('a', 'T1')), isTrue);
      expect(whole(junction('', 'T1')), isTrue);
      expect(whole(junction('z', 'T1')), isFalse);
      expect(whole(junction('a', '')), isFalse);
      Map<String, Object?> segment(Map<String, Object?> carried) => {
        'segments': [
          {'id': 'a', ...carried},
        ],
      };
      expect(whole(segment(const {'against': 3, 'startsAt': 'T1'})), isTrue);
      expect(whole(segment(const {'against': '3'})), isFalse);
      expect(whole(segment(const {'startsAt': 3})), isFalse);
      expect(whole(segment(const {'id': 'z'})), isFalse);
    });
  });

  group('what a segment takes over', () {
    test('heading and current carry on until changed', () {
      final r = resolveRouteEntry(
        const RouteEntry(
          segments: {
            'a': SegmentRoute(headingDeg: 90, againstMetersPerMinute: 3),
            'c': SegmentRoute(headingDeg: 180, againstMetersPerMinute: 0),
          },
        ),
        order,
      );
      expect([for (final id in order) r[id]!.headingDeg], [90, 90, 180, 180]);
      expect(
        [for (final id in order) r[id]!.againstMetersPerMinute],
        [3, 3, 0, 0],
      );
      expect(r.values.any((s) => s.needsCurrentCheck), isFalse);
    });

    test('after a T the heading is open and the current of the way there is '
        'suggested', () {
      final r = resolveRouteEntry(
        RouteEntry(
          junctions: [_t('a', 'T1')],
          segments: const {
            'a': SegmentRoute(headingDeg: 90, againstMetersPerMinute: 3),
          },
        ),
        order,
      );
      expect(r['b']!.headingDeg, isNull);
      expect(r['b']!.againstMetersPerMinute, 3);
      expect(r['b']!.needsCurrentCheck, isTrue);
      expect(r['b']!.fromJunction, 'T1');
      expect(r['c']!.needsCurrentCheck, isFalse);
    });

    test('back at a T by a still loop, the main passage is suggested', () {
      final r = resolveRouteEntry(
        RouteEntry(
          junctions: [_t('a', 'T1'), _t('c', 'T1')],
          segments: const {
            'a': SegmentRoute(againstMetersPerMinute: 3),
            'b': SegmentRoute(againstMetersPerMinute: 0),
          },
        ),
        order,
      );
      expect(r['c']!.againstMetersPerMinute, 0);
      expect(r['d']!.againstMetersPerMinute, 3);
      expect(r['d']!.needsCurrentCheck, isTrue);
    });

    test('starting at a T works the same; one never reached carries on', () {
      RouteEntry at(String label) => RouteEntry(
        junctions: [_t('a', 'T1')],
        segments: {
          'a': const SegmentRoute(headingDeg: 90, againstMetersPerMinute: 3),
          'b': const SegmentRoute(headingDeg: 10, againstMetersPerMinute: 5),
          'c': SegmentRoute(startsAt: label),
        },
      );
      final back = resolveRouteEntry(at('T1'), order)['c']!;
      expect(back.headingDeg, isNull);
      expect(back.againstMetersPerMinute, 3);
      expect(back.needsCurrentCheck, isTrue);
      final on = resolveRouteEntry(at('T9'), order)['c']!;
      expect(on.headingDeg, 10);
      expect(on.againstMetersPerMinute, 5);
      expect(on.needsCurrentCheck, isFalse);
    });

    test('a dive without any current asks for none', () {
      final r = resolveRouteEntry(
        RouteEntry(junctions: [_t('a', 'T1')]),
        order,
      );
      expect(r.values.any((s) => s.needsCurrentCheck), isFalse);
    });
  });

  test('a heading that cannot be read leaves the route whole', () {
    // It only draws the sketch: dropping the overhead settings for it would
    // cost the diver the exit.
    const raw = {
      'segments': [
        {'id': 0, 'heading': 'bad', 'against': 5},
      ],
    };
    expect(
      routeEntryMapIsWhole(raw, placed: (_) => true, atStart: (_) => false),
      isTrue,
    );
    final read = SegmentRoute.fromJson(raw['segments']!.single);
    expect(read.headingDeg, isNull);
    expect(read.againstMetersPerMinute, 5);
  });

  group('compiled markers', () {
    List<(RouteMarkerKind, String, String)> kinds(RouteEntry entry) => [
      for (final m in compileRouteEntry(entry, order).markers)
        (m.kind, m.afterSegmentId, m.label),
    ];

    test('a changed heading or current is a bend, an equal one is none', () {
      const entry = RouteEntry(
        segments: {
          'a': SegmentRoute(headingDeg: 90),
          'b': SegmentRoute(headingDeg: 90),
          'c': SegmentRoute(headingDeg: 180),
          'd': SegmentRoute(againstMetersPerMinute: 3),
        },
      );
      expect(kinds(entry), [
        (RouteMarkerKind.bend, 'b', ''),
        (RouteMarkerKind.bend, 'c', ''),
      ]);
      expect(compileRouteEntry(entry, order).entrance.headingDeg, 90);
    });

    test('a start turns back, unless the team stands there', () {
      RouteEntry entry(String after) => RouteEntry(
        junctions: [_t(after, 'T1')],
        segments: const {'c': SegmentRoute(startsAt: 'T1')},
      );
      expect(kinds(entry('a')), [
        (RouteMarkerKind.junction, 'a', 'T1'),
        (RouteMarkerKind.turnBack, 'b', 'T1'),
      ]);
      expect(kinds(entry('b')), [(RouteMarkerKind.junction, 'b', 'T1')]);
      // Reached only later: the segment carries on.
      expect(kinds(entry('d')), [(RouteMarkerKind.junction, 'd', 'T1')]);
    });

    test('the last of several Ts carries the next passage', () {
      final markers = compileRouteEntry(
        RouteEntry(
          junctions: [_t('a', 'T1'), _t('a', 'T2')],
          segments: const {'b': SegmentRoute(headingDeg: 45)},
        ),
        order,
      ).markers;
      expect(markers.map((m) => m.next.headingDeg), [null, 45]);
      expect(markers.last.next.asSwum, isTrue);
    });
  });
}
