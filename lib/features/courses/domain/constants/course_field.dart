import 'package:flutter/material.dart';

import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/constants/entity_field.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/core/text/markdown/notes_plain_text.dart';

/// Enumeration of every displayable field for the course table view.
enum CourseField implements EntityField {
  courseName,
  agency,
  startDate,
  completionDate,
  durationDays,
  instructorName,
  instructorNumber,
  location,
  cost,
  isCompleted,
  notes;

  @override
  String get name => toString().split('.').last;

  @override
  String get displayName => switch (this) {
    CourseField.courseName => 'Name',
    CourseField.agency => 'Agency',
    CourseField.startDate => 'Start Date',
    CourseField.completionDate => 'Completion Date',
    CourseField.durationDays => 'Duration',
    CourseField.instructorName => 'Instructor Name',
    CourseField.instructorNumber => 'Instructor Number',
    CourseField.location => 'Location',
    CourseField.cost => 'Cost',
    CourseField.isCompleted => 'Completed',
    CourseField.notes => 'Notes',
  };

  @override
  String get shortLabel => switch (this) {
    CourseField.courseName => 'Name',
    CourseField.agency => 'Agency',
    CourseField.startDate => 'Started',
    CourseField.completionDate => 'Completed',
    CourseField.durationDays => 'Duration',
    CourseField.instructorName => 'Instructor',
    CourseField.instructorNumber => 'Instr. #',
    CourseField.location => 'Location',
    CourseField.cost => 'Cost',
    CourseField.isCompleted => 'Done',
    CourseField.notes => 'Notes',
  };

  @override
  String localizedDisplayName(AppLocalizations l10n) => switch (this) {
    CourseField.courseName => l10n.enum_courseField_courseName,
    CourseField.agency => l10n.enum_courseField_agency,
    CourseField.startDate => l10n.enum_courseField_startDate,
    CourseField.completionDate => l10n.enum_courseField_completionDate,
    CourseField.durationDays => l10n.enum_courseField_durationDays,
    CourseField.instructorName => l10n.enum_courseField_instructorName,
    CourseField.instructorNumber => l10n.enum_courseField_instructorNumber,
    CourseField.location => l10n.enum_courseField_location,
    CourseField.cost => l10n.enum_courseField_cost,
    CourseField.isCompleted => l10n.enum_courseField_isCompleted,
    CourseField.notes => l10n.enum_courseField_notes,
  };

  @override
  String localizedShortLabel(AppLocalizations l10n) => switch (this) {
    CourseField.courseName => l10n.enum_courseField_courseName_short,
    CourseField.agency => l10n.enum_courseField_agency_short,
    CourseField.startDate => l10n.enum_courseField_startDate_short,
    CourseField.completionDate => l10n.enum_courseField_completionDate_short,
    CourseField.durationDays => l10n.enum_courseField_durationDays_short,
    CourseField.instructorName => l10n.enum_courseField_instructorName_short,
    CourseField.instructorNumber =>
      l10n.enum_courseField_instructorNumber_short,
    CourseField.location => l10n.enum_courseField_location_short,
    CourseField.cost => l10n.enum_courseField_cost_short,
    CourseField.isCompleted => l10n.enum_courseField_isCompleted_short,
    CourseField.notes => l10n.enum_courseField_notes_short,
  };

  @override
  IconData? get icon => switch (this) {
    CourseField.courseName => Icons.school,
    CourseField.agency => Icons.business,
    CourseField.startDate => Icons.play_arrow,
    CourseField.completionDate => Icons.flag,
    CourseField.durationDays => Icons.timer,
    CourseField.instructorName => Icons.person,
    CourseField.instructorNumber => Icons.badge,
    CourseField.location => Icons.place,
    CourseField.cost => Icons.payments_outlined,
    CourseField.isCompleted => Icons.check_circle_outline,
    CourseField.notes => Icons.notes,
  };

  @override
  double get defaultWidth => switch (this) {
    CourseField.courseName => 150,
    CourseField.agency => 100,
    CourseField.startDate => 100,
    CourseField.completionDate => 100,
    CourseField.durationDays => 80,
    CourseField.instructorName => 120,
    CourseField.instructorNumber => 110,
    CourseField.location => 120,
    CourseField.cost => 90,
    CourseField.isCompleted => 80,
    CourseField.notes => 150,
  };

  @override
  double get minWidth => switch (this) {
    CourseField.courseName => 80,
    CourseField.agency => 60,
    CourseField.startDate => 70,
    CourseField.completionDate => 70,
    CourseField.durationDays => 60,
    CourseField.instructorName => 80,
    CourseField.instructorNumber => 70,
    CourseField.location => 70,
    CourseField.cost => 60,
    CourseField.isCompleted => 50,
    CourseField.notes => 60,
  };

  @override
  bool get sortable => switch (this) {
    CourseField.courseName => true,
    CourseField.agency => true,
    CourseField.startDate => true,
    CourseField.completionDate => true,
    CourseField.durationDays => true,
    CourseField.instructorName => true,
    CourseField.instructorNumber => false,
    CourseField.location => true,
    CourseField.cost => true,
    CourseField.isCompleted => true,
    CourseField.notes => false,
  };

  @override
  String get categoryName => switch (this) {
    CourseField.courseName => 'core',
    CourseField.agency => 'core',
    CourseField.location => 'core',
    CourseField.cost => 'core',
    CourseField.isCompleted => 'core',
    CourseField.startDate => 'dates',
    CourseField.completionDate => 'dates',
    CourseField.durationDays => 'dates',
    CourseField.instructorName => 'instructor',
    CourseField.instructorNumber => 'instructor',
    CourseField.notes => 'other',
  };

  @override
  bool get isRightAligned => switch (this) {
    CourseField.durationDays || CourseField.cost => true,
    _ => false,
  };
}

/// Adapter bridging [Course] entities with [CourseField] for the generic
/// table infrastructure.
class CourseFieldAdapter extends EntityFieldAdapter<Course, CourseField> {
  static final CourseFieldAdapter instance = CourseFieldAdapter._();
  CourseFieldAdapter._({CertificationCatalog? catalog})
    : _catalog = catalog ?? CertificationCatalog.builtInOnly;

  /// An adapter that names custom agencies and levels from [catalog]
  /// (issue #690). The shared [instance] knows built-ins only.
  factory CourseFieldAdapter.withCatalog(CertificationCatalog catalog) =>
      CourseFieldAdapter._(catalog: catalog);

  final CertificationCatalog _catalog;

  static const List<CourseField> _allFields = CourseField.values;

  static final Map<String, List<CourseField>> _fieldsByCategory = () {
    final map = <String, List<CourseField>>{};
    for (final f in _allFields) {
      map.putIfAbsent(f.categoryName, () => []).add(f);
    }
    return map;
  }();

  @override
  List<CourseField> get allFields => _allFields;

  @override
  Map<String, List<CourseField>> get fieldsByCategory => _fieldsByCategory;

  @override
  dynamic extractValue(CourseField field, Course entity) {
    return switch (field) {
      CourseField.courseName => entity.name,
      CourseField.agency => entity.agency,
      CourseField.startDate => entity.startDate,
      CourseField.completionDate => entity.completionDate,
      CourseField.durationDays => entity.durationDays,
      // Every instructor, in order (issue #5728); sorting reads the first.
      CourseField.instructorName => _joined([
        for (final e in entity.instructors) e.name,
      ]),
      CourseField.instructorNumber => _joined([
        for (final e in entity.instructors) e.number,
      ]),
      CourseField.location => entity.location,
      CourseField.cost => switch (entity.cost) {
        final cost? => MoneyAmount(cost, entity.costCurrency ?? ''),
        null => null,
      },
      CourseField.isCompleted => entity.isCompleted,
      CourseField.notes => markdownToPlainText(entity.notes),
    };
  }

  @override
  String formatValue(CourseField field, dynamic value, UnitFormatter units) {
    if (value == null) return '--';
    return switch (field) {
      CourseField.agency => _catalog.agency(value as String).interchangeName,
      CourseField.startDate => units.formatDate(value as DateTime),
      CourseField.completionDate => units.formatDate(value as DateTime),
      CourseField.durationDays => '${value as int} days',
      CourseField.isCompleted => (value as bool) ? 'Yes' : 'No',
      CourseField.cost => _formatCost(value, units),
      _ => value is String ? (value.isEmpty ? '--' : value) : value.toString(),
    };
  }

  /// [value] as money: a cost with no currency is in the diver's default.
  String _formatCost(Object value, UnitFormatter units) => switch (value) {
    MoneyAmount(:final amount, :final currency) => formatMoney(
      amount,
      normalizeCurrencyCode(currency, fallback: units.settings.defaultCurrency),
    ),
    num() => formatMoney(value.toDouble(), units.settings.defaultCurrency),
    _ => '$value',
  };

  @override
  CourseField fieldFromName(String name) {
    return CourseField.values.firstWhere((e) => e.name == name);
  }
}

/// [values] that are written, joined with commas; null when none is.
String? _joined(List<String?> values) {
  final written = [
    for (final v in values)
      if (v != null && v.trim().isNotEmpty) v.trim(),
  ];
  return written.isEmpty ? null : written.join(', ');
}
