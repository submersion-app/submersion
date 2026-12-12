import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/query/registry/query_field.dart';

/// The exposure protection of the dive aliased [r]: the warmest suit in its
/// gear, else the dive's own pick (issue #5144). The SQL twin of
/// `Dive.effectiveExposureProtection`: a drysuit ranks above a semi-dry
/// wetsuit, which ranks above any other wetsuit, which ranks above a
/// shorty. The style is the curated `suit_style`, trimmed, as the Dart side
/// and the Insights suit query read it.
String diveEffectiveExposureProtectionSql(String r) => '''
COALESCE((SELECT CASE MAX(CASE
      WHEN ge.type = 'drysuit' THEN 4
      WHEN TRIM(gs.value_text) = 'semi_dry' THEN 3
      WHEN TRIM(gs.value_text) = 'shorty' THEN 1
      ELSE 2 END)
    WHEN 4 THEN 'drysuit' WHEN 3 THEN 'semiDry'
    WHEN 2 THEN 'wetsuit' WHEN 1 THEN 'shorty' END
  FROM dive_equipment gde
  JOIN equipment ge ON ge.id = gde.equipment_id
    AND ge.type IN ('wetsuit', 'drysuit')
  LEFT JOIN equipment_attributes gs ON gs.equipment_id = ge.id
    AND ge.type = 'wetsuit'
    AND gs.attr_key = 'suit_style'
    AND gs.is_custom = 0
  WHERE gde.dive_id = $r.id), $r.exposure_protection)''';

/// The dive query's `exposureProtection` field, read through
/// [diveEffectiveExposureProtectionSql] so a dive is found by the suit its
/// gear holds, and re-ticked when that gear changes.
final QueryField diveExposureProtectionQueryField = () {
  final sql = diveEffectiveExposureProtectionSql('{r}');
  return QueryField(
    key: 'exposureProtection',
    type: FieldType.enumName,
    sql: sql,
    emptySql: '$sql IS NULL',
    labelKey: 'query_dives_exposureProtection',
    enumValues: [for (final v in ExposureProtection.values) v.name],
    tables: const ['dive_equipment', 'equipment', 'equipment_attributes'],
  );
}();
