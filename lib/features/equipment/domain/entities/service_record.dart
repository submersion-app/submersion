import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/enums.dart';

/// Represents an equipment service record
class ServiceRecord extends Equatable {
  final String id;
  final String equipmentId;
  final ServiceCategory serviceCategory;

  /// Which service kind (clock) this record fulfills; null = untagged.
  final String? serviceKindId;
  final DateTime serviceDate;

  /// The wall-clock time of day the service was done, in minutes after
  /// midnight (issue #5851); null when no time was given. Hours and dives
  /// clocks count usage from it, else from the start of [serviceDate].
  final int? serviceTimeMinutes;
  final String? provider;
  final double? cost;
  final String currency;
  final DateTime? nextServiceDue;
  final String notes;

  /// The version a firmware update installed (issue #5104); null for every
  /// other kind of record.
  final String? firmwareVersion;
  final DateTime createdAt;
  final DateTime updatedAt;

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
    required this.createdAt,
    required this.updatedAt,
  });

  /// Check if service is overdue
  bool get isOverdue {
    if (nextServiceDue == null) return false;
    return DateTime.now().isAfter(nextServiceDue!);
  }

  /// Check if service is due within the given number of days
  bool dueWithin(int days) {
    if (nextServiceDue == null) return false;
    final threshold = DateTime.now().add(Duration(days: days));
    return nextServiceDue!.isBefore(threshold) && !isOverdue;
  }

  /// Days until next service due (null if no date set or already overdue)
  int? get daysUntilDue {
    if (nextServiceDue == null || isOverdue) return null;
    return nextServiceDue!.difference(DateTime.now()).inDays;
  }

  /// Create a copy with updated fields
  ServiceRecord copyWith({
    String? id,
    String? equipmentId,
    ServiceCategory? serviceCategory,
    String? serviceKindId,
    DateTime? serviceDate,
    Object? serviceTimeMinutes = _undefined,
    String? provider,
    double? cost,
    String? currency,
    DateTime? nextServiceDue,
    String? notes,
    Object? firmwareVersion = _undefined,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ServiceRecord(
      id: id ?? this.id,
      equipmentId: equipmentId ?? this.equipmentId,
      serviceCategory: serviceCategory ?? this.serviceCategory,
      serviceKindId: serviceKindId ?? this.serviceKindId,
      serviceDate: serviceDate ?? this.serviceDate,
      serviceTimeMinutes: identical(serviceTimeMinutes, _undefined)
          ? this.serviceTimeMinutes
          : serviceTimeMinutes as int?,
      provider: provider ?? this.provider,
      cost: cost ?? this.cost,
      currency: currency ?? this.currency,
      nextServiceDue: nextServiceDue ?? this.nextServiceDue,
      notes: notes ?? this.notes,
      firmwareVersion: identical(firmwareVersion, _undefined)
          ? this.firmwareVersion
          : firmwareVersion as String?,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Create a new service record with default values
  factory ServiceRecord.empty(String equipmentId) {
    final now = DateTime.now();
    return ServiceRecord(
      id: '',
      equipmentId: equipmentId,
      serviceCategory: ServiceCategory.annual,
      serviceDate: now,
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  List<Object?> get props => [
    id,
    equipmentId,
    serviceCategory,
    serviceKindId,
    serviceDate,
    serviceTimeMinutes,
    provider,
    cost,
    currency,
    nextServiceDue,
    notes,
    firmwareVersion,
    createdAt,
    updatedAt,
  ];
}

/// Marks a [ServiceRecord.copyWith] argument the caller left out, so
/// `firmwareVersion: null` can clear the version and `serviceTimeMinutes:
/// null` the time.
const Object _undefined = Object();
