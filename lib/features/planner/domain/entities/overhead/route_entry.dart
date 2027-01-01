import 'package:equatable/equatable.dart';

/// What the diver enters on one segment of an overhead plan besides depth and
/// time (issue #6156).
class SegmentRoute extends Equatable {
  /// Degrees from north, 0 to 360, the direction the segment is swum in.
  final double? headingDeg;

  /// Whether the team turns where the segment starts without the diver
  /// knowing which way: a bend of a plan stored before issue #6156 can have no
  /// heading. Without this an empty [headingDeg] takes over the one before.
  final bool headingUnknown;

  /// The current in metres per minute along the direction the segment is
  /// swum: positive against the team, negative with it, 0 for none. Null
  /// takes over the current before it (see `resolveRouteEntry`).
  final double? againstMetersPerMinute;

  /// The name of the T the segment starts at, when that is not where the
  /// segment before it ended.
  final String? startsAt;

  const SegmentRoute({
    this.headingDeg,
    this.headingUnknown = false,
    this.againstMetersPerMinute,
    this.startsAt,
  });

  static const empty = SegmentRoute();

  bool get isEmpty => this == empty;

  SegmentRoute copyWith({
    double? headingDeg,
    bool? headingUnknown,
    bool clearHeading = false,
    double? againstMetersPerMinute,
    bool clearCurrent = false,
    String? startsAt,
    bool clearStartsAt = false,
  }) => SegmentRoute(
    headingDeg: clearHeading ? null : (headingDeg ?? this.headingDeg),
    // A heading entered or cleared settles it.
    headingUnknown:
        headingUnknown ??
        (!clearHeading && headingDeg == null && this.headingUnknown),
    againstMetersPerMinute: clearCurrent
        ? null
        : (againstMetersPerMinute ?? this.againstMetersPerMinute),
    startsAt: clearStartsAt ? null : (startsAt ?? this.startsAt),
  );

  Map<String, Object?> toJson() => {
    if (headingDeg != null) 'heading': headingDeg,
    if (headingUnknown) 'headingUnknown': true,
    if (againstMetersPerMinute != null) 'against': againstMetersPerMinute,
    if (startsAt != null) 'startsAt': startsAt,
  };

  /// Values a file could carry out of range are dropped, never trusted.
  static SegmentRoute fromJson(Map<Object?, Object?> json) {
    final heading = json['heading'];
    final against = json['against'];
    final startsAt = json['startsAt'];
    final headingDeg = heading is num && heading.isFinite
        ? heading.toDouble() % 360
        : null;
    return SegmentRoute(
      headingDeg: headingDeg,
      headingUnknown: headingDeg == null && json['headingUnknown'] == true,
      againstMetersPerMinute: against is num && against.isFinite
          ? against.toDouble()
          : null,
      startsAt: startsAt is String && isJunctionLabel(startsAt)
          ? startsAt.trim()
          : null,
    );
  }

  @override
  List<Object?> get props => [
    headingDeg,
    headingUnknown,
    againstMetersPerMinute,
    startsAt,
  ];
}

/// Whether [label] can name a T: not blank, and without the NUL character
/// the route starts its own node names with.
bool isJunctionLabel(String label) =>
    label.trim().isNotEmpty && !label.contains('\u0000');

/// "T1 reached": the team is at the T named [label] once it has swum
/// [afterSegmentId]. A name already used means the team is back at that T by
/// another passage, which closes a loop (issue #6156).
class RouteJunction extends Equatable {
  /// [afterSegmentId] of a T that comes before every segment, as one whose
  /// segments were all deleted does.
  static const String atStart = '';

  final String id;
  final String afterSegmentId;
  final String label;

  const RouteJunction({
    required this.id,
    required this.afterSegmentId,
    required this.label,
  });

  RouteJunction copyWith({String? afterSegmentId, String? label}) =>
      RouteJunction(
        id: id,
        afterSegmentId: afterSegmentId ?? this.afterSegmentId,
        label: label ?? this.label,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'after': afterSegmentId,
    'label': label,
  };

  static RouteJunction? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final after = json['after'];
    final label = json['label'];
    if (id is! String || id.isEmpty || after is! String) return null;
    if (label is! String || !isJunctionLabel(label)) return null;
    return RouteJunction(id: id, afterSegmentId: after, label: label.trim());
  }

  @override
  List<Object?> get props => [id, afterSegmentId, label];
}

/// One row of an overhead plan's list, in the order the dive is swum.
sealed class RouteRow {
  const RouteRow();
}

class SegmentRow extends RouteRow {
  const SegmentRow(this.segmentId);
  final String segmentId;
}

class JunctionRow extends RouteRow {
  const JunctionRow(this.junction);
  final RouteJunction junction;
}

/// The route as the diver enters it, in the order it is dived (issue #6156):
/// the Ts reached between the segments, and what each segment carries. The
/// planner's own markers are derived from it (see `compileRouteEntry`).
class RouteEntry extends Equatable {
  /// In list order: of two Ts after one segment, the first is reached first.
  final List<RouteJunction> junctions;

  /// By segment id; a segment with nothing entered has no entry.
  final Map<String, SegmentRoute> segments;

  const RouteEntry({this.junctions = const [], this.segments = const {}});

  static const empty = RouteEntry();

  bool get isEmpty => junctions.isEmpty && segments.isEmpty;

  SegmentRoute segment(String id) => segments[id] ?? SegmentRoute.empty;

  /// Whether the diver entered any current: only then does the planner ask
  /// to check the current after a T.
  bool get hasCurrent =>
      segments.values.any((s) => (s.againstMetersPerMinute ?? 0) != 0);

  RouteEntry withSegment(String id, SegmentRoute route) => RouteEntry(
    junctions: junctions,
    segments: {
      for (final e in segments.entries)
        if (e.key != id) e.key: e.value,
      if (!route.isEmpty) id: route,
    },
  );

  /// The rows of the list for the diver's segments in [segmentOrder]. A T
  /// after a segment the plan no longer has shows nowhere.
  List<RouteRow> rows(List<String> segmentOrder) {
    List<JunctionRow> after(String id) => [
      for (final j in junctions)
        if (j.afterSegmentId == id) JunctionRow(j),
    ];
    return [
      ...after(RouteJunction.atStart),
      for (final id in segmentOrder) ...[SegmentRow(id), ...after(id)],
    ];
  }

  /// This entry with its Ts placed as in [rows]. What a segment carries stays
  /// with it; a segment no longer in [rows] loses it.
  RouteEntry withRows(List<RouteRow> rows) {
    final placed = <RouteJunction>[];
    final kept = <String>{};
    var after = RouteJunction.atStart;
    for (final row in rows) {
      switch (row) {
        case SegmentRow(:final segmentId):
          after = segmentId;
          kept.add(segmentId);
        case JunctionRow(:final junction):
          placed.add(junction.copyWith(afterSegmentId: after));
      }
    }
    return RouteEntry(
      junctions: placed,
      segments: {
        for (final e in segments.entries)
          if (kept.contains(e.key)) e.key: e.value,
      },
    );
  }

  /// This entry without the segment [id] of [segmentOrder]. A T after it
  /// stays, reached that much earlier.
  RouteEntry withoutSegment(String id, List<String> segmentOrder) => withRows([
    for (final row in rows(segmentOrder))
      if (row is! SegmentRow || row.segmentId != id) row,
  ]);

  /// This entry with the segment [id] of [segmentOrder] split into
  /// [replacements], in order: the first starts where it did, all of them
  /// keep its heading, and a T after it is reached after the last.
  RouteEntry withSegmentReplaced(
    String id,
    List<String> replacements,
    List<String> segmentOrder,
  ) {
    if (replacements.isEmpty) return withoutSegment(id, segmentOrder);
    final own = segment(id);
    var result = withRows([
      for (final row in rows(segmentOrder))
        if (row is SegmentRow && row.segmentId == id)
          for (final r in replacements) SegmentRow(r)
        else
          row,
    ]);
    for (final (i, r) in replacements.indexed) {
      result = result.withSegment(
        r,
        i == 0 ? own : SegmentRoute(headingDeg: own.headingDeg),
      );
    }
    return result;
  }

  /// This entry with segment ids renamed by [ids]. A segment [ids] does not
  /// name keeps its id, or with [dropOthers] is left out.
  RouteEntry withSegmentIds(
    Map<String, String> ids, {
    bool dropOthers = false,
  }) {
    String? renamed(String id) =>
        id == RouteJunction.atStart ? id : ids[id] ?? (dropOthers ? null : id);
    return RouteEntry(
      junctions: [
        for (final j in junctions)
          if (renamed(j.afterSegmentId) case final after?)
            j.copyWith(afterSegmentId: after),
      ],
      segments: {for (final e in segments.entries) ?renamed(e.key): e.value},
    );
  }

  /// The names of the Ts reached before the segment [segmentId] starts, in
  /// the order first reached; before the end of the list when it is null.
  List<String> labelsBefore(String? segmentId, List<String> segmentOrder) {
    final labels = <String>[];
    for (final row in rows(segmentOrder)) {
      switch (row) {
        case SegmentRow(segmentId: final id):
          if (id == segmentId) return labels;
        case JunctionRow(:final junction):
          if (!labels.contains(junction.label)) labels.add(junction.label);
      }
    }
    return labels;
  }

  /// The segments that start at a T not reached before them, in order.
  List<String> strandedSegments(List<String> segmentOrder) {
    final reached = <String>{};
    final stranded = <String>[];
    for (final row in rows(segmentOrder)) {
      switch (row) {
        case SegmentRow(:final segmentId):
          final start = segment(segmentId).startsAt;
          if (start != null && !reached.contains(start)) {
            stranded.add(segmentId);
          }
        case JunctionRow(:final junction):
          reached.add(junction.label);
      }
    }
    return stranded;
  }

  /// This entry with the T [id] named [label].
  ///
  /// When it was the first with its name, the T itself is renamed: every
  /// later return to it and every segment that starts at it follow. A later
  /// row that only reused the name is just that row taking another.
  RouteEntry withJunctionRenamed(
    String id,
    String label,
    List<String> segmentOrder,
  ) {
    final old = junctions.where((j) => j.id == id).firstOrNull;
    if (old == null || old.label == label) return this;
    JunctionRow? first;
    for (final row in rows(segmentOrder)) {
      if (row is JunctionRow && row.junction.label == old.label) {
        first = row;
        break;
      }
    }
    final whole = first?.junction.id == id;
    return RouteEntry(
      junctions: [
        for (final j in junctions)
          j.id == id || (whole && j.label == old.label)
              ? j.copyWith(label: label)
              : j,
      ],
      segments: {
        for (final e in segments.entries)
          e.key: whole && e.value.startsAt == old.label
              ? e.value.copyWith(startsAt: label)
              : e.value,
      },
    );
  }

  /// This entry without the T [id].
  RouteEntry withoutJunction(String id) => RouteEntry(
    junctions: [
      for (final j in junctions)
        if (j.id != id) j,
    ],
    segments: segments,
  );

  /// This entry with [segmentIds] carrying on from the last point.
  RouteEntry withStartsCleared(Iterable<String> segmentIds) => segmentIds.fold(
    this,
    (entry, id) =>
        entry.withSegment(id, entry.segment(id).copyWith(clearStartsAt: true)),
  );

  Map<String, Object?> toJson() => {
    'junctions': [for (final j in junctions) j.toJson()],
    'segments': [
      for (final e in segments.entries) {'id': e.key, ...e.value.toJson()},
    ],
  };

  /// Null for anything that is not a route entry. Unreadable Ts and segments
  /// are skipped, the rest kept.
  static RouteEntry? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final junctions = json['junctions'];
    final segments = json['segments'];
    return RouteEntry(
      junctions: [
        if (junctions is List)
          for (final entry in junctions) ?RouteJunction.tryFromJson(entry),
      ],
      segments: {
        if (segments is List)
          for (final entry in segments)
            if (entry is Map)
              if (entry['id'] case final String id when id.isNotEmpty)
                if (SegmentRoute.fromJson(entry) case final route
                    when !route.isEmpty)
                  id: route,
      },
    );
  }

  @override
  List<Object?> get props => [junctions, segments];
}

/// Whether this build reads all of [raw], a stored route entry, that shapes
/// the route: every T and every segment [placed], every current and every
/// start readable (see `overheadMapIsWhole`). A heading only draws the sketch,
/// so one that cannot be read is left out and the route is still whole.
bool routeEntryMapIsWhole(
  Object? raw, {
  required bool Function(Object? place) placed,
  required bool Function(Object? place) atStart,
  bool idsStored = false,
}) {
  if (raw is! Map) return false;
  final junctions = raw['junctions'];
  final segments = raw['segments'];
  if (junctions is! List? || segments is! List?) return false;
  return (junctions ?? const []).every(
        (entry) =>
            entry is Map &&
            (atStart(entry['after']) || placed(entry['after'])) &&
            RouteJunction.tryFromJson({
                  ...entry,
                  if (!idsStored) 'id': 'check',
                  'after': 'check',
                }) !=
                null,
      ) &&
      (segments ?? const []).every((entry) {
        if (entry is! Map || !placed(entry['id'])) return false;
        final against = entry['against'];
        final startsAt = entry['startsAt'];
        return (against == null || (against is num && against.isFinite)) &&
            (startsAt == null ||
                (startsAt is String && isJunctionLabel(startsAt)));
      });
}
