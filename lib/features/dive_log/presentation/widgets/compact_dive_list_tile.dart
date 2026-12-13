import 'package:flutter/material.dart';

import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label_resolver.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_tile.dart';

/// One dive in compact mode: [DiveListTile] drawn as a two-line row, with the
/// slot fields of the compact card config (issue #5542).
///
/// Line 1: dive number | title slot and badges | date slot
/// Line 2: location | stat1 | stat2 | type and mode badges
class CompactDiveListTile extends StatelessWidget {
  const CompactDiveListTile({
    super.key,
    required this.diveId,
    required this.diveNumber,
    this.isPlanned = false,
    required this.dateTime,
    this.siteName,
    this.siteCountry,
    this.siteCountryCode,
    this.maxDepth,
    this.duration,
    this.onTap,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.isHighlighted = false,
    this.onDoubleTap,
    this.colorValue,
    this.minValueInList,
    this.maxValueInList,
    this.gradientStartColor,
    this.gradientEndColor,
    this.showDivider = true,
    this.summary,
    this.fullDive,
    this.titleField = DiveField.siteName,
    this.dateField = DiveField.dateTime,
    this.stat1Field = DiveField.maxDepth,
    this.stat2Field = DiveField.runtime,
    this.diveTypeLabelResolver,
    this.diveTypeShortLabelResolver,
    this.diveTypeListVisibilityPredicate,
    this.diveTypeIdOrder,
  });

  final String diveId;
  final int diveNumber;
  final bool isPlanned;
  final DateTime dateTime;
  final String? siteName;
  final String? siteCountry;
  final String? siteCountryCode;
  final double? maxDepth;
  final Duration? duration;
  final VoidCallback? onTap;
  final bool isSelectionMode;
  final bool isChecked;
  final bool isHighlighted;
  final VoidCallback? onDoubleTap;
  final double? colorValue;
  final double? minValueInList;
  final double? maxValueInList;
  final Color? gradientStartColor;
  final Color? gradientEndColor;
  final bool showDivider;
  final DiveSummary? summary;
  final Dive? fullDive;
  final DiveField titleField;
  final DiveField dateField;
  final DiveField stat1Field;
  final DiveField stat2Field;
  final DiveTypeLabelResolver? diveTypeLabelResolver;
  final DiveTypeLabelResolver? diveTypeShortLabelResolver;
  final DiveTypeListVisibilityPredicate? diveTypeListVisibilityPredicate;
  final DiveTypeIdOrder? diveTypeIdOrder;

  @override
  Widget build(BuildContext context) {
    return DiveListTile(
      mode: ListViewMode.compact,
      diveId: diveId,
      diveNumber: diveNumber,
      isPlanned: isPlanned,
      dateTime: dateTime,
      siteName: siteName,
      siteCountry: siteCountry,
      siteCountryCode: siteCountryCode,
      maxDepth: maxDepth,
      duration: duration,
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      isSelectionMode: isSelectionMode,
      isChecked: isChecked,
      isHighlighted: isHighlighted,
      colorValue: colorValue,
      minValueInList: minValueInList,
      maxValueInList: maxValueInList,
      gradientStartColor: gradientStartColor,
      gradientEndColor: gradientEndColor,
      showDivider: showDivider,
      summary: summary,
      fullDive: fullDive,
      titleField: titleField,
      dateField: dateField,
      stat1Field: stat1Field,
      stat2Field: stat2Field,
      diveTypeLabelResolver: diveTypeLabelResolver,
      diveTypeShortLabelResolver: diveTypeShortLabelResolver,
      diveTypeListVisibilityPredicate: diveTypeListVisibilityPredicate,
      diveTypeIdOrder: diveTypeIdOrder,
    );
  }
}
