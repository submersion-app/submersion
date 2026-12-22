/// Available map tile styles.
enum MapStyle {
  openStreetMap,
  openTopoMap,
  esriSatellite,

  /// Esri Ocean, depth-shaded, with its own labels layer (see
  /// `MapTileConfig.labelsUrlTemplate`).
  nautical;

  /// Parse from stored string, defaulting to openStreetMap.
  static MapStyle fromName(String name) {
    return MapStyle.values.firstWhere(
      (e) => e.name == name,
      orElse: () => MapStyle.openStreetMap,
    );
  }
}
