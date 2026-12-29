/// Why an export layer has nothing to draw for an item (issue #5143). The
/// sheet shows it under the layer's switch.
enum LayerUnavailable {
  /// The item is on no dive.
  noDive,

  /// The item is not matched to a moment of its dive's profile.
  notPositioned,

  /// The dive has no profile.
  noProfile,

  /// No animals were found on the item (or it was never analysed).
  notAnalysed,

  /// Animals were found, but none has a name the export carries.
  noNames,

  /// No diver on the item has a name the export can carry (issue #5887):
  /// none found, none named, or diver finding off.
  noNamedDivers,
}

/// Why the dive computer face and the mini profile cannot be drawn, or null
/// when they can: the viewer's own preconditions.
LayerUnavailable? diveLayerReason({
  required bool hasDive,
  required bool positioned,
  required bool hasProfile,
}) {
  if (!hasDive) return LayerUnavailable.noDive;
  if (!hasProfile) return LayerUnavailable.noProfile;
  if (!positioned) return LayerUnavailable.notPositioned;
  return null;
}

/// Why species names cannot be drawn, or null when they can.
LayerUnavailable? speciesLayerReason({
  required bool analysed,
  required bool hasNames,
}) {
  if (!analysed) return LayerUnavailable.notAnalysed;
  if (!hasNames) return LayerUnavailable.noNames;
  return null;
}

/// Why diver names cannot be drawn, or null when [namedDivers] of them
/// can (issue #5887).
LayerUnavailable? diverLayerReason({required int namedDivers}) =>
    namedDivers > 0 ? null : LayerUnavailable.noNamedDivers;

/// A selection's reason: none when any item has the layer, else the first
/// item's.
LayerUnavailable? combinedReason(Iterable<LayerUnavailable?> reasons) {
  LayerUnavailable? first;
  for (final reason in reasons) {
    if (reason == null) return null;
    first ??= reason;
  }
  return first;
}
