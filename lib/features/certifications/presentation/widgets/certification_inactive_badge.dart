import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/certifications/domain/services/certification_supersession.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The word for an inactive [activity] (issue #5601); null when active.
String? certificationActivityLabel(
  AppLocalizations l10n,
  CertificationActivity activity,
) => switch (activity) {
  CertificationActivity.active => null,
  CertificationActivity.superseded => l10n.certifications_status_superseded,
  CertificationActivity.archived => l10n.certifications_status_archived,
};

/// The icon beside that word.
IconData certificationActivityIcon(CertificationActivity activity) =>
    switch (activity) {
      CertificationActivity.archived => Icons.inventory_2_outlined,
      _ => Icons.autorenew,
    };

/// A neutral badge saying a certification is superseded or archived: it no
/// longer warns, so it carries no status colour, only an icon and a word.
/// Nothing for an active certification.
class CertificationInactiveBadge extends StatelessWidget {
  const CertificationInactiveBadge({super.key, required this.activity});

  final CertificationActivity activity;

  @override
  Widget build(BuildContext context) {
    final label = certificationActivityLabel(context.l10n, activity);
    if (label == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.bold,
    );
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s8,
        vertical: Spacing.s4,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(Radii.r12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            certificationActivityIcon(activity),
            size: 14,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: Spacing.s4),
          Flexible(
            child: Text(label, style: style, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }
}
