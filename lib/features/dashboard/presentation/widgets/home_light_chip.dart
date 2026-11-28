import 'package:flutter/material.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_status_lights.dart';

/// The height every pill can be tapped across, in the header and in the
/// sheet of every light: the 44-point minimum, though the pill is drawn
/// smaller.
const double homeLightMinHitHeight = 44;

/// One status light drawn as a pill: tinted by its tone, with its icon and
/// label, and tappable for its action.
class HomeLightChip extends StatelessWidget {
  final HomeStatusLight light;

  /// A smaller pill for the header bar; the full size for lists and sheets.
  final bool dense;

  /// Drawn on Home's ocean band: quiet lights take a fixed pale teal so
  /// they read on the ocean in every theme; amber and red keep their own.
  final bool onOcean;

  /// Pale teal and deep teal, about 9:1, for quiet lights on the ocean.
  static const Color oceanFill = Color(0xFFE1F5EE);
  static const Color oceanInk = Color(0xFF085041);

  /// The dark ocean's deepest tone, ringing loud chips on the light ocean.
  static const Color oceanNavy = Color(0xFF0B2540);

  const HomeLightChip(
    this.light, {
    this.dense = false,
    this.onOcean = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = StatusColors.of(context);
    final StatusSwatch? swatch = switch (light.tone) {
      HomeLightTone.alert => status.alert,
      HomeLightTone.warn => status.warn,
      HomeLightTone.ok => status.ok,
      HomeLightTone.neutral => null,
    };
    final quiet =
        light.tone == HomeLightTone.ok || light.tone == HomeLightTone.neutral;
    // On the ocean a warning or alert must outshine the quiet lights in
    // both brightnesses: the light theme's bright fills, ringed in white on
    // the dark ocean and in deep navy on the light one, so a fill or its
    // ring always stands at 3:1 or more against the water.
    final loud = switch (light.tone) {
      HomeLightTone.alert => StatusColors.light.alert,
      HomeLightTone.warn => StatusColors.light.warn,
      _ => null,
    };
    final oceanRing = Theme.of(context).brightness == Brightness.dark
        ? Colors.white
        : oceanNavy;
    final (bg, fg, edge) = switch (swatch) {
      _ when onOcean && quiet => (oceanFill, oceanInk, oceanFill),
      _ when onOcean && loud != null => (
        loud.container,
        loud.onContainer,
        oceanRing,
      ),
      final s? => (s.container, s.onContainer, s.outline),
      // Neutral is a wash of the preset's own text colour rather than
      // surfaceContainerHighest: the hand-built presets leave that role
      // unset, so it resolved to the page colour and the pill vanished.
      null => (
        scheme.onSurface.withValues(alpha: 0.06),
        scheme.onSurfaceVariant,
        scheme.onSurface.withValues(alpha: 0.14),
      ),
    };
    final textStyle = dense
        ? Theme.of(context).textTheme.labelSmall
        : Theme.of(context).textTheme.labelMedium;
    final chip = InkWell(
      onTap: light.onTap,
      onLongPress: light.onLongPress,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        // One less than the inset each way: Container adds the 1px border
        // to its padding, so the outlined pill keeps its size.
        padding: dense
            ? const EdgeInsets.symmetric(horizontal: 8, vertical: 3)
            : const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: bg,
          border: Border.all(color: edge),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(light.icon, size: dense ? 13 : 16, color: fg),
            SizedBox(width: dense ? 4 : 6),
            Flexible(
              child: Text(
                light.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textStyle?.copyWith(color: fg),
              ),
            ),
          ],
        ),
      ),
    );
    // Drawn smaller than a finger, but tappable across 44 points of height:
    // a tap just above or below the pill still reaches it. On the pill
    // itself its own ink wins the tap.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: light.onTap,
      onLongPress: light.onLongPress,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: homeLightMinHitHeight),
        child: Align(widthFactor: 1, heightFactor: 1, child: chip),
      ),
    );
  }
}
