/// What a dive breathed, as DMAC 35's diving-day rules read it.
enum EsotGas {
  /// Open-circuit air only: the day stays a rest day.
  air,

  /// Open-circuit gas richer than air at some point of the dive.
  enriched,

  /// A rebreather loop (CCR or SCR).
  rebreather,

  /// Not known, as on a gauge dive: its own dose is unknown.
  unknown;

  /// Whether a dive on this gas makes its day a counted diving day.
  bool get countsAsDivingDay => this != air;
}
