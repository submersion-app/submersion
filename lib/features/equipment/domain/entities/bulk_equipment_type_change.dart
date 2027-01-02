import 'package:equatable/equatable.dart';

import 'package:submersion/features/equipment/domain/entities/other_gear_retype.dart';

/// What giving many equipment items one type did (issue #6234).
class BulkEquipmentTypeChange extends Equatable {
  const BulkEquipmentTypeChange({
    required this.receipt,
    this.locked = 0,
    this.missing = 0,
  });

  /// The items that changed, which Undo puts back, and how many failed.
  final RetypeReceipt receipt;

  /// Items left alone because a dive computer or transmitter names them.
  final int locked;

  /// Items deleted since they were selected.
  final int missing;

  @override
  List<Object?> get props => [receipt, locked, missing];
}
