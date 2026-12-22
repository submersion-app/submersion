import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// One sample of the dive the time slider can stop at.
class TrimMoment {
  const TrimMoment({required this.timestamp, required this.depthM});

  final int timestamp;
  final double depthM;
}

/// Which of the try-out's sliders a [TrimTryoutSliders] shows.
enum TrimSliderGroup {
  /// Arms and knees: under the side view, whose pitch they change, so the
  /// diver moves in sight.
  pose,

  /// A back cylinder's height on its band: under the rear view.
  tank,

  /// Time through the dive: under both views, as it moves pitch and roll.
  time,
}

/// The try-out's sliders (issue #5028), each compact: its name and value
/// on one line over a short slider. Arms and knees pose the diver, cylinder
/// height slides a back cylinder on its band, and time moves through the
/// dive. The side group sets its sliders in a row, two to a row on a phone.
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final c = controller;
    final pose = c.pose;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    Widget cell({
      required Key key,
      required String label,
      required String value,
      required double current,
      required double max,
      required ValueChanged<double> onChanged,
      double min = 0,
      int? divisions,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // The value at the end of the name's line, or under it when a long
        // name or translation leaves no room.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Spacing.s8,
          children: [
            Text(label, style: theme.textTheme.labelLarge),
            Text(value, style: small),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: _trackHeight,
            padding: EdgeInsets.zero,
            trackShape: const _ThumbInsetTrackShape(),
            thumbShape: const RoundSliderThumbShape(
              enabledThumbRadius: _thumbRadius,
            ),
            overlayShape: const RoundSliderOverlayShape(
              overlayRadius: _overlayRadius,
            ),
          ),
          child: SizedBox(
            height: _sliderHeight,
            child: Slider(
              key: key,
              value: current,
              min: min,
              max: max,
              divisions: divisions,
              semanticFormatterCallback: (_) => value,
              onChanged: AppHaptics.of(context).slider(
                onChanged,
                min: min,
                max: max,
                stepped: divisions != null,
              ),
            ),
          ),
        ),
      ],
    );

    if (group == TrimSliderGroup.tank) {
      // Instructors move a back-mounted cylinder on its band before they
      // move lead (spec section 14 C).
      if (!c.hasBackTank) return const SizedBox.shrink();
      return cell(
        key: tankKey,
        label: l10n.trim_tryout_tankHeight,
        value: _tank(l10n, c.tankShiftM),
        current: c.tankShiftM,
        min: -kTrimTankShiftMaxM,
        max: kTrimTankShiftMaxM,
        // One centimetre a step.
        divisions: (kTrimTankShiftMaxM * 200).round(),
        onChanged: c.setTankShift,
      );
    }

    if (group == TrimSliderGroup.time) {
      if (moments.length < 2) return const SizedBox.shrink();
      // The calculator opens at the rest anchor, the time its scene was
      // built for.
      final timeIndex = _nearestIndex(
        moments,
        c.timestamp ?? c.scene.timestamp,
      );
      return cell(
        key: timeKey,
        label: l10n.trim_tryout_time,
        // The moment the calculator opens on is the safety-stop check.
        value: [
          l10n.trim_tryout_timeLabel(
            _clock(moments[timeIndex].timestamp),
            units.formatDepth(moments[timeIndex].depthM),
          ),
          if (c.timestamp == c.openingTimestamp) l10n.trim_stage_atStop,
        ].join(' \u00B7 '),
        current: timeIndex.toDouble(),
        max: (moments.length - 1).toDouble(),
        // No divisions: a long dive has thousands of samples, one tick
        // each; the value snaps to the nearest sample instead.
        onChanged: (v) {
          final t = moments[v.round()].timestamp;
          if (t != c.timestamp) c.setTimestamp(t);
        },
      );
    }

    final cells = [
      cell(
        key: armsKey,
        label: l10n.trim_tryout_arms,
        value: _arms(l10n, pose.armReach),
        current: pose.armReach,
        max: 1,
        // The pose now, not the build's: a second slider moved before the
        // rebuild must not undo the first.
        onChanged: (v) => c.setPose(c.pose.copyWith(armReach: v)),
      ),
      cell(
        key: kneesKey,
        label: l10n.trim_tryout_knees,
        value: _knees(l10n, pose.kneeBendDeg),
        current: pose.kneeBendDeg,
        max: 90,
        onChanged: (v) => c.setPose(c.pose.copyWith(kneeBendDeg: v)),
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        const perRow = 2;
        final cellWidth = (width - (perRow - 1) * Spacing.s16) / perRow;
        // Aligned at the foot, so the sliders in a row stay level when one
        // value takes a second line.
        return Wrap(
          spacing: Spacing.s16,
          runSpacing: Spacing.s8,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            for (final c in cells) SizedBox(width: cellWidth, child: c),
          ],
        );
      },
    );
  }

  /// The compact slider: a thin track and a small thumb in a short row, so
  /// four sliders take little more room than two did.
  static const double _sliderHeight = 28;
  static const double _trackHeight = 3;
  static const double _thumbRadius = 7;
  static const double _overlayRadius = 14;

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

/// The default rounded track, its ends drawn in by the thumb's radius.
///
/// With [SliderThemeData.padding] set, the track runs the slider's full
/// width, so a thumb at either end is centred on the slider's edge and half
/// of it lies outside, where no press reaches it. Knees opens at its 90
/// degree end, so the right half of its thumb could not be grabbed (issue
/// #5329). Drawn in, every thumb stays inside its slider.
class _ThumbInsetTrackShape extends RoundedRectSliderTrackShape {
  const _ThumbInsetTrackShape();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final rect = super.getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final inset =
        sliderTheme.thumbShape!.getPreferredSize(isEnabled, isDiscrete).width /
        2;
    final left = rect.left + inset;
    final right = rect.right - inset;
    // A slider narrower than one thumb keeps its ends in order, as the
    // base shape does.
    return Rect.fromLTRB(
      math.min(left, right),
      rect.top,
      math.max(left, right),
      rect.bottom,
    );
  }
}
