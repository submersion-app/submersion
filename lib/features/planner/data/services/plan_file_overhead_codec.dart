import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/route_entry_migration.dart';

/// The key a generated overhead segment carries in a plan file (issue
/// #5534). An older app imports such segments as its own, so it still sees
/// the whole dive; this build skips them and generates them again.
const overheadGeneratedSegmentKey = 'overheadGenerated';

/// Where a file places a T that comes before every segment.
const _atStart = -1;

/// The `overhead` block of a plan file. Segment ids do not survive an
/// import, so a T, a marker and what a segment carries name the diver's
/// segment by its position among the diver's own segments, in order.
Map<String, Object?> overheadToFileMap(DivePlan plan) {
  final overhead = overheadForStorage(plan)!;
  final own = withoutOverheadSegments(plan.segments);
  final indexOf = {
    RouteJunction.atStart: _atStart,
    for (var i = 0; i < own.length; i++) own[i].id: i,
  };
  final json = overhead.toJson();
  final markers = [
    for (final m in overhead.markers)
      if (indexOf[m.afterSegmentId] case final int index)
        {...m.toJson(), 'after': index},
  ];
  json.remove('markers');
  if (markers.isNotEmpty) json['markers'] = markers;
  if (overhead.entry case final entry?) {
    json['route'] = {
      'junctions': [
        for (final j in entry.junctions)
          if (indexOf[j.afterSegmentId] case final int index)
            {...j.toJson(), 'after': index},
      ],
      'segments': [
        for (final e in entry.segments.entries)
          if (indexOf[e.key] case final int index)
            {'id': index, ...e.value.toJson()},
      ],
    };
  }
  return json;
}

/// Reads the `overhead` block of a plan file against [ownSegments], the
/// diver's segments as imported, in order. Ts and markers get fresh ids; one
/// whose position is out of range is skipped, and anything unreadable reads
/// as no overhead rather than failing the import.
PlanOverhead? overheadFromFileMap(
  Object? raw,
  List<PlanSegment> ownSegments,
  String Function() newId,
) {
  if (raw is! Map) return null;
  final markers = raw['markers'];
  final route = raw['route'];
  return PlanOverhead.tryFromJson({
    ...raw,
    if (route is Map)
      'route': {
        'junctions': [
          if (route['junctions'] case final List<Object?> entries)
            for (final entry in entries)
              if (entry is Map)
                if (_segmentId(entry['after'], ownSegments, atStart: true)
                    case final id?)
                  {...entry, 'id': newId(), 'after': id},
        ],
        'segments': [
          if (route['segments'] case final List<Object?> entries)
            for (final entry in entries)
              if (entry is Map)
                if (_segmentId(entry['id'], ownSegments) case final id?)
                  {...entry, 'id': id},
        ],
      },
    'markers': [
      if (markers is List)
        for (final entry in markers)
          if (entry is Map)
            if (_segmentId(entry['after'], ownSegments) case final id?)
              {...entry, 'id': newId(), 'after': id},
    ],
  });
}

/// The id of the segment at [place], or null when there is none there.
String? _segmentId(
  Object? place,
  List<PlanSegment> segments, {
  bool atStart = false,
}) {
  if (place is! int) return null;
  if (atStart && place == _atStart) return RouteJunction.atStart;
  return place >= 0 && place < segments.length ? segments[place].id : null;
}

/// Whether this build reads all of the `overhead` block [raw] that shapes
/// the route, each T, marker and segment placed among the [ownSegmentCount] segments (see
/// [overheadMapIsWhole]).
bool overheadFileMapIsWhole(Object? raw, int ownSegmentCount) =>
    overheadMapIsWhole(
      raw,
      placed: (after) => after is int && after >= 0 && after < ownSegmentCount,
      atStart: (after) => after == _atStart,
    );
