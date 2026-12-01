import 'package:flutter/material.dart';

import 'package:submersion/core/utils/unit_formatter.dart';

import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One of the trim gauges (issue #5028), under the view it describes:
/// [TrimGauge.pitch] under the side view, from head-heavy to feet-heavy;
/// [TrimGauge.roll] under the rear view, from left to right. Each gives its
/// reading above a bar from the centre.
class TrimGauge extends StatelessWidget {
  const TrimGauge.pitch({super.key, required this.result, this.units})
    : _roll = false;
  const TrimGauge.roll({super.key, required this.result, this.units})
    : _roll = true;

  final TrimResult result;

  /// With it, the reading ends in the turning force itself, in kg m or lb
  /// ft (issue #5249): how hard the rig pulls, not only which way.
  final UnitFormatter? units;
  final bool _roll;

  /// The pull, in kg m, at which the pitch bar reaches its end.
  static const double fullScaleKgM = kSlightBandKgM * 1.5;

  /// Roll's full scale, from its own tighter bands.
  static const double rollFullScaleKgM = kRollSlightBandKgM * 1.5;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text.rich(
          TextSpan(
            text: _roll ? result.roll.reading(l10n) : result.pitch.label(l10n),
            style: theme.textTheme.titleSmall,
            children: [
              if (units case final u?)
                TextSpan(
                  text:
                      '  ${formatTrimMoment(u, _roll ? result.rollKgM : result.pitchKgM)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: Spacing.s4),
        if (_roll)
          _Gauge(
            label: l10n.trim_gauge_roll,
            value: result.rollKgM,
            fullScale: rollFullScaleKgM,
            start: l10n.trim_gauge_left,
            end: l10n.trim_gauge_right,
            color: theme.colorScheme.tertiary,
          )
        else
          _Gauge(
            label: l10n.trim_gauge_pitch,
            value: result.pitchKgM,
            fullScale: fullScaleKgM,
            start: l10n.trim_gauge_headHeavy,
            end: l10n.trim_gauge_feetHeavy,
            color: theme.colorScheme.primary,
          ),
      ],
    );
  }
}

class _Gauge extends StatelessWidget {
  const _Gauge({
    required this.label,
    required this.value,
    required this.fullScale,
    required this.start,
    required this.end,
    required this.color,
  });

  final String label;
  final double value;

  /// The pull, in kg m, at which the bar reaches its end.
  final double fullScale;
  final String start;
  final String end;
  final Color color;

  /// The gauge's name column: one width for both gauges, so their bars line
  /// up when the pitch and roll gauges sit one above the other.
  static const double _labelWidth = 56;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final fraction = (value / fullScale).clamp(-1.0, 1.0);
    // Head to feet and left to right are physical directions, drawn as the
    // figure faces: they never mirror in a right-to-left language.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _labelWidth,
            child: Text(label, style: small),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 8,
                  child: CustomPaint(
                    painter: _GaugePainter(
                      fraction: fraction,
                      color: color,
                      track: theme.colorScheme.surfaceContainerHighest,
                      centre: theme.colorScheme.outline,
                    ),
                  ),
                ),
                const SizedBox(height: Spacing.s2),
                Row(
                  children: [
                    Expanded(child: Text(start, style: small)),
                    Expanded(
                      child: Text(end, style: small, textAlign: TextAlign.end),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  _GaugePainter({
    required this.fraction,
    required this.color,
    required this.track,
    required this.centre,
  });

  final double fraction;
  final Color color;
  final Color track;
  final Color centre;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.width / 2;
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, r),
      Paint()..color = track,
    );
    final reach = mid * fraction;
    final bar = Rect.fromLTRB(
      reach < 0 ? mid + reach : mid,
      0,
      reach < 0 ? mid : mid + reach,
      size.height,
    );
    canvas.drawRRect(RRect.fromRectAndRadius(bar, r), Paint()..color = color);
    canvas.drawRect(
      Rect.fromLTWH(mid - 0.5, -2, 1, size.height + 4),
      Paint()..color = centre,
    );
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.fraction != fraction ||
      old.color != color ||
      old.track != track ||
      old.centre != centre;
}
