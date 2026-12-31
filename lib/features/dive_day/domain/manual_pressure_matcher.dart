import 'package:submersion/features/dive_day/domain/manual_pressure_observation.dart';

class PressureMatchBoundary {
  const PressureMatchBoundary({required this.diveId, required this.endpoint});
  final String diveId;
  final String endpoint; // start | end
}

/// Returns only unambiguous chronological candidates. It deliberately does
/// not use nearest-neighbour matching or a narrow entry/exit time window.
List<ManualPressureObservation> candidatesForBoundary({
  required List<ManualPressureObservation> observations,
  required DateTime entry,
  required DateTime exit,
  required String endpoint,
}) {
  final eligible = observations.where(
    (o) =>
        !o.assignmentConfirmed &&
        (o.boundary == null || o.boundary == endpoint) &&
        o.observedAt.isBefore(endpoint == 'start' ? entry : exit),
  );
  final sorted = eligible.toList()
    ..sort((a, b) => a.observedAt.compareTo(b.observedAt));
  if (sorted.isEmpty) return const [];
  // A single latest candidate is safe to propose only when it is not tied
  // with another observation at the same measurement moment.
  final last = sorted.last;
  final tiedInSource = observations.any(
    (o) => o.id != last.id && o.observedAt == last.observedAt,
  );
  if (tiedInSource) {
    return const [];
  }
  return [last];
}
