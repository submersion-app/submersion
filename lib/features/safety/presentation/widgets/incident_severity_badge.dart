import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/safety/presentation/formatters/incident_labels.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A near-miss's severity as a small pill: an icon and the severity's word on
/// a fill that grows warmer with the severity.
///
/// Serious and moderate take the theme's alert and warning swatches. Minor
/// takes a neutral container: a near-miss is never "OK", so the green swatch
/// would say the wrong thing.
class IncidentSeverityBadge extends StatelessWidget {
  const IncidentSeverityBadge({super.key, required this.severity});

  final IncidentSeverity severity;

  /// The badge's glyph, a step under the label beside it.
  static const double _iconSize = 14;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (fill, onFill) = incidentSeverityColors(context, severity);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s8,
        vertical: Spacing.s2,
      ),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(incidentSeverityIcon(severity), size: _iconSize, color: onFill),
          const SizedBox(width: Spacing.s4),
          Text(
            incidentSeverityLabel(context.l10n, severity),
            style: theme.textTheme.labelSmall?.copyWith(
              color: onFill,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// The fill and the colour drawn on it for [severity], from the theme.
(Color, Color) incidentSeverityColors(
  BuildContext context,
  IncidentSeverity severity,
) {
  final status = StatusColors.of(context);
  final scheme = Theme.of(context).colorScheme;
  return switch (severity) {
    IncidentSeverity.serious => (
      status.alert.container,
      status.alert.onContainer,
    ),
    IncidentSeverity.moderate => (
      status.warn.container,
      status.warn.onContainer,
    ),
    IncidentSeverity.minor => (
      scheme.surfaceContainerHighest,
      scheme.onSurfaceVariant,
    ),
  };
}
