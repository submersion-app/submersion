import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/safety/presentation/formatters/incident_labels.dart';
import 'package:submersion/features/safety/presentation/widgets/incident_severity_badge.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One near-miss on the dive page: its category and severity, what
/// happened, and, when the diver wrote them, what contributed and what would
/// help next time. Tapping it opens the report.
class IncidentCard extends StatelessWidget {
  const IncidentCard({super.key, required this.incident});

  final Incident incident;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.r12),
      side: BorderSide(color: scheme.outlineVariant),
    );
    final factors = incident.contributingFactors?.trim() ?? '';
    final lessons = incident.lessonsLearned?.trim() ?? '';

    return Material(
      type: MaterialType.transparency,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        // Opens the editor, which a view-only browser does not have.
        onTap: !offersLogbookChanges
            ? null
            : () => context.push('/incidents/${incident.id}'),
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    incidentCategoryIcon(incident.category),
                    size: 20,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: Spacing.s8),
                  Expanded(
                    child: Text(
                      incidentCategoryLabel(l10n, incident.category),
                      style: theme.textTheme.titleSmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: Spacing.s8),
                  IncidentSeverityBadge(severity: incident.severity),
                ],
              ),
              const SizedBox(height: Spacing.s8),
              Text(
                incident.narrative,
                style: theme.textTheme.bodyMedium,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
              if (factors.isNotEmpty)
                _Note(
                  label: l10n.diveIncidents_contributingFactors,
                  text: factors,
                ),
              if (lessons.isNotEmpty)
                _Note(label: l10n.diveIncidents_lessonsLearned, text: lessons),
            ],
          ),
        ),
      ),
    );
  }
}

/// A labelled follow-up line under the narrative on an [IncidentCard].
class _Note extends StatelessWidget {
  const _Note({required this.label, required this.text});

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: Spacing.s2),
          Text(
            text,
            style: theme.textTheme.bodySmall,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
