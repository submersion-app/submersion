import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/safety/presentation/formatters/incident_labels.dart';
import 'package:submersion/features/safety/presentation/widgets/incident_severity_badge.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens [incident]'s own page, where it is read in full and edited.
void openIncident(BuildContext context, Incident incident) =>
    context.push('/incidents/${incident.id}');

/// One near-miss in the cards layout: its category and severity, what
/// happened, and, when the diver wrote them, what contributed and what would
/// help next time. Tapping it opens the report.
class IncidentCard extends StatelessWidget {
  const IncidentCard({super.key, required this.incident});

  final Incident incident;

  /// The category glyph beside the card's title.
  static const double _iconSize = 20;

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
        onTap: () => openIncident(context, incident),
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    incidentCategoryIcon(incident.category),
                    size: _iconSize,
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

/// One near-miss on a single line: what happened, its category below, and
/// its severity at the end. Used by the compact and grouped layouts.
class IncidentCompactTile extends StatelessWidget {
  const IncidentCompactTile({
    super.key,
    required this.incident,
    this.showSeverity = true,
  });

  final Incident incident;

  /// Off under a severity heading, which already names it.
  final bool showSeverity;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(
        incidentCategoryIcon(incident.category),
        color: scheme.onSurfaceVariant,
      ),
      title: Text(
        incident.narrative,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(incidentCategoryLabel(l10n, incident.category)),
      trailing: showSeverity
          ? IncidentSeverityBadge(severity: incident.severity)
          : null,
      onTap: () => openIncident(context, incident),
    );
  }
}
