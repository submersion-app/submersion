import 'package:equatable/equatable.dart';

class ManualPressureObservation extends Equatable {
  const ManualPressureObservation({
    required this.id,
    this.diverId,
    this.diveId,
    this.tankId,
    required this.pressureBar,
    required this.observedAt,
    this.boundary,
    this.cylinderLabel,
    this.cylinderRole,
    this.gasO2,
    this.gasHe,
    this.context = '',
    this.assignmentConfirmed = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String? diverId;
  final String? diveId;
  final String? tankId;
  final double pressureBar;
  final DateTime observedAt;
  final String? boundary;
  final String? cylinderLabel;
  final String? cylinderRole;
  final double? gasO2;
  final double? gasHe;
  final String context;
  final bool assignmentConfirmed;
  final DateTime createdAt;
  final DateTime updatedAt;

  @override
  List<Object?> get props => [
    id,
    diverId,
    diveId,
    tankId,
    pressureBar,
    observedAt,
    boundary,
    cylinderLabel,
    cylinderRole,
    gasO2,
    gasHe,
    context,
    assignmentConfirmed,
    createdAt,
    updatedAt,
  ];
}
