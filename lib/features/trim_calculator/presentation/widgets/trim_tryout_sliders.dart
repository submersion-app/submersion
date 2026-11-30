import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One sample of the dive the time slider can stop at.
class TrimMoment {
  const TrimMoment({required this.timestamp, required this.depthM});

  final int timestamp;
  final double depthM;
}

/// Which of the try-out's sliders a [TrimTryoutSliders] shows.
enum TrimSliderGroup {
  /// Arms and knees: under the side view, so the diver moves in sight.
  pose,

  /// Cylinder height and time: with the rest of Try a change.
  rig,
}

/// The try-out's sliders (issue #5028), one row each: name, slider and its
/// value now. Arms and knees pose the diver, cylinder height slides a back
/// cylinder on its band, and time moves through the dive.
class TrimTryoutSliders extends StatelessWidget {
  const TrimTryoutSliders({
    super.key,
    required this.controller,
    required this.moments,
    required this.units,
    required this.group,
  });

  final TrimTryoutController controller;
  final TrimSliderGroup group;
  final List<TrimMoment> moments;
  final UnitFormatter units;

  static const armsKey = ValueKey('trim-arms');
  static const kneesKey = ValueKey('trim-knees');
  static const timeKey = ValueKey('trim-time');
  static const tankKey = ValueKey('trim-tank-height');

  /// The value column's width: fixed, so the slider does not change length
  /// under the finger as its value's words change. Wide enough for "10 cm
  /// down" or "45:00, 30.0 m"; a longer translation wraps.
  static const double valueWidth = 104;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final c = controller;
    final pose = c.pose;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    TableRow row({
      required Key key,
      required String label,
      required String value,
      required double current,
      required double max,
      required ValueChanged<double> onChanged,
      double min = 0,
      int? divisions,
    }) => TableRow(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(end: Spacing.s8),
          child: Text(label, style: theme.textTheme.labelLarge),
        ),
        Slider(
          key: key,
          value: current,
          min: min,
          max: max,
          divisions: divisions,
          semanticFormatterCallback: (_) => value,
          onChanged: onChanged,
        ),
        Text(value, style: small, textAlign: TextAlign.end),
      ],
    );

    // The calculator opens at the rest anchor, the time its scene was built
    // for.
    final timeIndex = moments.isEmpty
        ? 0
        : _nearestIndex(moments, c.timestamp ?? c.scene.timestamp);
    return Table(
      columnWidths: const {
        0: IntrinsicColumnWidth(),
        1: FlexColumnWidth(),
        2: FixedColumnWidth(valueWidth),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        if (group == TrimSliderGroup.pose) ...[
          row(
            key: armsKey,
            label: l10n.trim_tryout_arms,
            value: _arms(l10n, pose.armReach),
            current: pose.armReach,
            max: 1,
            // The pose now, not the build's: a second slider moved before the
            // rebuild must not undo the first.
            onChanged: (v) => c.setPose(c.pose.copyWith(armReach: v)),
          ),
          row(
            key: kneesKey,
            label: l10n.trim_tryout_knees,
            value: _knees(l10n, pose.kneeBendDeg),
            current: pose.kneeBendDeg,
            max: 90,
            onChanged: (v) => c.setPose(c.pose.copyWith(kneeBendDeg: v)),
          ),
        ],
        if (group == TrimSliderGroup.rig) ...[
          // Instructors move a back-mounted cylinder on its band before they
          // move lead (spec section 14 C).
          if (c.hasBackTank)
            row(
              key: tankKey,
              label: l10n.trim_tryout_tankHeight,
              value: _tank(l10n, c.tankShiftM),
              current: c.tankShiftM,
              min: -kTrimTankShiftMaxM,
              max: kTrimTankShiftMaxM,
              // One centimetre a step.
              divisions: (kTrimTankShiftMaxM * 200).round(),
              onChanged: c.setTankShift,
            ),
          if (moments.length > 1)
            row(
              key: timeKey,
              label: l10n.trim_tryout_time,
              value: l10n.trim_tryout_timeLabel(
                _clock(moments[timeIndex].timestamp),
                units.formatDepth(moments[timeIndex].depthM),
              ),
              current: timeIndex.toDouble(),
              max: (moments.length - 1).toDouble(),
              // No divisions: a long dive has thousands of samples, one tick
              // each; the value snaps to the nearest sample instead.
              onChanged: (v) {
                final t = moments[v.round()].timestamp;
                if (t != c.timestamp) c.setTimestamp(t);
              },
            ),
        ],
      ],
    );
  }

  static String _arms(AppLocalizations l10n, double reach) {
    if (reach <= 0.005) return l10n.trim_tryout_armsSides;
    if (reach >= 0.995) return l10n.trim_tryout_armsAhead;
    return l10n.trim_tryout_armsForward('${(reach * 100).round()}');
  }

  static String _knees(AppLocalizations l10n, double deg) {
    if (deg < 0.5) return l10n.trim_tryout_kneesStraight;
    return l10n.trim_tryout_kneesValue('${deg.round()}');
  }

  /// How far the cylinder is slid, up the band (toward the head) or down
  /// it, in centimetres or, with feet for depth, inches.
  String _tank(AppLocalizations l10n, double m) {
    if (m.abs() < 0.0005) return l10n.trim_tryout_tankAsLogged;
    final distance = formatTrimDistance(units, m);
    return m < 0
        ? l10n.trim_tryout_tankShiftUp(distance)
        : l10n.trim_tryout_tankShiftDown(distance);
  }

  static int _nearestIndex(List<TrimMoment> moments, int timestamp) {
    var best = 0;
    for (var i = 1; i < moments.length; i++) {
      if ((moments[i].timestamp - timestamp).abs() <
          (moments[best].timestamp - timestamp).abs()) {
        best = i;
      }
    }
    return best;
  }

  static String _clock(int seconds) {
    final m = seconds ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
