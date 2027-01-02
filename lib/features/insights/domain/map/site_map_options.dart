/// What a site bubble's area stands for on the Insights map.
enum SiteMapSizeBy {
  /// The number of dives at the site.
  dives,

  /// The measured time underwater at the site.
  time,

  /// The distinct species sighted at the site.
  species,

  /// The money landed on the site, in the chosen currency.
  money,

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

  /// The distinct species sighted at the site.
  species,

  /// Money landed on the site over the dives with money behind them.
  spentPerDive,

  /// When the site was first dived.
  firstVisit,

  /// When the site was last dived.
  lastVisit,

  /// Dives in the last 12 months minus dives in the 12 before.
  yearChange,

  /// The share of the site's dives that used the picked gear item.
  gearShare,
}

/// A category a site bubble can be colored by: the site takes its most
/// common recorded value.
enum SiteMapCategory {
  diveType,
  gas,
  circuit,
  entry,
  waterType,
  visibility,
  tide,
  tag,
  customField,
  course,
}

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

/// Bubbles sized by the dives of either of two groups and colored by which
/// one leads at the site (issue #6431).
final class SiteMapColorCompare extends SiteMapColorBy {
  const SiteMapColorCompare();

  @override
  bool operator ==(Object other) => other is SiteMapColorCompare;

  @override
  int get hashCode => (SiteMapColorCompare).hashCode;
}

/// [color] as a saved map view writes it.
String encodeSiteMapColorBy(SiteMapColorBy color) => switch (color) {
  SiteMapColorNone() => 'none',
  SiteMapColorMeasure(:final measure) => 'measure:${measure.name}',
  SiteMapColorCategory(:final category) => 'category:${category.name}',
  SiteMapColorCompare() => 'compare',
};

/// The choice [text] stands for, or null when this build has none such.
SiteMapColorBy? decodeSiteMapColorBy(String text) {
  if (text == 'none') return const SiteMapColorNone();
  if (text == 'compare') return const SiteMapColorCompare();
  final at = text.indexOf(':');
  if (at < 0) return null;
  final name = text.substring(at + 1);
  switch (text.substring(0, at)) {
    case 'measure':
      final measure = SiteMapMeasure.values.asNameMap()[name];
      return measure == null ? null : SiteMapColorMeasure(measure);
    case 'category':
      final category = SiteMapCategory.values.asNameMap()[name];
      return category == null ? null : SiteMapColorCategory(category);
    default:
      return null;
  }
}
