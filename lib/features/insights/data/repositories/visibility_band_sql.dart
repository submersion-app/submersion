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

  /// The WHEN branches over columns prefixed by [prefix] (`''` or `'d.'`),
  /// each dive read on the scale for its water type, the SQL expression
  /// [waterType] (see [waterTypeExpr]). Fresh and brackish come first,
  /// guarded by their water type; salt comes last and unguarded, so it also
  /// takes a dive whose water type is unknown.
  static String whenBranches(String prefix, {required String waterType}) => [
    _branches(prefix, guard: "$waterType = 'fresh' AND "),
    _branches(prefix, guard: "$waterType = 'brackish' AND "),
    _branches(prefix, guard: ''),
  ].join('\n');

  static String _branches(String prefix, {required String guard}) {
    final p = prefix;
    return '''
      WHEN $guard${p}visibility_meters IS NOT NULL THEN
        CASE
          WHEN ${p}visibility_meters >= ? THEN 'excellent'
          WHEN ${p}visibility_meters >= ? THEN 'good'
          WHEN ${p}visibility_meters >= ? THEN 'moderate'
          ELSE 'poor'
        END
      WHEN $guard(${p}visibility_min_meters IS NOT NULL
        OR ${p}visibility_max_meters IS NOT NULL) THEN
        CASE
          WHEN ${p}visibility_min_meters >= ? THEN 'excellent'
          WHEN ${p}visibility_min_meters >= ?
            AND ${p}visibility_max_meters <= ? THEN 'good'
          WHEN ${p}visibility_min_meters >= ?
            AND ${p}visibility_max_meters <= ? THEN 'moderate'
          WHEN ${p}visibility_max_meters <= ? THEN 'poor'
          ELSE '$visibilityRangeSpanningKey'
        END''';
  }

  /// The values [whenBranches] binds, in placeholder order: fresh, brackish,
  /// then salt.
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
