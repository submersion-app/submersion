import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';

/// The CASE branches that turn a dive row's visibility into a distribution
/// key, shared by the visibility distribution and the Focus factor rows so
/// the two can never disagree (issue #3226).
///
/// Keys: a [VisibilityBand] name for a measured distance, and for a range
/// that sits wholly inside one band; [visibilityRangeSpanningKey] for a range
/// that crosses a band edge. A measured distance wins over a range on the
/// same row, as in every other reader. The caller adds the legacy `ELSE`.
///
/// The range branch is the SQL twin of [VisibilityScale.bandForRange]; keep
/// them in step. A NULL end makes its comparison NULL, which reads as false,
/// so an open end never satisfies a bound on that side.
abstract final class VisibilityBandSql {
  /// The water type a dive is labelled by (issue #5212): its own, else its
  /// site's. Only a value this build knows counts, so an empty string, or a
  /// newer peer's water type, falls through to the site as
  /// `Dive.effectiveWaterType` does. [dive] and [site] are the table aliases
  /// of `dives` and a LEFT JOINed `dive_sites`.
  static String waterTypeExpr(String dive, String site) =>
      'COALESCE(${_known('$dive.water_type')}, ${_known('$site.water_type')})';

  static String _known(String column) {
    final names = WaterType.values.map((w) => "'${w.name}'").join(', ');
    return 'CASE WHEN $column IN ($names) THEN $column END';
  }

  /// The trip joins [whenBranches] reads (issue #5543): the dive's trip as
  /// [tripAlias] and that trip's valid parent as [parentAlias], by the
  /// side-trip rule of `side_trip_sql.dart` (the parent exists, has no
  /// parent of its own, and is not the trip itself). [dive] is the alias of
  /// `dives` (`d`, or `dives` itself).
  static String tripJoins(
    String dive, {
    String tripAlias = 'vis_trip',
    String parentAlias = 'vis_parent',
  }) =>
      'LEFT JOIN trips $tripAlias ON $tripAlias.id = $dive.trip_id '
      'LEFT JOIN trips $parentAlias '
      'ON $parentAlias.id = $tripAlias.parent_trip_id '
      'AND $parentAlias.parent_trip_id IS NULL '
      'AND $parentAlias.id <> $tripAlias.id';

  /// The WHEN branches over columns prefixed by [prefix] (`''` or `'d.'`).
  ///
  /// A dive on a trip with a usable scale reads on it (issue #5543), else
  /// on its valid parent trip's, both joined by [tripJoins] under
  /// [tripAlias] and [parentAlias]. Otherwise each dive reads on the scale
  /// for its water type, the SQL expression [waterType] (see
  /// [waterTypeExpr]): fresh and brackish guarded by their water type, salt
  /// last and unguarded, so it also takes a dive whose water type is
  /// unknown.
  static String whenBranches(
    String prefix, {
    required String waterType,
    String tripAlias = 'vis_trip',
    String parentAlias = 'vis_parent',
  }) => [
    _branches(prefix, guard: '${_usable(tripAlias)} AND ', t: _trip(tripAlias)),
    _branches(
      prefix,
      guard: 'NOT ${_usable(tripAlias)} AND ${_usable(parentAlias)} AND ',
      t: _trip(parentAlias),
    ),
    _branches(prefix, guard: "$waterType = 'fresh' AND ", t: _bound),
    _branches(prefix, guard: "$waterType = 'brackish' AND ", t: _bound),
    _branches(prefix, guard: '', t: _bound),
  ].join('\n');

  /// Thresholds bound as parameters, in [params]' order.
  static const _bound = (excellent: '?', good: '?', moderate: '?');

  /// The thresholds of the trip row [alias]: a preset's, generated from the
  /// Dart constants so the two cannot drift, else its own custom columns.
  static ({String excellent, String good, String moderate}) _trip(
    String alias,
  ) => (
    excellent: _threshold(alias, 'excellent', (s) => s.excellentAtOrAboveM),
    good: _threshold(alias, 'good', (s) => s.goodAtOrAboveM),
    moderate: _threshold(alias, 'moderate', (s) => s.moderateAtOrAboveM),
  );

  static String _threshold(
    String alias,
    String band,
    double Function(VisibilityScale) of,
  ) {
    final presets = [
      for (final p in VisibilityScalePreset.values)
        if (p != VisibilityScalePreset.custom)
          "WHEN '${p.name}' THEN ${of(VisibilityScale.forPreset(p))}",
    ].join(' ');
    return '(CASE $alias.visibility_scale $presets '
        "WHEN 'custom' THEN $alias.visibility_${band}_m END)";
  }

  /// Whether the trip row [alias] has a usable scale: a known preset, or
  /// Custom with all three thresholds present, positive and strictly
  /// descending (the SQL twin of `Trip.visibilityScale`). False, never
  /// NULL, so `NOT` reads it safely when there is no trip row.
  static String _usable(String alias) {
    final names = VisibilityScalePreset.values
        .where((p) => p != VisibilityScalePreset.custom)
        .map((p) => "'${p.name}'")
        .join(', ');
    final e = '$alias.visibility_excellent_m';
    final g = '$alias.visibility_good_m';
    final m = '$alias.visibility_moderate_m';
    return '(COALESCE($alias.visibility_scale IN ($names), 0) '
        "OR COALESCE($alias.visibility_scale = 'custom' AND $m > 0 "
        'AND $g > $m AND $e > $g, 0))';
  }

  static String _branches(
    String prefix, {
    required String guard,
    required ({String excellent, String good, String moderate}) t,
  }) {
    final p = prefix;
    return '''
      WHEN $guard${p}visibility_meters IS NOT NULL THEN
        CASE
          WHEN ${p}visibility_meters >= ${t.excellent} THEN 'excellent'
          WHEN ${p}visibility_meters >= ${t.good} THEN 'good'
          WHEN ${p}visibility_meters >= ${t.moderate} THEN 'moderate'
          ELSE 'poor'
        END
      WHEN $guard(${p}visibility_min_meters IS NOT NULL
        OR ${p}visibility_max_meters IS NOT NULL) THEN
        CASE
          WHEN ${p}visibility_min_meters >= ${t.excellent} THEN 'excellent'
          WHEN ${p}visibility_min_meters >= ${t.good}
            AND ${p}visibility_max_meters <= ${t.excellent} THEN 'good'
          WHEN ${p}visibility_min_meters >= ${t.moderate}
            AND ${p}visibility_max_meters <= ${t.good} THEN 'moderate'
          WHEN ${p}visibility_max_meters <= ${t.moderate} THEN 'poor'
          ELSE '$visibilityRangeSpanningKey'
        END''';
  }

  /// The values [whenBranches] binds, in placeholder order: fresh, brackish,
  /// then salt. The trip branches bind nothing: their thresholds are column
  /// expressions.
  static List<double> params(VisibilityScales scales) => [
    ..._params(scales.fresh),
    ..._params(scales.brackish),
    ..._params(scales.salt),
  ];

  static List<double> _params(VisibilityScale s) => [
    s.excellentAtOrAboveM,
    s.goodAtOrAboveM,
    s.moderateAtOrAboveM,
    s.excellentAtOrAboveM,
    s.goodAtOrAboveM,
    s.excellentAtOrAboveM,
    s.moderateAtOrAboveM,
    s.goodAtOrAboveM,
    s.moderateAtOrAboveM,
  ];
}
