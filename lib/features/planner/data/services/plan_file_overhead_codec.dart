import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';

/// The key a generated overhead segment carries in a plan file (issue
/// #5534). An older app imports such segments as its own, so it still sees
/// the whole dive; this build skips them and generates them again.
const overheadGeneratedSegmentKey = 'overheadGenerated';

/// The `overhead` block of a plan file. Segment ids do not survive an
/// import, so a marker names the diver's segment it follows by its position
/// among the diver's own segments, in order.
Map<String, Object?> overheadToFileMap(
  PlanOverhead overhead,
  List<PlanSegment> segments,
) {
  final own = withoutOverheadSegments(segments);
  final indexOf = {for (var i = 0; i < own.length; i++) own[i].id: i};
  final json = overhead.toJson();
  final markers = [
    for (final m in overhead.markers)
      if (indexOf[m.afterSegmentId] case final int index)
        {...m.toJson(), 'after': index},
  ];
  json.remove('markers');
  if (markers.isNotEmpty) json['markers'] = markers;
  return json;
}

/// Reads the `overhead` block of a plan file against [ownSegments], the
/// diver's segments as imported, in order. Markers get fresh ids; a marker
/// whose position is out of range is skipped, and anything unreadable reads
/// as no overhead rather than failing the import.
PlanOverhead? overheadFromFileMap(
  Object? raw,
  List<PlanSegment> ownSegments,
  String Function() newId,
) {
  if (raw is! Map) return null;
  final markers = raw['markers'];
  return PlanOverhead.tryFromJson({
    ...raw,
    'markers': [
      if (markers is List)
        for (final entry in markers)
          if (entry is Map)
            if (entry['after'] case final int index
                when index >= 0 && index < ownSegments.length)
              {...entry, 'id': newId(), 'after': ownSegments[index].id},
    ],
  });
}

/// Whether this build reads all of the `overhead` block [raw] that shapes
/// the route: its switch, the team pace, every passage current, and every
/// marker, each placed among the [ownSegmentCount] segments. Pace and
/// current set how long the exit takes. [overheadFromFileMap] skips what it
/// cannot read; a file that also carries the exit it generated keeps that
/// exit rather than trust a route read in part.
bool overheadFileMapIsWhole(Object? raw, int ownSegmentCount) {
  if (raw is! Map || raw['enabled'] is! bool) return false;
  final pace = raw['pace'];
  if (pace != null && !(pace is num && pace.isFinite && pace > 0)) {
    return false;
  }
  if (!_passageIsWhole(raw['entrance'])) return false;
  final markers = raw['markers'];
  if (markers == null) return true;
  if (markers is! List) return false;
  return markers.every(
    (entry) =>
        entry is Map &&
        entry['after'] is int &&
        (entry['after'] as int) >= 0 &&
        (entry['after'] as int) < ownSegmentCount &&
        _passageIsWhole(entry['next']) &&
        RouteMarker.tryFromJson({...entry, 'id': 'check', 'after': 'check'}) !=
            null,
  );
}

/// Whether a passage's settings are absent or carry a current this build
/// reads; the heading only draws the sketch.
bool _passageIsWhole(Object? raw) {
  if (raw == null) return true;
  if (raw is! Map) return false;
  final current = raw['current'];
  return current == null || (current is num && current.isFinite);
}
