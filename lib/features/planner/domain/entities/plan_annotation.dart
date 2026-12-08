import 'dart:convert';
import 'dart:math' as math;

import 'package:characters/characters.dart';
import 'package:equatable/equatable.dart';

/// The icons a plan note can carry (issue #3533). Stored by name: an unknown
/// name reads as no icon, so a newer build's icon never breaks this one.
enum PlanAnnotationIcon {
  note,
  flag,
  stageDrop,
  stagePickup,
  junction,
  gasSwitch,
  turn,
  warning,
}

/// A note on a dive plan's profile (issue #3533): a tag, an optional icon and
/// description, pinned to a runtime and a depth. Anchored to the point, not to
/// a segment, so it never moves when the plan changes; the diver moves it.
class PlanAnnotation extends Equatable {
  /// The tag is what the chart and a wetnotes slate show, so it stays short.
  static const int maxTagLength = 24;

  final String id;

  /// Seconds from the start of the dive.
  final int runtimeSeconds;

  /// Metres.
  final double depthMeters;

  final String tag;
  final PlanAnnotationIcon? icon;

  /// The longer text for the debrief; empty for none.
  final String description;

  const PlanAnnotation({
    required this.id,
    required this.runtimeSeconds,
    required this.depthMeters,
    required this.tag,
    this.icon,
    this.description = '',
  });

  PlanAnnotation copyWith({
    int? runtimeSeconds,
    double? depthMeters,
    String? tag,
    PlanAnnotationIcon? icon,
    bool clearIcon = false,
    String? description,
  }) => PlanAnnotation(
    id: id,
    runtimeSeconds: runtimeSeconds ?? this.runtimeSeconds,
    depthMeters: depthMeters ?? this.depthMeters,
    tag: tag ?? this.tag,
    icon: clearIcon ? null : (icon ?? this.icon),
    description: description ?? this.description,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    't': runtimeSeconds,
    'd': depthMeters,
    'tag': tag,
    if (icon != null) 'icon': icon!.name,
    if (description.isNotEmpty) 'text': description,
  };

  /// Null for an entry this build cannot read: a missing id or tag, a time or
  /// depth that is not a number. A negative time or depth is clamped to 0.
  static PlanAnnotation? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final tag = json['tag'];
    final time = json['t'];
    final depth = json['d'];
    if (id is! String || id.isEmpty) return null;
    if (tag is! String || tag.trim().isEmpty) return null;
    if (time is! num || depth is! num) return null;
    final iconName = json['icon'];
    final text = json['text'];
    return PlanAnnotation(
      id: id,
      runtimeSeconds: math.max(0, time.round()),
      depthMeters: math.max(0, depth.toDouble()),
      // A hand-written or newer file may carry a longer tag than the editor
      // allows: cut it to the same limit, counted in characters as the
      // editor counts them.
      tag: tag.characters.take(maxTagLength).toString(),
      icon: iconName is String
          ? PlanAnnotationIcon.values.asNameMap()[iconName]
          : null,
      description: text is String ? text : '',
    );
  }

  @override
  List<Object?> get props => [
    id,
    runtimeSeconds,
    depthMeters,
    tag,
    icon,
    description,
  ];
}

/// [annotations] in runtime order; ties by depth, then id, so the order is
/// stable whatever order they were added in.
List<PlanAnnotation> sortedAnnotations(Iterable<PlanAnnotation> annotations) =>
    [...annotations]..sort((a, b) {
      final byTime = a.runtimeSeconds.compareTo(b.runtimeSeconds);
      if (byTime != 0) return byTime;
      final byDepth = a.depthMeters.compareTo(b.depthMeters);
      if (byDepth != 0) return byDepth;
      return a.id.compareTo(b.id);
    });

/// The `dive_plans.annotations_json` value for [annotations]: null when there
/// are none.
String? encodePlanAnnotations(List<PlanAnnotation> annotations) =>
    annotations.isEmpty
    ? null
    : jsonEncode([for (final a in annotations) a.toJson()]);

/// Reads `dive_plans.annotations_json`. A synced row can come from a newer
/// build, so anything unreadable is skipped rather than failing the plan.
List<PlanAnnotation> decodePlanAnnotations(String? json) {
  if (json == null || json.isEmpty) return const [];
  final Object? decoded;
  try {
    decoded = jsonDecode(json);
  } on FormatException {
    return const [];
  }
  if (decoded is! List) return const [];
  return sortedAnnotations([
    for (final entry in decoded) ?PlanAnnotation.tryFromJson(entry),
  ]);
}

/// A note's runtime as minutes and seconds, `12:05`; hours roll into the
/// minutes (`95:00`), as on a runtime slate.
String formatPlanRuntime(int seconds) {
  final safe = seconds < 0 ? 0 : seconds;
  final minutes = safe ~/ 60;
  final rest = (safe % 60).toString().padLeft(2, '0');
  return '$minutes:$rest';
}
