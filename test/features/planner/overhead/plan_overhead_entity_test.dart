import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';

/// The overhead settings as stored in `dive_plans.overhead_json` (issue
/// #5534): a full round trip, and what a newer build or a hand-written file
/// could carry that this build must not trust.
const _full = PlanOverhead(
  team: [
    OverheadBuddy(
      id: 'b1',
      name: 'Kim',
      sacLitersPerMinute: 18,
      cylinderLiters: 24,
      startBar: 220,
      reserveBar: 50,
    ),
  ],
  markers: [
    RouteMarker(
      id: 'm1',
      afterSegmentId: 's1',
      kind: RouteMarkerKind.junction,
      label: 'T1',
      next: PassageInfo(headingDeg: 90, currentMetersPerMinute: -3),
    ),
    RouteMarker(
      id: 'm2',
      afterSegmentId: 's2',
      kind: RouteMarkerKind.turnBack,
      label: 'T1',
    ),
    RouteMarker(
      id: 'm3',
      afterSegmentId: 's3',
      kind: RouteMarkerKind.bend,
      label: '',
      next: PassageInfo(headingDeg: 45),
    ),
  ],
  entrancePassage: PassageInfo(headingDeg: 180),
  teamPaceMetersPerMinute: 12,
);

void main() {
  test('settings survive a round trip through the stored JSON', () {
    expect(decodePlanOverhead(encodePlanOverhead(_full)), _full);
    expect(encodePlanOverhead(null), isNull);
    expect(decodePlanOverhead(null), isNull);
    expect(decodePlanOverhead(''), isNull);
  });

  group('markers a junction edit cuts off', () {
    const order = ['s1', 's2', 's3', 's4'];
    const overhead = PlanOverhead(
      markers: [
        RouteMarker(
          id: 'j',
          afterSegmentId: 's1',
          kind: RouteMarkerKind.junction,
          label: 'T1',
        ),
        RouteMarker(
          id: 'back',
          afterSegmentId: 's2',
          kind: RouteMarkerKind.turnBack,
          label: 'T1',
        ),
        RouteMarker(
          id: 'again',
          afterSegmentId: 's3',
          kind: RouteMarkerKind.junction,
          label: 'T1',
        ),
        RouteMarker(
          id: 'late',
          afterSegmentId: 's4',
          kind: RouteMarkerKind.turnBack,
          label: 'T1',
        ),
      ],
    );

    test('a junction turned into a bend strands the returns before the '
        'next junction of its name', () {
      final edited = overhead.withMarkerEdited(
        overhead.markers.first.copyWith(kind: RouteMarkerKind.bend, label: ''),
        segmentOrder: order,
      );
      expect(
        overhead
            .markersCutOff(edited.markers, segmentOrder: order)
            .map((m) => m.id),
        ['back'],
      );
    });

    test('a removed junction does the same', () {
      final after = [
        for (final m in overhead.markers)
          if (m.id != 'j') m,
      ];
      expect(
        overhead.markersCutOff(after, segmentOrder: order).map((m) => m.id),
        ['back'],
      );
    });

    test('a junction just before its return on the same segment counts: '
        'the route reads one segment\'s markers in list order', () {
      const sameSegment = PlanOverhead(
        markers: [
          RouteMarker(
            id: 'j',
            afterSegmentId: 's2',
            kind: RouteMarkerKind.junction,
            label: 'T1',
          ),
          RouteMarker(
            id: 'back',
            afterSegmentId: 's2',
            kind: RouteMarkerKind.turnBack,
            label: 'T1',
          ),
        ],
      );
      final after = [
        for (final m in sameSegment.markers)
          if (m.id != 'j') m,
      ];
      expect(
        sameSegment.markersCutOff(after, segmentOrder: order).map((m) => m.id),
        ['back'],
      );
      // Listed after its return, the junction never led to it.
      final reversed = PlanOverhead(
        markers: sameSegment.markers.reversed.toList(),
      );
      expect(reversed.markersCutOff(after, segmentOrder: order), isEmpty);
    });

    test('a renamed junction strands none: its returns follow it', () {
      final edited = overhead.withMarkerEdited(
        overhead.markers.first.copyWith(label: 'A'),
        segmentOrder: order,
      );
      expect(
        overhead.markersCutOff(edited.markers, segmentOrder: order),
        isEmpty,
      );
    });
  });

  group('renaming a junction', () {
    RouteMarker marker(
      String id,
      String after,
      RouteMarkerKind kind,
      String label,
    ) => RouteMarker(id: id, afterSegmentId: after, kind: kind, label: label);
    const order = ['s1', 's2', 's3', 's4'];
    final overhead = PlanOverhead(
      markers: [
        marker('j', 's1', RouteMarkerKind.junction, 'T1'),
        marker('back', 's2', RouteMarkerKind.turnBack, 'T1'),
        marker('again', 's3', RouteMarkerKind.junction, 'T1'),
        marker('other', 's4', RouteMarkerKind.turnBack, 'T2'),
      ],
    );

    test('takes the markers that name it along', () {
      final edited = overhead.withMarkerEdited(
        overhead.markers.first.copyWith(label: 'A'),
        segmentOrder: order,
      );
      expect(edited.markers.map((m) => m.label), ['A', 'A', 'A', 'T2']);
    });

    test('a later junction that reused the name only renames itself', () {
      final edited = overhead.withMarkerEdited(
        overhead.markers[2].copyWith(label: 'B'),
        segmentOrder: order,
      );
      expect(edited.markers.map((m) => m.label), ['T1', 'T1', 'B', 'T2']);
    });

    test('an edit that keeps the name changes only that marker', () {
      final edited = overhead.withMarkerEdited(
        overhead.markers.first.copyWith(
          next: const PassageInfo(headingDeg: 10),
        ),
        segmentOrder: order,
      );
      expect(edited.markers.first.next.headingDeg, 10);
      expect(edited.markers.skip(1), overhead.markers.skip(1));
    });
  });

  test('a bend is read without a label, whatever the file says', () {
    final read = RouteMarker.tryFromJson({
      'id': 'm',
      'after': 's',
      'kind': 'bend',
      'label': 'stray',
      'next': {'heading': 30},
    })!;
    expect(read.kind, RouteMarkerKind.bend);
    expect(read.label, isEmpty);
    expect(read.next.headingDeg, 30);
  });

  test('unreadable JSON reads as no overhead', () {
    expect(decodePlanOverhead('not json'), isNull);
    expect(decodePlanOverhead('[1, 2]'), isNull);
    expect(PlanOverhead.tryFromJson('x'), isNull);
  });

  test('unreadable buddies and markers are skipped, the rest kept', () {
    final read = PlanOverhead.tryFromJson({
      'enabled': 'yes',
      'team': [
        _full.team.single.toJson(),
        {'id': '', 'sac': 15, 'liters': 12, 'start': 200, 'reserve': 50},
        {'id': 'x', 'sac': '15', 'liters': 12, 'start': 200, 'reserve': 50},
        {'id': 'y', 'sac': 0, 'liters': 12, 'start': 200, 'reserve': 50},
        'junk',
      ],
      'markers': [
        _full.markers.first.toJson(),
        {'id': 'm', 'after': '', 'kind': 'junction', 'label': 'T2'},
        {'id': 'm', 'after': 's', 'kind': 'loop', 'label': 'T2'},
        {'id': 'm', 'after': 's', 'kind': 'junction', 'label': '  '},
        {'id': '', 'after': 's', 'kind': 'junction', 'label': 'T2'},
        {'id': 'm', 'after': 's', 'kind': 3, 'label': 'T2'},
        7,
      ],
      'pace': -4,
    })!;
    expect(read.enabled, isFalse);
    expect(read.team, _full.team);
    expect(read.markers, [_full.markers.first]);
    expect(read.teamPaceMetersPerMinute, isNull);
    expect(read.teamPace, PlanOverhead.defaultTeamPaceMetersPerMinute);
  });

  test('a label holding a NUL character is not read', () {
    // The route names its own nodes (the end of the way in, bends) with a
    // leading NUL: a junction from a file must never share one.
    for (final label in ['\u0000end', 'T\u00001']) {
      expect(
        RouteMarker.tryFromJson({
          'id': 'm',
          'after': 's',
          'kind': 'junction',
          'label': label,
        }),
        isNull,
        reason: label,
      );
    }
  });

  test('values out of range are clamped, never trusted', () {
    final buddy = OverheadBuddy.tryFromJson({
      'id': 'b',
      'sac': 15,
      'liters': 12,
      'start': 200,
      'reserve': 250,
    })!;
    expect(buddy.name, '');
    expect(buddy.reserveBar, 200);
    expect(PassageInfo.fromJson({'heading': 450}).headingDeg, 90);
    expect(PassageInfo.fromJson('x'), PassageInfo.empty);
    final marker = RouteMarker.tryFromJson({
      'id': 'm',
      'after': 's',
      'kind': 'turnBack',
      'label': ' T1 ',
    })!;
    expect(marker.label, 'T1');
    expect(marker.next.isEmpty, isTrue);
  });

  test('current anywhere makes the pace count', () {
    expect(const PlanOverhead().hasCurrent, isFalse);
    expect(_full.hasCurrent, isTrue);
    expect(
      const PlanOverhead(
        entrancePassage: PassageInfo(currentMetersPerMinute: 2),
      ).hasCurrent,
      isTrue,
    );
  });

  test('copyWith changes what it is given and clears on request', () {
    final changed = _full.copyWith(enabled: false, clearTeamPace: true);
    expect(changed.enabled, isFalse);
    expect(changed.teamPaceMetersPerMinute, isNull);
    expect(changed.team, _full.team);
    expect(_full.copyWith(teamPaceMetersPerMinute: 9).teamPace, 9);

    final buddy = _full.team.single.copyWith(name: 'Lee', reserveBar: 60);
    expect(buddy.name, 'Lee');
    expect(buddy.reserveBar, 60);
    expect(buddy.cylinderLiters, 24);

    const info = PassageInfo(headingDeg: 10, currentMetersPerMinute: 1);
    expect(info.copyWith(clearHeading: true).headingDeg, isNull);
    expect(info.copyWith(clearCurrent: true).currentMetersPerMinute, isNull);
    expect(info.copyWith(headingDeg: 20).headingDeg, 20);

    final marker = _full.markers.first.copyWith(
      kind: RouteMarkerKind.turnBack,
      label: 'T2',
    );
    expect(marker.kind, RouteMarkerKind.turnBack);
    expect(marker.label, 'T2');
    expect(marker.id, 'm1');
  });
}
