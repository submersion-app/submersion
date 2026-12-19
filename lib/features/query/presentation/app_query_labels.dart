import 'package:flutter/widgets.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/presentation/query_labels.dart';
import 'package:submersion/core/query/registry/query_field.dart';
import 'package:submersion/core/query/registry/query_relation.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/features/dive_log/presentation/widgets/exposure_protection_display.dart';
import 'package:submersion/features/dive_log/presentation/widgets/safety_finding_text.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';
import 'package:submersion/features/dive_log/presentation/widgets/weekday_filter_selector.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/site_difficulty_display.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/documents/presentation/document_l10n.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration.dart';
import 'package:submersion/features/insights/domain/time_of_day_bucket.dart';
import 'package:submersion/features/insights/presentation/formatters/distribution_labels.dart';
import 'package:submersion/features/insights/presentation/formatters/tank_configuration_labels.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/query/presentation/query_label_lookup.dart';
import 'package:submersion/features/weight_planner/presentation/widgets/weight_enum_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_context.dart';

/// [QueryLabels] over the app's ARB strings and enum display extensions.
///
/// Enum values are matched by the registry field's label key, which names
/// the subject and field (`query_dives_waterType`), so the same stored name
/// on two entities cannot be confused.
class AppQueryLabels implements QueryLabels {
  AppQueryLabels(this._context) : _l10n = _context.l10n;

  final BuildContext _context;
  final AppLocalizations _l10n;

  static const _weekdays = [
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  ];

  @override
  String field(QueryField field) => queryLabelForKey(_l10n, field.labelKey);

  @override
  String relation(QueryRelation relation) =>
      queryLabelForKey(_l10n, relation.labelKey);

  @override
  String entity(QuerySubject subject) =>
      queryLabelForKey(_l10n, 'query_entity_${subject.name}');

  @override
  String op(QueryOp op) => queryLabelForKey(_l10n, 'query_op_${op.name}');

  @override
  String enumValue(QueryField field, String value) {
    T? byName<T extends Enum>(List<T> values) {
      for (final v in values) {
        if (v.name == value) return v;
      }
      return null;
    }

    switch (field.labelKey) {
      case 'query_dives_waterType':
        return byName(WaterType.values)?.localizedName(_l10n) ?? value;
      case 'query_dives_currentStrength':
        return byName(CurrentStrength.values)?.localizedName(_l10n) ?? value;
      case 'query_dives_entryMethod':
      case 'query_dives_exitMethod':
        return byName(EntryMethod.values)?.localizedName(_l10n) ?? value;
      case 'query_dives_diveMode':
        return byName(DiveMode.values)?.localizedName(_l10n) ?? value;
      case 'query_dives_gas':
        return switch (value) {
          'air' => _l10n.insights_focus_gas_air,
          'nitrox' => _l10n.insights_focus_gas_nitrox,
          'trimix' => _l10n.insights_focus_gas_trimix,
          _ => value,
        };
      case 'query_dives_timeOfDay':
        // The Time Patterns chart's own labels (issue #5623).
        final bucket = byName(TimeOfDayBucket.values);
        return bucket == null
            ? value
            : timeOfDayDistributionLabel(bucket.key, _l10n);
      case 'query_dives_exposureProtection':
        return byName(ExposureProtection.values)?.localizedName(_l10n) ?? value;
      case 'query_dives_weatherConditions':
        return byName(WeatherCondition.values)?.localizedName(_l10n) ?? value;
      case 'query_dives_tankConfig':
        final configuration = byName(TankBaseConfiguration.values);
        return configuration == null
            ? value
            : tankBaseConfigurationLabel(_l10n, configuration);
      case 'query_dives_weekday':
        final i = _weekdays.indexOf(value);
        return i < 0 ? value : weekdayAbbreviation(_context, i + 1);
      case 'query_weights_type':
        return byName(WeightType.values)?.localizedName(_l10n) ?? value;
      // Not TankRole.fromName, which reads an unknown role as back gas.
      case 'query_tanks_role':
        return byName(TankRole.values)?.localizedName(_l10n) ?? value;
      case 'query_equipment_type':
        return byName(EquipmentType.values)?.localizedName(_l10n) ?? value;
      case 'query_equipment_status':
        return byName(EquipmentStatus.values)?.localizedName(_l10n) ?? value;
      case 'query_trips_tripType':
        return switch (byName(TripType.values)) {
          TripType.shore => _l10n.trips_type_shore,
          TripType.liveaboard => _l10n.trips_type_liveaboard,
          TripType.resort => _l10n.trips_type_resort,
          TripType.dayTrip => _l10n.trips_type_dayTrip,
          null => value,
        };
      case 'query_dives_sacTrend':
      case 'query_dives_finalStop':
        return queryLabelForKey(_l10n, '${field.labelKey}_$value');
      case 'query_findings_rule':
        final rule = SafetyRuleId.fromDbValue(value);
        return rule == null ? value : safetyRuleLabel(rule, _l10n);
      case 'query_equipment_serviceDue':
        return queryLabelForKey(_l10n, 'query_equipment_serviceDue_$value');
      case 'query_sites_difficulty':
        return byName(SiteDifficulty.values)?.localizedName(_l10n) ?? value;
      // Built-ins localize; a custom agency or level shows its name (issue
      // #690).
      case 'query_certifications_agency':
      case 'query_courses_agency':
        return _context.certificationCatalog.agency(value).localizedName(_l10n);
      case 'query_species_category':
        return byName(SpeciesCategory.values)?.localizedName(_l10n) ?? value;
      case 'query_documents_type':
        return documentTypeLabel(_l10n, DocumentType.fromStorage(value));
      // As the saved plans list heads them.
      case 'query_divePlans_mode':
        return value.toUpperCase();
      case 'query_certifications_level':
        return _context.certificationCatalog.level(value).localizedName(_l10n);
      default:
        return value;
    }
  }
}
