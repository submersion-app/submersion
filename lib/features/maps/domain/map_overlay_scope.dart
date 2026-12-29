/// Which chart overlays a map may draw above its basemap (issue #5356).
///
/// A map with the layers menu (`MapCornerControls`) shows every overlay the
/// diver switched on, so the menu always describes what is on screen.
/// Thumbnails show none, and a small map with no menu that has always shown
/// depth keeps showing depth alone.
enum MapOverlayScope {
  /// The basemap only.
  none,

  /// The basemap and depth contours.
  depthOnly,

  /// The basemap and every overlay the diver switched on.
  all,
}
