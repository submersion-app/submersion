/// What a site bubble's area stands for on the Insights map.
enum SiteMapSizeBy {
  /// The number of dives at the site.
  dives,

  /// The measured time underwater at the site.
  time,

  /// Every bubble the same size.
  same,
}

/// A number a site bubble can be colored by.
enum SiteMapMeasure {
  /// The deepest max depth logged at the site.
  deepest,

  /// The mean of the dives' average depths.
  averageDepth,

  /// The mean water temperature.
  waterTemperature,

  /// The mean of the dives' own ratings.
  rating,
}

/// A category a site bubble can be colored by: the site takes its most
/// common recorded value.
enum SiteMapCategory { diveType, gas, circuit, entry, waterType, visibility }

/// How the Sites layer colors its bubbles.
sealed class SiteMapColorBy {
  const SiteMapColorBy();
}

/// Every bubble in one color.
final class SiteMapColorNone extends SiteMapColorBy {
  const SiteMapColorNone();

  @override
  bool operator ==(Object other) => other is SiteMapColorNone;

  @override
  int get hashCode => (SiteMapColorNone).hashCode;
}

/// Bubbles colored by the class [measure] falls in.
final class SiteMapColorMeasure extends SiteMapColorBy {
  const SiteMapColorMeasure(this.measure);

  final SiteMapMeasure measure;

  @override
  bool operator ==(Object other) =>
      other is SiteMapColorMeasure && other.measure == measure;

  @override
  int get hashCode => Object.hash(SiteMapColorMeasure, measure);
}

/// Bubbles colored by the site's most common [category] value.
final class SiteMapColorCategory extends SiteMapColorBy {
  const SiteMapColorCategory(this.category);

  final SiteMapCategory category;

  @override
  bool operator ==(Object other) =>
      other is SiteMapColorCategory && other.category == category;

  @override
  int get hashCode => Object.hash(SiteMapColorCategory, category);
}
