/// What a run of the data repairs put right (issue #6053).
library;

/// Counts of corrected rows, one per correction. The repairs themselves are
/// `runDataRepairs` in `migrations/data_repairs_run.dart`.
class DataRepairCounts {
  const DataRepairCounts({
    this.dives = 0,
    this.computers = 0,
    this.internal = 0,
    this.failures = 0,
  });

  /// Data sources, computer links, shared cylinders, course and owner links.
  final int dives;

  /// Serials, computers registered, connections and gear items.
  final int computers;

  /// Profile history rows and settings values: bookkeeping no diver would
  /// recognise, so Repair database counts it with the dive details.
  final int internal;

  /// Repairs that threw. The others still ran.
  final int failures;

  bool get isEmpty =>
      dives == 0 && computers == 0 && internal == 0 && failures == 0;

  DataRepairCounts operator +(DataRepairCounts other) => DataRepairCounts(
    dives: dives + other.dives,
    computers: computers + other.computers,
    internal: internal + other.internal,
    failures: failures + other.failures,
  );
}
