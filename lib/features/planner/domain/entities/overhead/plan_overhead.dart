import 'dart:convert';

import 'package:equatable/equatable.dart';

import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';

/// A diver on an overhead plan besides the active diver (issue #5534). The
/// active diver is the plan itself: its back-gas cylinders and its SAC.
class OverheadBuddy extends Equatable {
  final String id;
  final String name;

  /// Surface consumption at work, litres per minute.
  final double sacLitersPerMinute;

  /// One cylinder: doubles and sidemount are entered as the total volume.
  final double cylinderLiters;
  final double startBar;
  final double reserveBar;

  const OverheadBuddy({
    required this.id,
    required this.name,
    required this.sacLitersPerMinute,
    required this.cylinderLiters,
    required this.startBar,
    required this.reserveBar,
  });

  OverheadBuddy copyWith({
    String? name,
    double? sacLitersPerMinute,
    double? cylinderLiters,
    double? startBar,
    double? reserveBar,
  }) => OverheadBuddy(
    id: id,
    name: name ?? this.name,
    sacLitersPerMinute: sacLitersPerMinute ?? this.sacLitersPerMinute,
    cylinderLiters: cylinderLiters ?? this.cylinderLiters,
    startBar: startBar ?? this.startBar,
    reserveBar: reserveBar ?? this.reserveBar,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'sac': sacLitersPerMinute,
    'liters': cylinderLiters,
    'start': startBar,
    'reserve': reserveBar,
  };

  /// Null for an entry this build cannot read. Values a newer build or a
  /// hand-written file could carry out of range are clamped, never trusted.
  static OverheadBuddy? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final sac = json['sac'];
    final liters = json['liters'];
    final start = json['start'];
    final reserve = json['reserve'];
    if (id is! String || id.isEmpty) return null;
    if (sac is! num || liters is! num || start is! num || reserve is! num) {
      return null;
    }
    // JSON reads 1e999 as infinity: an endless RMV would make the exit's
    // need endless, which the team check reads as cut off by current and
    // so warns of nothing. NaN passes every comparison below.
    if (![sac, liters, start, reserve].every((v) => v.isFinite)) return null;
    if (sac <= 0 || liters <= 0 || start <= 0) return null;
    return OverheadBuddy(
      id: id,
      name: name is String ? name : '',
      sacLitersPerMinute: sac.toDouble(),
      cylinderLiters: liters.toDouble(),
      startBar: start.toDouble(),
      reserveBar: reserve.toDouble().clamp(0, start.toDouble()),
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    sacLitersPerMinute,
    cylinderLiters,
    startBar,
    reserveBar,
  ];
}

/// What a passage of the way in carries besides its segments: an optional
/// compass heading for the route sketch and an optional current.
class PassageInfo extends Equatable {
  /// Degrees from north, 0 to 360, the direction the team swims in.
  final double? headingDeg;

  /// Metres per minute. Positive flows towards the entrance, against the
  /// team on the way in; negative flows away from it. With [asSwum],
  /// positive flows against the team the way it first swam the passage.
  final double? currentMetersPerMinute;

  /// Whether the current is given along the direction the passage is swum,
  /// as the diver enters it (issue #6156), rather than towards the entrance.
  /// Never stored: only markers from before that change are.
  final bool asSwum;

  /// Whether the team turns into the passage without knowing its heading (see
  /// [SegmentRoute.headingUnknown]), so the bend it starts at is a turn also
  /// where the passage before has no heading either. Never stored.
  final bool headingUnknown;

  const PassageInfo({
    this.headingDeg,
    this.currentMetersPerMinute,
    this.asSwum = false,
    this.headingUnknown = false,
  });

  static const empty = PassageInfo();

  bool get isEmpty => headingDeg == null && currentMetersPerMinute == null;

  PassageInfo copyWith({
    double? headingDeg,
    bool clearHeading = false,
    double? currentMetersPerMinute,
    bool clearCurrent = false,
  }) => PassageInfo(
    headingDeg: clearHeading ? null : (headingDeg ?? this.headingDeg),
    currentMetersPerMinute: clearCurrent
        ? null
        : (currentMetersPerMinute ?? this.currentMetersPerMinute),
    asSwum: asSwum,
    headingUnknown: headingUnknown,
  );

  Map<String, Object?> toJson() => {
    if (headingDeg != null) 'heading': headingDeg,
    if (currentMetersPerMinute != null) 'current': currentMetersPerMinute,
  };

  static PassageInfo fromJson(Object? json) {
    if (json is! Map) return empty;
    final heading = json['heading'];
    final current = json['current'];
    return PassageInfo(
      headingDeg: heading is num && heading.isFinite
          ? heading.toDouble() % 360
          : null,
      currentMetersPerMinute: current is num && current.isFinite
          ? current.toDouble()
          : null,
    );
  }

  @override
  List<Object?> get props => [
    headingDeg,
    currentMetersPerMinute,
    asSwum,
    headingUnknown,
  ];
}

/// What a route marker says about the place the team has reached.
enum RouteMarkerKind {
  /// "At T1": a junction. A label already used joins this passage to it.
  junction,

  /// "Back to T1 the same way": the planner mirrors the way since T1.
  turnBack,

  /// The passage changes direction (or current) with no junction: the route
  /// starts a new passage here that leads nowhere else. Carries no label.
  bend,
}

/// A marker between two of the diver's segments, after [afterSegmentId]
/// (issue #5534). [label] names the junction; [next] describes the passage
/// that follows the marker.
///
/// The route is built from these. The diver enters a [RouteEntry] instead,
/// which is compiled into them (issue #6156).
class RouteMarker extends Equatable {
  /// The longest junction label the editor accepts: it is drawn on the route
  /// sketch and printed on the slate.
  static const int maxLabelLength = 12;

  final String id;
  final String afterSegmentId;
  final RouteMarkerKind kind;
  final String label;
  final PassageInfo next;

  const RouteMarker({
    required this.id,
    required this.afterSegmentId,
    required this.kind,
    required this.label,
    this.next = PassageInfo.empty,
  });

  RouteMarker copyWith({
    String? afterSegmentId,
    RouteMarkerKind? kind,
    String? label,
    PassageInfo? next,
  }) => RouteMarker(
    id: id,
    afterSegmentId: afterSegmentId ?? this.afterSegmentId,
    kind: kind ?? this.kind,
    label: label ?? this.label,
    next: next ?? this.next,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'after': afterSegmentId,
    'kind': kind.name,
    'label': label,
    if (!next.isEmpty) 'next': next.toJson(),
  };

  static RouteMarker? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final after = json['after'];
    final kind = json['kind'];
    final label = json['label'];
    if (id is! String || id.isEmpty) return null;
    if (after is! String || after.isEmpty) return null;
    final parsedKind = kind is String
        ? RouteMarkerKind.values.asNameMap()[kind]
        : null;
    if (parsedKind == null) return null;
    if (parsedKind == RouteMarkerKind.bend) {
      return RouteMarker(
        id: id,
        afterSegmentId: after,
        kind: parsedKind,
        label: '',
        next: PassageInfo.fromJson(json['next']),
      );
    }
    if (label is! String || label.trim().isEmpty) return null;
    // The route names its own nodes (the end of the way in, a bend) with a
    // leading NUL, which no label the diver types holds: a label from a file
    // that holds one could stand for such a node.
    if (label.contains('\u0000')) return null;
    return RouteMarker(
      id: id,
      afterSegmentId: after,
      kind: parsedKind,
      label: label.trim(),
      next: PassageInfo.fromJson(json['next']),
    );
  }

  @override
  List<Object?> get props => [id, afterSegmentId, kind, label, next];
}

/// The overhead settings of a plan (issue #5534), stored as JSON in
/// `dive_plans.overhead_json`. An older build ignores the column; the exit
/// the planner appends is saved in the plan's segments, so it still sees
/// the whole dive.
class PlanOverhead extends Equatable {
  /// The team pace used with current when none is set, metres per minute.
  static const double defaultTeamPaceMetersPerMinute = 15;

  final bool enabled;
  final List<OverheadBuddy> team;

  /// The route as the diver enters it (issue #6156). Null only for settings
  /// stored before it, until they are migrated on load; the route then comes
  /// from [markers] and [entrancePassage].
  final RouteEntry? entry;

  /// The route in the form older builds store and read. Beside an [entry]
  /// these are written for those builds only and never read back.
  final List<RouteMarker> markers;

  /// The passage from the entrance to the first marker, in the older form.
  final PassageInfo entrancePassage;

  /// The slowest diver's swim speed, metres per minute. Only current uses it.
  final double? teamPaceMetersPerMinute;

  const PlanOverhead({
    this.enabled = true,
    this.team = const [],
    this.entry,
    this.markers = const [],
    this.entrancePassage = PassageInfo.empty,
    this.teamPaceMetersPerMinute,
  });

  double get teamPace =>
      teamPaceMetersPerMinute ?? defaultTeamPaceMetersPerMinute;

  /// The route the diver entered, empty when there is none.
  RouteEntry get route => entry ?? RouteEntry.empty;

  /// Whether any passage carries a current: only then does the pace matter.
  bool get hasCurrent =>
      entry?.hasCurrent ??
      ((entrancePassage.currentMetersPerMinute ?? 0) != 0 ||
          markers.any((m) => (m.next.currentMetersPerMinute ?? 0) != 0));

  PlanOverhead copyWith({
    bool? enabled,
    List<OverheadBuddy>? team,
    RouteEntry? entry,
    List<RouteMarker>? markers,
    PassageInfo? entrancePassage,
    double? teamPaceMetersPerMinute,
    bool clearTeamPace = false,
  }) => PlanOverhead(
    enabled: enabled ?? this.enabled,
    team: team ?? this.team,
    entry: entry ?? this.entry,
    markers: markers ?? this.markers,
    entrancePassage: entrancePassage ?? this.entrancePassage,
    teamPaceMetersPerMinute: clearTeamPace
        ? null
        : (teamPaceMetersPerMinute ?? this.teamPaceMetersPerMinute),
  );

  /// These settings with segment ids renamed by [ids], for a copy of the
  /// plan. A segment [ids] does not name keeps its id, or with [dropOthers]
  /// is left out.
  PlanOverhead withSegmentIds(
    Map<String, String> ids, {
    bool dropOthers = false,
  }) => copyWith(
    entry: entry?.withSegmentIds(ids, dropOthers: dropOthers),
    markers: [
      for (final m in markers)
        if (ids[m.afterSegmentId] ?? (dropOthers ? null : m.afterSegmentId)
            case final after?)
          m.copyWith(afterSegmentId: after),
    ],
  );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    if (team.isNotEmpty) 'team': [for (final b in team) b.toJson()],
    if (entry != null) 'route': entry!.toJson(),
    if (markers.isNotEmpty) 'markers': [for (final m in markers) m.toJson()],
    if (!entrancePassage.isEmpty) 'entrance': entrancePassage.toJson(),
    if (teamPaceMetersPerMinute != null) 'pace': teamPaceMetersPerMinute,
  };

  /// Null for anything this build cannot read as overhead settings.
  /// Unreadable buddies and markers are skipped, the rest kept.
  static PlanOverhead? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final enabled = json['enabled'];
    final team = json['team'];
    final markers = json['markers'];
    final pace = json['pace'];
    final entry = RouteEntry.tryFromJson(json['route']);
    return PlanOverhead(
      enabled: enabled is bool ? enabled : false,
      team: [
        if (team is List)
          for (final entry in team) ?OverheadBuddy.tryFromJson(entry),
      ],
      entry: entry,
      markers: [
        if (entry == null && markers is List)
          for (final entry in markers) ?RouteMarker.tryFromJson(entry),
      ],
      entrancePassage: entry == null
          ? PassageInfo.fromJson(json['entrance'])
          : PassageInfo.empty,
      teamPaceMetersPerMinute: pace is num && pace.isFinite && pace > 0
          ? pace.toDouble()
          : null,
    );
  }

  @override
  List<Object?> get props => [
    enabled,
    team,
    entry,
    markers,
    entrancePassage,
    teamPaceMetersPerMinute,
  ];
}

/// Whether this build reads all of [raw], an overhead settings map, that
/// shapes the route (issue #5534): its switch, the team pace, every passage
/// current, and every marker, each where [placed] finds its `after`. Pace
/// and current set how long the exit takes. [PlanOverhead.tryFromJson]
/// skips what it cannot read; a plan that also stores the exit generated
/// from these settings keeps that exit rather than trust a route read in
/// part.
///
/// A plan file's markers and Ts get fresh ids on import, so [idsStored] false
/// accepts one without; a stored one keeps its own and must carry it.
bool overheadMapIsWhole(
  Object? raw, {
  required bool Function(Object? after) placed,
  required bool Function(Object? after) atStart,
  bool idsStored = false,
}) {
  if (raw is! Map || raw['enabled'] is! bool) return false;
  final pace = raw['pace'];
  if (pace != null && !(pace is num && pace.isFinite && pace > 0)) {
    return false;
  }
  // The older form beside a route entry is for older builds only.
  if (raw['route'] case final route?) {
    return routeEntryMapIsWhole(
      route,
      placed: placed,
      atStart: atStart,
      idsStored: idsStored,
    );
  }
  if (!_passageIsWhole(raw['entrance'])) return false;
  final markers = raw['markers'];
  if (markers == null) return true;
  if (markers is! List) return false;
  return markers.every(
    (entry) =>
        entry is Map &&
        placed(entry['after']) &&
        _passageIsWhole(entry['next']) &&
        RouteMarker.tryFromJson({
              ...entry,
              if (!idsStored) 'id': 'check',
              'after': 'check',
            }) !=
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

/// Whether [json], a `dive_plans.overhead_json` value, reads whole (see
/// [overheadMapIsWhole]). A marker after a segment the plan no longer has
/// still reads: the route ignores it, as it does in the editor.
bool storedOverheadIsWhole(String? json) {
  if (json == null || json.isEmpty) return false;
  try {
    return overheadMapIsWhole(
      jsonDecode(json),
      placed: (after) => after is String && after.isNotEmpty,
      atStart: (after) => after == RouteJunction.atStart,
      idsStored: true,
    );
  } on FormatException {
    return false;
  }
}

/// The `dive_plans.overhead_json` value for [overhead]: null when there is
/// none.
String? encodePlanOverhead(PlanOverhead? overhead) =>
    overhead == null ? null : jsonEncode(overhead.toJson());

/// Reads `dive_plans.overhead_json`. A synced row can come from a newer
/// build, so anything unreadable reads as no overhead rather than failing
/// the plan.
PlanOverhead? decodePlanOverhead(String? json) {
  if (json == null || json.isEmpty) return null;
  try {
    return PlanOverhead.tryFromJson(jsonDecode(json));
  } on FormatException {
    return null;
  }
}
