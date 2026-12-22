import 'package:submersion/core/constants/enums.dart';

/// Service record DTO for equipment maintenance export/import.
///
/// This is a lightweight transfer object used by the export service,
/// separate from the domain ServiceRecord entity.
class ServiceRecord {
  final String id;
  final String equipmentId;
  final ServiceCategory serviceCategory;

  /// The service kind (clock) the record fulfils (issue #2651); null when
  /// untagged.
  final String? serviceKindId;
  final DateTime serviceDate;

  /// The wall-clock time of day the service was done, in minutes after
  /// midnight (issue #5851); null when none was given.
  final int? serviceTimeMinutes;
  final String? provider;
  final double? cost;
  final String currency;
  final DateTime? nextServiceDue;
  final String notes;

  /// The version a firmware update installed (issue #5104).
  final String? firmwareVersion;

  const ServiceRecord({
    required this.id,
    required this.equipmentId,
    required this.serviceCategory,
    this.serviceKindId,
    required this.serviceDate,
    this.serviceTimeMinutes,
    this.provider,
    this.cost,
    this.currency = 'USD',
    this.nextServiceDue,
    this.notes = '',
    this.firmwareVersion,
  });
}
