import 'package:submersion/features/dive_day/domain/manual_pressure_observation.dart';

/// Propose the last surface reading before entry, or the first after exit.
/// Neighbouring dives bound the surface interval, even for batch imports.
/// Without an explicit boundary, a lone reading between dives is ambiguous.
List<ManualPressureObservation> candidatesForBoundary({
  required List<ManualPressureObservation> observations,
  required DateTime entry,
  required DateTime exit,
  required String endpoint,
  String? tankId,
  DateTime? previousExit,
  DateTime? nextEntry,
}) {
  final start = endpoint == 'start';
  final lower = start ? previousExit : exit;
  final upper = start ? entry : nextEntry;
  final surface =
      observations
          .where(
            (o) =>
                (o.tankId == null || o.tankId == tankId) &&
                (lower == null || !o.observedAt.isBefore(lower)) &&
                (upper == null || !o.observedAt.isAfter(upper)),
          )
          .toList()
        ..sort((a, b) => a.observedAt.compareTo(b.observedAt));
  if (surface.isEmpty) return const [];
  final candidate = start ? surface.last : surface.first;
  // A fill/swap is a new cylinder interval. A later reading cannot
  // describe the previous dive's end, even if the earlier one is missing.
  if (!start && (candidate.context == 'fill' || candidate.context == 'swap')) {
    return const [];
  }
  if (candidate.assignmentConfirmed ||
      (candidate.boundary != null && candidate.boundary != endpoint) ||
      (candidate.boundary == null &&
          lower != null &&
          upper != null &&
          surface.length == 1) ||
      surface.any(
        (o) =>
            o.id != candidate.id &&
            o.observedAt.isAtSameMomentAs(candidate.observedAt),
      )) {
    return const [];
  }
  return [candidate];
}
