import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/enums.dart';

/// A diver's correction to one field of a catalogue record (issue #5301),
/// as the issue form in the catalogue repository asks for it.
class CatalogueCorrection extends Equatable {
  const CatalogueCorrection({
    required this.recordId,
    required this.maker,
    required this.model,
    required this.type,
    required this.fieldLabel,
    required this.fieldKey,
    required this.current,
    required this.suggested,
    this.source,
    this.note,
    this.catalogueDate,
  });

  final String recordId;
  final String maker;
  final String model;
  final EquipmentType type;

  /// The field's English label, for the curators ("Lumens").
  final String fieldLabel;

  /// The field's stable key: `model`, `manufacturer`, `equipmentType`, an
  /// attribute key, `links.<kind>` or `other`.
  final String fieldKey;

  /// The record's value as the app showed it, with its unit; "Not listed"
  /// when the record has none.
  final String current;

  /// What the diver typed, with the unit the dialog showed.
  final String suggested;
  final String? source;
  final String? note;

  /// The date of the catalogue copy the diver saw.
  final DateTime? catalogueDate;

  CatalogueCorrection copyWith({
    String? recordId,
    String? maker,
    String? model,
    EquipmentType? type,
    String? fieldLabel,
    String? fieldKey,
    String? current,
    String? suggested,
    String? source,
    String? note,
    DateTime? catalogueDate,
  }) => CatalogueCorrection(
    recordId: recordId ?? this.recordId,
    maker: maker ?? this.maker,
    model: model ?? this.model,
    type: type ?? this.type,
    fieldLabel: fieldLabel ?? this.fieldLabel,
    fieldKey: fieldKey ?? this.fieldKey,
    current: current ?? this.current,
    suggested: suggested ?? this.suggested,
    source: source ?? this.source,
    note: note ?? this.note,
    catalogueDate: catalogueDate ?? this.catalogueDate,
  );

  @override
  List<Object?> get props => [
    recordId,
    maker,
    model,
    type,
    fieldLabel,
    fieldKey,
    current,
    suggested,
    source,
    note,
    catalogueDate,
  ];
}

/// A model the catalogue lacks, suggested by a diver (issue #5301).
class CatalogueNewModel extends Equatable {
  const CatalogueNewModel({
    required this.maker,
    required this.model,
    required this.type,
    this.specLines = const [],
    this.source,
    this.note,
  });

  final String maker;
  final String model;
  final EquipmentType type;

  /// One "Label: value unit" line per spec the diver chose to include.
  final List<String> specLines;
  final String? source;
  final String? note;

  CatalogueNewModel copyWith({
    String? maker,
    String? model,
    EquipmentType? type,
    List<String>? specLines,
    String? source,
    String? note,
  }) => CatalogueNewModel(
    maker: maker ?? this.maker,
    model: model ?? this.model,
    type: type ?? this.type,
    specLines: specLines ?? this.specLines,
    source: source ?? this.source,
    note: note ?? this.note,
  );

  @override
  List<Object?> get props => [maker, model, type, specLines, source, note];
}
