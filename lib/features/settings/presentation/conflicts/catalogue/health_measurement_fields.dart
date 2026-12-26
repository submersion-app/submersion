import 'package:submersion/features/settings/presentation/conflicts/conflict_field.dart';

/// Labels for the provenance retained with measurements imported from Apple
/// Health. The generic labels are intentional: these fields are shared by
/// other imported records and already have translated strings in every locale.
final Map<String, ConflictField> healthMeasurementFields = {
  // These are open-ended HealthKit provenance values, not app-defined enums.
  'measurementType': ConflictField(
    (l) => l.settings_conflict_field_sourceType,
    FieldKind.shortText,
  ),
  'canonicalUnit': ConflictField(
    (l) => l.settings_conflict_field_valueUnit,
    FieldKind.shortText,
  ),
  'sourceUnit': ConflictField(
    (l) => l.settings_conflict_field_valueUnit,
    FieldKind.shortText,
  ),
  'endedAt': ConflictField(
    (l) => l.settings_conflict_field_measuredAt,
    FieldKind.dateTime,
  ),
  'sourceId': ConflictField(
    (l) => l.settings_conflict_field_sourceUuid,
    FieldKind.shortText,
  ),
  'sourceName': ConflictField(
    (l) => l.settings_conflict_field_source,
    FieldKind.shortText,
  ),
  'sourceDeviceId': ConflictField(
    (l) => l.settings_conflict_field_sourceRef,
    FieldKind.shortText,
  ),
  'deviceModel': ConflictField(
    (l) => l.settings_conflict_field_deviceName,
    FieldKind.shortText,
  ),
  'sourceKind': ConflictField(
    (l) => l.settings_conflict_field_sourceType,
    FieldKind.shortText,
  ),
};
