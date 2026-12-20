import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/domain/services/gas_sharing_detector.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_highlight_range.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Colour of a gas sharing band, its edge lines and its tooltip bullet. A
/// share is an event of the dive and not a fault, so it takes the theme's
/// tertiary accent rather than a warning colour.
Color gasSharingColor(ColorScheme scheme) => scheme.tertiary;

/// The gas sharing findings among [findings], in the order given. The chart
/// receives only findings that are not dismissed and whose rule is on.
List<SafetyFinding> gasSharingFindings(List<SafetyFinding>? findings) => [
  for (final f in findings ?? const <SafetyFinding>[])
    if (f.ruleId == SafetyRuleId.gasSharing &&
        f.startTimestamp != null &&
        f.endTimestamp != null)
      f,
];

/// Whether the diver of [finding] supplied the gas, by the stored ratio of
/// their consumption in the period to their usual consumption. A finding
/// with no value reads as the donor, the side whose own cylinder was in use.
bool gasSharingIsDonor(SafetyFinding finding) =>
    (finding.value ?? double.infinity) >= GasSharingDetector.roleSplitRatio;

/// The gas sharing findings the chart draws its own band for: all but
/// [selectedFindingId], which the selection highlight already marks. Drawn
/// twice, the two tints and edge pairs stack into a dark block.
List<SafetyFinding> _drawnFindings(
  List<SafetyFinding>? findings,
  String? selectedFindingId,
) => [
  for (final f in gasSharingFindings(findings))
    if (f.id != selectedFindingId) f,
];

/// Bands for the periods of [findings] inside the visible window (issue
/// #5709), except the selected one ([selectedFindingId]). The fill is
/// stronger on a dark surface, where the same alpha reads weaker.
List<VerticalRangeAnnotation> gasSharingBands(
  List<SafetyFinding>? findings, {
  required ColorScheme scheme,
  required double visibleMinX,
  required double visibleMaxX,
  String? selectedFindingId,
}) {
  final color = gasSharingColor(scheme);
  final fill = color.withValues(
    alpha: scheme.brightness == Brightness.dark ? 0.22 : 0.14,
  );
  final bands = <VerticalRangeAnnotation>[];
  for (final finding in _drawnFindings(findings, selectedFindingId)) {
    final span = visibleHighlightSpan(
      ProfileHighlightRange(
        startTimestamp: finding.startTimestamp!,
        endTimestamp: finding.endTimestamp!,
        color: color,
      ),
      visibleMinX: visibleMinX,
      visibleMaxX: visibleMaxX,
    );
    if (span == null || span.x1 == span.x2) continue;
    bands.add(VerticalRangeAnnotation(x1: span.x1, x2: span.x2, color: fill));
  }
  return bands;
}

/// A line at the start and at the end of each period inside the visible
/// window, so the band has an edge that does not depend on its tint; none
/// for the selected one ([selectedFindingId]), whose highlight draws its
/// own. fl_chart asserts on lines outside the window, so those are left out.
List<VerticalLine> gasSharingEdgeLines(
  List<SafetyFinding>? findings, {
  required ColorScheme scheme,
  required double visibleMinX,
  required double visibleMaxX,
  String? selectedFindingId,
}) {
  final color = gasSharingColor(scheme);
  return [
    for (final finding in _drawnFindings(findings, selectedFindingId))
      for (final t in [finding.startTimestamp!, finding.endTimestamp!])
        if (t >= visibleMinX && t <= visibleMaxX)
          VerticalLine(x: t.toDouble(), color: color, strokeWidth: 1),
  ];
}

/// The cursor tooltip row for the period under [timestamp]: the rule's name,
/// then what the diver's own cylinder did. Empty outside every period.
List<({String label, String value, Color bulletColor})> gasSharingTooltip(
  List<SafetyFinding>? findings,
  int timestamp, {
  required AppLocalizations l10n,
  required ColorScheme scheme,
}) {
  for (final finding in gasSharingFindings(findings)) {
    if (timestamp < finding.startTimestamp! ||
        timestamp > finding.endTimestamp!) {
      continue;
    }
    final ratio = finding.value;
    return [
      (
        label: l10n.safetySettings_rule_gasSharing,
        value: !gasSharingIsDonor(finding)
            ? l10n.diveLog_tooltip_gasSharing_receiver
            : ratio == null
            ? '--'
            : l10n.diveLog_tooltip_gasSharing_donor(ratio.toStringAsFixed(1)),
        bulletColor: gasSharingColor(scheme),
      ),
    ];
  }
  return const [];
}
