import 'dart:math';

import 'package:flutter/material.dart';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/utils/switch_depth_format.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/utils/hours_minutes.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The words for a plan deeper than every bailout gas it carries (#3961). The
/// depth rounds up and the MOD down, so the two can never read as equal.
String bailoutGasGapMessage(
  AppLocalizations l10n,
  UnitFormatter units, {
  required double depthMeters,
  required double deepestModMeters,
}) => l10n.plannerCanvas_issue_noEligibleBailoutGas(
  units.formatDepthCeil(depthMeters, decimals: 0),
  units.formatDepthFloor(deepestModMeters, decimals: 0),
);

/// Localized, unit-aware message for a plan issue. Reuses the existing
/// `divePlanner_warning_*` strings where a type overlaps, so only genuinely
/// new issue types need new keys.
String planIssueMessage(
  BuildContext context,
  PlanIssue issue,
  UnitFormatter units,
) => planIssueText(context.l10n, issue, units);

/// [planIssueMessage] in [l10n], for text built away from a widget, such as
/// the slate PDF (issue #5534).
String planIssueText(
  AppLocalizations l10n,
  PlanIssue issue,
  UnitFormatter units,
) {
  switch (issue.type) {
    case PlanIssueType.ppO2High:
      return l10n.divePlanner_warning_ppO2High(
        issue.value?.toStringAsFixed(2) ?? '--',
      );
    case PlanIssueType.ppO2Critical:
      return l10n.divePlanner_warning_ppO2Critical(
        issue.value?.toStringAsFixed(2) ?? '--',
      );
    case PlanIssueType.hypoxicGas:
      return l10n.plannerCanvas_issue_hypoxic(
        units.formatDepth(issue.atDepth ?? 0, decimals: 0),
        issue.value?.toStringAsFixed(2) ?? '--',
      );
    case PlanIssueType.endExceeded:
      // The engine compares unrounded values, so plain rounding could print
      // "30m exceeds the 30m limit" for an END of 30.05 m. Round the END up
      // and the limit down; the epsilon stops float noise (32.0000001) from
      // bumping a whole value. The engine only raises this issue when the END
      // is above the limit, so an END within the epsilon of it is still shown
      // one unit higher rather than equal.
      const epsilon = 1e-6;
      final limit = (units.convertDepth(issue.threshold ?? 0) + epsilon)
          .floor();
      final end = max(
        (units.convertDepth(issue.value ?? 0) - epsilon).ceil(),
        limit + 1,
      );
      return l10n.divePlanner_warning_endExceedsLimit(
        units.formatDepth(units.depthToMeters(end.toDouble()), decimals: 0),
        units.formatDepth(units.depthToMeters(limit.toDouble()), decimals: 0),
      );
    case PlanIssueType.gasDensityHigh:
      return l10n.plannerCanvas_issue_gasDensityHigh(
        issue.value?.toStringAsFixed(1) ?? '--',
      );
    case PlanIssueType.gasDensityCritical:
      return l10n.plannerCanvas_issue_gasDensityCritical(
        issue.value?.toStringAsFixed(1) ?? '--',
      );
    case PlanIssueType.cnsWarning:
      return l10n.divePlanner_warning_cnsWarning(
        issue.value?.toStringAsFixed(0) ?? '--',
      );
    case PlanIssueType.cnsCritical:
      return l10n.divePlanner_warning_cnsCritical;
    case PlanIssueType.otuHigh:
      return l10n.divePlanner_warning_otuWarning;
    case PlanIssueType.esotHigh:
      return l10n.plannerCanvas_issue_esotHigh(
        issue.value?.toStringAsFixed(0) ?? '--',
        issue.threshold?.toStringAsFixed(0) ?? '--',
      );
    case PlanIssueType.esotRun:
      return issue.severity == PlanIssueSeverity.info
          ? l10n.o2Toxicity_esotDaysBeyond
          : l10n.plannerCanvas_issue_esotRunDays(
              issue.threshold?.toStringAsFixed(0) ?? '--',
            );
    case PlanIssueType.gasReserveViolation:
      return l10n.divePlanner_warning_gasLow(
        units.formatPressure(issue.threshold ?? 0),
      );
    case PlanIssueType.gasOut:
      return l10n.divePlanner_warning_gasOut;
    case PlanIssueType.bailoutReserveViolation:
      return l10n.plannerCanvas_issue_bailoutReserve(
        units.formatPressure(issue.threshold ?? 0),
      );
    case PlanIssueType.bailoutGasOut:
      return l10n.plannerCanvas_issue_bailoutGasOut;
    case PlanIssueType.ndlExceededNoDecoGas:
      return l10n.plannerCanvas_issue_noDecoGas;
    case PlanIssueType.noBailoutCarried:
      return l10n.plannerCanvas_issue_noBailout;
    case PlanIssueType.noEligibleBailoutGas:
      return bailoutGasGapMessage(
        l10n,
        units,
        depthMeters: issue.value ?? 0,
        deepestModMeters: issue.threshold ?? 0,
      );
    case PlanIssueType.bailoutGasHypoxic:
      return l10n.plannerCanvas_issue_bailoutHypoxic(
        units.formatDepth(issue.atDepth ?? 0, decimals: 0),
        issue.value?.toStringAsFixed(2) ?? '--',
      );
    case PlanIssueType.scrFlowTooLow:
      // At a loop flow's precision: at an RMV's, 4.0 and 4.06 L/min both
      // read 0.14 cuft/min and the warning would contradict itself.
      String flow(double? lpm) => lpm == null
          ? '--'
          : units.formatRmv(lpm, decimals: units.loopFlowDecimals);
      return l10n.plannerCanvas_issue_scrFlowTooLow(
        flow(issue.value),
        issue.gasMix?.localizedName(l10n) ?? '--',
        flow(issue.threshold),
      );
    case PlanIssueType.minGasViolation:
      return l10n.plannerCanvas_issue_minGas(
        units.formatPressure(issue.value ?? 0),
        units.formatPressure(issue.threshold ?? 0),
      );
    case PlanIssueType.minGasAscentViolation:
      return l10n.plannerCanvas_issue_minGasAscent(
        units.formatPressure(issue.value ?? 0),
        units.formatPressure(issue.threshold ?? 0),
      );
    case PlanIssueType.noUsableGas:
      return l10n.plannerCanvas_issue_noUsableGas(
        units.formatPressure(issue.value ?? 0),
        units.formatPressure(issue.threshold ?? 0),
      );
    case PlanIssueType.diluentModExceeded:
      return l10n.plannerCanvas_issue_diluentModExceeded(
        units.formatDepth(issue.atDepth ?? 0, decimals: 0),
        issue.value?.toStringAsFixed(2) ?? '--',
      );
    case PlanIssueType.icdRuleOfFifths:
      final from = issue.fromGasMix?.name ?? '--';
      final to = issue.gasMix?.name ?? '--';
      final severity = (issue.value ?? 0) > (issue.threshold ?? 0)
          ? l10n.plannerCanvas_issue_icdViolation
          : l10n.plannerCanvas_issue_icdCaution;
      final message = l10n.plannerCanvas_issue_icdRuleOfFifths(
        severity,
        from,
        to,
        units.formatDepth(issue.atDepth ?? 0, decimals: 1),
        (issue.atRuntime ?? 0).toString(),
        '+${(issue.value ?? 0).toStringAsFixed(1)}%',
        '−${(issue.icdHeliumDecreasePercent ?? 0).toStringAsFixed(1)}%',
      );
      return issue.isBailout
          ? '${l10n.plannerCanvas_bailout_title}: $message'
          : message;
    case PlanIssueType.setpointStageUnreachable:
      final setpoint = issue.value ?? 0;
      final bound = issue.threshold ?? 0;
      final depth = formatSwitchDepth(units, issue.atDepth ?? 0);
      return setpoint > bound
          ? l10n.plannerCanvas_issue_setpointStageAboveReach(
              setpoint.toStringAsFixed(2),
              depth,
              bound.toStringAsFixed(2),
            )
          : l10n.plannerCanvas_issue_setpointStageBelowDiluent(
              setpoint.toStringAsFixed(2),
              depth,
              bound.toStringAsFixed(2),
            );
    case PlanIssueType.shortSurfaceInterval:
      return l10n.plannerSeries_issue_shortInterval(
        formatHoursMinutes(Duration(minutes: (issue.value ?? 0).round())),
      );
    case PlanIssueType.startsBeforePreviousEnds:
      return l10n.plannerSeries_issue_startsBefore(
        formatHoursMinutes(Duration(minutes: (issue.value ?? 0).ceil())),
      );
    case PlanIssueType.startsOwingDeco:
      return l10n.plannerSeries_issue_owingDeco;
    case PlanIssueType.reverseProfile:
      return l10n.plannerSeries_issue_reverseProfile(
        units.formatDepth(issue.value ?? 0, decimals: 0),
        units.formatDepth(issue.threshold ?? 0, decimals: 0),
      );
    case PlanIssueType.ceilingViolated:
      return l10n.plannerCanvas_issue_ceilingViolated(
        units.formatDepth(issue.value ?? 0, decimals: 1),
      );
    case PlanIssueType.overheadShortfall:
      final have = units.formatVolume(issue.value ?? 0);
      final need = units.formatVolume(issue.threshold ?? 0);
      final minute = ((issue.atRuntime ?? 0) / 60).floor().toString();
      // On a team, the pair that falls short (issue #5534).
      if (issue.people case [final donor, final receiver]) {
        // Named as the result card names the team: "You", a buddy's name,
        // or "Diver n" for a buddy without one.
        String named(PlanIssuePerson person) => person.isPlanDiver
            ? l10n.plannerOverhead_team_you
            : person.name.isEmpty
            ? l10n.plannerOverhead_team_defaultName(person.number)
            : person.name;
        return l10n.plannerOverhead_issue_shortfallPair(
          have,
          need,
          minute,
          named(donor),
          named(receiver),
        );
      }
      return l10n.plannerOverhead_issue_shortfall(have, need, minute);
    case PlanIssueType.overheadPastTurn:
      return l10n.plannerOverhead_issue_pastTurn(
        (issue.threshold ?? 0).floor().toString(),
        (issue.value ?? 0).ceil().toString(),
      );
    case PlanIssueType.overheadBlockedByCurrent:
      return l10n.plannerOverhead_issue_blocked;
    case PlanIssueType.overheadAscentNotCovered:
      return l10n.plannerOverhead_issue_ascent(
        units.formatVolume(issue.value ?? 0),
        units.formatVolume(issue.threshold ?? 0),
      );
  }
}

/// Icon for a plan-issue severity, as the warnings list shows it.
IconData planIssueIcon(PlanIssueSeverity severity) {
  switch (severity) {
    case PlanIssueSeverity.critical:
      return Icons.error;
    case PlanIssueSeverity.alert:
      return Icons.warning;
    case PlanIssueSeverity.warning:
      return Icons.warning_amber;
    case PlanIssueSeverity.info:
      return Icons.info_outline;
  }
}
