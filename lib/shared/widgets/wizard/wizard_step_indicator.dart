import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// A reusable step indicator widget for multi-step wizards.
///
/// Displays a horizontal row of numbered dots connected by lines. Each dot
/// shows a step number for active/future steps and a checkmark for completed
/// steps. A label is rendered below each dot; when the labels do not fit side
/// by side, only the current step's label is shown.
class WizardStepIndicator extends StatelessWidget {
  const WizardStepIndicator({
    super.key,
    required this.labels,
    required this.currentStep,
  });

  /// The label to display below each step dot.
  final List<String> labels;

  /// The zero-based index of the currently active step.
  final int currentStep;

  static const double _dotSize = 32;
  static const double _padding = Spacing.s16;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.all(_padding),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final available = constraints.maxWidth;
          // On a narrow screen, or with long translated labels, the labels
          // side by side are wider than the row: then only the current step
          // is named, and every dot keeps its place (issue #5945).
          final compact =
              available.isFinite && _labelsWidth(context) > available;
          // At least a dot wide. Not clamp(): its range is invalid, and it
          // throws, once the row is narrower than a dot.
          final activeMax = available.isFinite
              ? math.max(_dotSize, available - (labels.length - 1) * _dotSize)
              : double.infinity;
          return Row(
            children: [
              for (int i = 0; i < labels.length; i++) ...[
                if (i > 0)
                  Expanded(
                    child: Container(
                      height: 2,
                      color: i <= currentStep
                          ? colorScheme.primary
                          : colorScheme.outlineVariant,
                    ),
                  ),
                _WizardStepDot(
                  step: i + 1,
                  label: labels[i],
                  isActive: i == currentStep,
                  isCompleted: i < currentStep,
                  showLabel: !compact || i == currentStep,
                  labelMaxWidth: activeMax,
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  /// The width the labels need side by side, each at least a dot wide.
  ///
  /// Measured as [Text] will draw them: [Text] turns every label bold under
  /// the Bold Text accessibility setting and picks fallback fonts by locale,
  /// and a narrower measure would choose the full row and then overflow it.
  double _labelsWidth(BuildContext context) {
    final base = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    final bold = MediaQuery.boldTextOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    var total = 0.0;
    for (int i = 0; i < labels.length; i++) {
      final drawn = base.merge(
        _WizardStepDot.labelStyle(isActive: i == currentStep),
      );
      final style = bold
          ? drawn.merge(const TextStyle(fontWeight: FontWeight.bold))
          : drawn;
      final painter = TextPainter(
        text: TextSpan(text: labels[i], style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        locale: locale,
        maxLines: 1,
      )..layout();
      total += painter.width > _dotSize ? painter.width : _dotSize;
      painter.dispose();
    }
    return total;
  }
}

class _WizardStepDot extends StatelessWidget {
  const _WizardStepDot({
    required this.step,
    required this.label,
    required this.isActive,
    required this.isCompleted,
    required this.showLabel,
    required this.labelMaxWidth,
  });

  final int step;
  final String label;
  final bool isActive;
  final bool isCompleted;

  /// False in a compact row: the label's line stays, empty, so the dots line
  /// up with the one that is named.
  final bool showLabel;
  final double labelMaxWidth;

  /// The label's style; the indicator measures with it too.
  static TextStyle labelStyle({required bool isActive}) => TextStyle(
    fontSize: 12,
    fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
  );

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isActive || isCompleted
                ? colorScheme.primary
                : colorScheme.surfaceContainerHighest,
            border: Border.all(
              color: isActive || isCompleted
                  ? colorScheme.primary
                  : colorScheme.outlineVariant,
              width: 2,
            ),
          ),
          child: Center(
            child: isCompleted
                ? Icon(Icons.check, size: 16, color: colorScheme.onPrimary)
                : Text(
                    step.toString(),
                    style: TextStyle(
                      color: isActive
                          ? colorScheme.onPrimary
                          : colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: Spacing.s4),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: labelMaxWidth),
          child: Text(
            showLabel ? label : ' ',
            // A screen reader still names a step whose label is not drawn.
            semanticsLabel: label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: labelStyle(isActive: isActive).copyWith(
              color: isActive
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
