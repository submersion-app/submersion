import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/safety/presentation/formatters/incident_labels.dart';
import 'package:submersion/features/safety/presentation/providers/incident_providers.dart';
import 'package:submersion/features/safety/presentation/widgets/incident_severity_badge.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The near-miss log: newest first, deliberately quiet styling. Each report
/// shows its category's icon and the same severity badge as the dive page's
/// Near-misses card.
class IncidentsListPage extends ConsumerWidget {
  const IncidentsListPage({super.key});

  /// Space under the last report, so the extended Add button never covers
  /// it: the button's 56 and its 16 margin, with 16 to spare. Off the scale
  /// as the sum of the button's own measures.
  static const double _fabClearance = 88;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final incidentsAsync = ref.watch(incidentsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.incidents_title)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/incidents/new'),
        icon: const Icon(Icons.add),
        label: Text(l10n.incidents_add),
      ),
      body: incidentsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.s24),
            child: Text(
              l10n.common_error_tryAgain,
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (incidents) => incidents.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(Spacing.s32),
                  child: Text(
                    l10n.incidents_empty,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            : ListView.builder(
                padding: const EdgeInsets.only(bottom: _fabClearance),
                itemCount: incidents.length,
                itemBuilder: (context, index) =>
                    _IncidentTile(incident: incidents[index]),
              ),
      ),
    );
  }
}

class _IncidentTile extends ConsumerWidget {
  final Incident incident;

  const _IncidentTile({required this.incident});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    // occurredAt is a wall-clock UTC date; format its components directly (no
    // toLocal) so the shown day is stable across synced devices/timezones.
    final units = ref.watch(unitFormatterProvider);
    final dateText = units.formatDate(incident.occurredAt);

    return Card(
      margin: const EdgeInsets.symmetric(
        horizontal: Spacing.s16,
        vertical: Spacing.s4,
      ),
      child: ListTile(
        leading: Icon(
          incidentCategoryIcon(incident.category),
          color: theme.colorScheme.onSurfaceVariant,
        ),
        title: Text(
          incident.narrative,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        // The badge sits under the details rather than at the row's end, so
        // the narrative keeps the tile's whole width on a phone.
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                dateText,
                incidentCategoryLabel(l10n, incident.category),
                if (incident.diveId != null) l10n.incidents_linkedDive,
                if (incident.observationId != null)
                  l10n.incidents_linkedCheckIn,
              ].join(' - '),
            ),
            const SizedBox(height: Spacing.s4),
            IncidentSeverityBadge(severity: incident.severity),
          ],
        ),
        onTap: () => context.push('/incidents/${incident.id}'),
      ),
    );
  }
}
