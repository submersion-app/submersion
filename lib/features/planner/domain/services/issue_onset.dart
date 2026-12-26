/// A stretch of the dive that adds to a running total, such as oxygen
/// exposure or the gas drawn from one cylinder, so the moment the total
/// first reaches a limit can be found once the dive is computed (#3738).
class RuntimeIncrement {
  const RuntimeIncrement({
    required this.startRuntime,
    required this.durationSeconds,
    required this.amount,
  });

  /// Elapsed dive time when the stretch begins, in seconds.
  final int startRuntime;

  /// Zero for a lump charged at one instant.
  final int durationSeconds;
  final double amount;
}

/// The runtime at which [start] plus [increments] first reaches [threshold],
/// each increment accruing evenly over its duration. Increments are read in
/// dive order, whatever order they were charged in, with a lump ahead of a
/// stretch starting at the same moment. 0 when [start] is already there, as
/// for a repetitive dive that begins with the exposure earlier dives left;
/// null when it is never reached.
int? runtimeReaching(
  Iterable<RuntimeIncrement> increments, {
  required double threshold,
  double start = 0,
}) {
  if (start >= threshold) return 0;
  final inDiveOrder = [...increments]
    ..sort((a, b) {
      final byStart = a.startRuntime.compareTo(b.startRuntime);
      return byStart != 0
          ? byStart
          : a.durationSeconds.compareTo(b.durationSeconds);
    });
  var total = start;
  for (final step in inDiveOrder) {
    final after = total + step.amount;
    if (after >= threshold && step.amount > 0) {
      final fraction = (threshold - total) / step.amount;
      return step.startRuntime + (fraction * step.durationSeconds).round();
    }
    total = after;
  }
  return null;
}

/// How much of [increments] has accrued by [runtime], each accruing evenly
/// over its duration. A lump counts once [runtime] is past it, so one charged
/// at exactly [runtime] is still to come (#4475).
double amountAccruedBy(Iterable<RuntimeIncrement> increments, int runtime) {
  var total = 0.0;
  for (final step in increments) {
    if (step.startRuntime >= runtime) continue;
    final end = step.startRuntime + step.durationSeconds;
    total += step.durationSeconds <= 0 || end <= runtime
        ? step.amount
        : step.amount * (runtime - step.startRuntime) / step.durationSeconds;
  }
  return total;
}

/// The runtime within a leg from [startDepth] to [endDepth] at which
/// [exceeds] first holds. [exceeds] must depend on depth alone and change
/// only once across each stretch of the leg, as every depth limit does
/// (deeper is worse for ppO2, END and gas density; shallower is worse for a
/// hypoxic gas), so the crossing is found by bisection.
///
/// [breaks] are depths where [exceeds] may jump, such as the CCR ascent
/// setpoint stages a leg passes (#5923): there a limit can be broken in the
/// middle of the leg and kept again before its end. The leg is searched
/// stretch by stretch between them, in the order it is travelled. Falls back
/// to the leg's start when the limit is already broken there or,
/// defensively, never broken at all.
int legOnsetRuntime({
  required int startRuntime,
  required int durationSeconds,
  required double startDepth,
  required double endDepth,
  required bool Function(double depth) exceeds,
  Iterable<double> breaks = const [],
}) {
  if (durationSeconds <= 0 || exceeds(startDepth)) return startRuntime;
  double depthAt(double fraction) =>
      startDepth + (endDepth - startDepth) * fraction;
  // Each break inside the leg as a fraction of it, in travel order.
  final fractions = <double>{
    for (final depth in breaks)
      if (endDepth != startDepth)
        (depth - startDepth) / (endDepth - startDepth),
  }.where((f) => f > 0 && f < 1).toList()..sort();
  final bounds = [0.0, ...fractions, 1.0];
  for (var i = 1; i < bounds.length; i++) {
    var lo = bounds[i - 1];
    var hi = bounds[i];
    // Within the limit at lo: the leg's start, or the end of a stretch that
    // was passed over for being within it.
    if (!exceeds(depthAt(hi))) continue;
    for (var step = 0; step < 24; step++) {
      final mid = (lo + hi) / 2;
      if (exceeds(depthAt(mid))) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return startRuntime + (hi * durationSeconds).round();
  }
  return startRuntime;
}
