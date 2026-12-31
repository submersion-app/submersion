import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// The paper of the passport: the theme's card colour and corner, printed
/// with fine wavy lines, under the [cover] band.
class PassportSurface extends StatelessWidget {
  static const paperKey = ValueKey('passport-paper');

  final Widget child;

  const PassportSurface({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final themed = theme.cardTheme.shape;
    final radius = themed is RoundedRectangleBorder
        ? themed.borderRadius
        : BorderRadius.circular(Radii.r12);
    return Material(
      key: paperKey,
      color: theme.colorScheme.surfaceContainerLow,
      elevation: theme.cardTheme.elevation ?? 1,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PassportCover(),
          CustomPaint(
            painter: _WavesPainter(
              theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
            ),
            child: child,
          ),
        ],
      ),
    );
  }
}

/// The band across the top, in the theme's primary colour: the app's logo
/// and the document's name. It reads the same in every language, as a
/// passport's cover does.
class PassportCover extends StatelessWidget {
  static const bandKey = ValueKey('passport-cover');

  const PassportCover({super.key});

  static const double _logoSize = 48;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ColoredBox(
      key: bandKey,
      color: colors.primary,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Spacing.s20,
          vertical: Spacing.s16,
        ),
        child: Row(
          spacing: Spacing.s16,
          children: [
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Radii.r12),
                child: Image.asset(
                  'assets/icon/icon.png',
                  width: _logoSize,
                  height: _logoSize,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'DIVER PASSPORT',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colors.onPrimary,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2,
                    ),
                  ),
                  Text(
                    'SUBMERSION',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onPrimary,
                      letterSpacing: 4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The security-print look: evenly spaced shallow waves.
class _WavesPainter extends CustomPainter {
  final Color color;

  const _WavesPainter(this.color);

  static const double _rowStep = 14;
  static const double _waveLength = 80;
  static const double _amplitude = 6;

  @override
  void paint(Canvas canvas, Size size) {
    final wave = Path()..moveTo(0, 0);
    final count = math.max(1, (size.width / _waveLength).ceil());
    for (var i = 0; i < count; i++) {
      wave
        ..relativeQuadraticBezierTo(
          _waveLength / 4,
          -_amplitude,
          _waveLength / 2,
          0,
        )
        ..relativeQuadraticBezierTo(
          _waveLength / 4,
          _amplitude,
          _waveLength / 2,
          0,
        );
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var y = _rowStep; y < size.height; y += _rowStep) {
      canvas.drawPath(wave.shift(Offset(0, y)), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WavesPainter oldDelegate) => oldDelegate.color != color;
}
