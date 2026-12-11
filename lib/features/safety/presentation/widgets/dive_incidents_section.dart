import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/safety/presentation/providers/dive_incidents_layout_provider.dart';
import 'package:submersion/features/safety/presentation/providers/incident_providers.dart';
import 'package:submersion/features/safety/presentation/widgets/dive_incident_tiles.dart';
import 'package:submersion/features/safety/presentation/widgets/incident_severity_badge.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_header.dart';

/// The Near-misses card on the dive page: the near-miss reports linked to
/// the dive, in the layout the diver picked from the card's header, and a
/// "Log near-miss" action that links a new report to the dive.
///
/// The section is off until the diver turns it on, and then shows on every
/// dive, empty ones included, so the action is always at hand.
class DiveIncidentsSection extends ConsumerWidget {
  const DiveIncidentsSection({super.key, required this.diveId});

  final String diveId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final incidentsAsync = ref.watch(incidentsForDiveProvider(diveId));
    final layout = ref.watch(diveIncidentsLayoutProvider);
    final incidents = incidentsAsync.value;

    final Widget body;
    if (incidentsAsync.hasError && incidents == null) {
      body = _Message(text: l10n.common_error_tryAgain);
    } else if (incidents == null) {
      // Nothing while the first read is in flight, so no empty state flashes.
      body = const SizedBox.shrink();
    } else if (incidents.isEmpty) {
      body = _Message(text: l10n.diveIncidents_empty);
    } else {
      body = _IncidentsBody(incidents: incidents, layout: layout);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RecordCardHeader(
              title: l10n.diveDetailSection_incidents_name,
              trailing: _LayoutMenu(layout: layout),
            ),
            const Divider(),
            body,
            const SizedBox(height: Spacing.s4),
            TextButton.icon(
              key: const ValueKey('diveIncidents_add'),
              onPressed: () => context.push('/incidents/new?diveId=$diveId'),
              icon: const Icon(Icons.add),
              label: Text(l10n.incidents_add),
            ),
          ],
        ),
      ),
    );
  }
}

/// The reports in [layout].
class _IncidentsBody extends StatelessWidget {
  const _IncidentsBody({required this.incidents, required this.layout});

  final List<Incident> incidents;
  final DiveIncidentsLayout layout;

  @override
  Widget build(BuildContext context) {
    switch (layout) {
      case DiveIncidentsLayout.cards:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final incident in incidents)
              Padding(
                padding: const EdgeInsets.only(top: Spacing.s8),
                child: IncidentCard(incident: incident),
              ),
          ],
        );
      case DiveIncidentsLayout.compact:
        return Column(
          children: [
            for (final incident in incidents)
              IncidentCompactTile(incident: incident),
          ],
        );
      case DiveIncidentsLayout.bySeverity:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final severity in IncidentSeverity.values.reversed)
              ..._group(
                context,
                severity,
                incidents.where((i) => i.severity == severity).toList(),
              ),
          ],
        );
    }
  }

  /// A severity's heading and its reports; nothing for a severity with none.
  List<Widget> _group(
    BuildContext context,
    IncidentSeverity severity,
    List<Incident> group,
  ) {
    if (group.isEmpty) return const [];
    final theme = Theme.of(context);
    return [
      Padding(
        padding: const EdgeInsets.only(top: Spacing.s8),
        child: Row(
          children: [
            IncidentSeverityBadge(severity: severity),
            const SizedBox(width: Spacing.s8),
            Text(
              '${group.length}',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      for (final incident in group)
        IncidentCompactTile(incident: incident, showSeverity: false),
    ];
  }
}

/// The empty, or failed, card's one line.
class _Message extends StatelessWidget {
  const _Message({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// The header's layout picker: the current layout's icon, opening a menu of
/// the layouts with the current one checked.
class _LayoutMenu extends ConsumerWidget {
  const _LayoutMenu({required this.layout});

  final DiveIncidentsLayout layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return PopupMenuButton<DiveIncidentsLayout>(
      key: const ValueKey('diveIncidents_layoutMenu'),
      tooltip: l10n.diveIncidents_layout,
      icon: Icon(diveIncidentsLayoutIcon(layout)),
      initialValue: layout,
      onSelected: (selected) =>
          ref.read(diveIncidentsLayoutProvider.notifier).setLayout(selected),
      itemBuilder: (context) => [
        for (final option in DiveIncidentsLayout.values)
          CheckedPopupMenuItem<DiveIncidentsLayout>(
            value: option,
            checked: option == layout,
            child: Text(diveIncidentsLayoutLabel(l10n, option)),
          ),
      ],
    );
  }
}

/// The localized name of [layout].
String diveIncidentsLayoutLabel(
  AppLocalizations l10n,
  DiveIncidentsLayout layout,
) => switch (layout) {
  DiveIncidentsLayout.cards => l10n.diveIncidents_layout_cards,
  DiveIncidentsLayout.compact => l10n.diveIncidents_layout_compact,
  DiveIncidentsLayout.bySeverity => l10n.diveIncidents_layout_bySeverity,
};

/// The icon standing for [layout] on the header's picker.
IconData diveIncidentsLayoutIcon(DiveIncidentsLayout layout) =>
    switch (layout) {
      DiveIncidentsLayout.cards => Icons.view_agenda_outlined,
      DiveIncidentsLayout.compact => Icons.view_list_outlined,
      DiveIncidentsLayout.bySeverity => Icons.segment,
    };
