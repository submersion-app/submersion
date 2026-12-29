import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/safety/presentation/providers/incident_providers.dart';
import 'package:submersion/features/safety/presentation/widgets/dive_incident_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_header.dart';

/// The Near-misses card on the dive page: a card per report linked to the
/// dive, and a header button that logs another one against it.
///
/// Draws nothing, not even [topGap], until the first read of the reports
/// lands, so the cards below do not move when it does, nor while a diver
/// switch reads them again.
class DiveIncidentsSection extends ConsumerWidget {
  const DiveIncidentsSection({
    super.key,
    required this.diveId,
    this.topGap = 0,
  });

  final String diveId;

  /// The space above the card, placed by the card itself.
  final double topGap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final incidentsAsync = ref.watch(incidentsForDiveProvider(diveId));
    // Nothing during a diver switch either: what is held is the previous
    // diver's (see [incidentsForDiveShown]).
    if (incidentsAsync.isReloading) return const SizedBox.shrink();
    final incidents = incidentsForDiveShown(incidentsAsync);

    final Widget body;
    final bool failed;
    // A failed read shows no reports, not the ones it held (see
    // [incidentsForDiveShown]).
    if (incidentsAsync.hasError) {
      failed = true;
      body = _Message(text: l10n.common_error_tryAgain);
    } else if (incidents == null) {
      // Nothing while the first read is in flight.
      return const SizedBox.shrink();
    } else {
      failed = false;
      body = incidents.isEmpty
          ? _Message(text: l10n.diveIncidents_empty)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final incident in incidents)
                  Padding(
                    padding: const EdgeInsets.only(top: Spacing.s8),
                    child: IncidentCard(incident: incident),
                  ),
              ],
            );
    }

    return Padding(
      padding: EdgeInsets.only(top: topGap),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RecordCardHeader(
                title: l10n.diveDetailSection_incidents_name,
                // Offered whether or not the dive has reports, so a second
                // one is logged from here like the first.
                trailing: failed || !offersLogbookChanges
                    ? null
                    : IconButton(
                        key: const ValueKey('diveIncidents_add'),
                        icon: const Icon(Icons.add, size: 20),
                        tooltip: l10n.incidents_add,
                        onPressed: () =>
                            context.push('/incidents/new?diveId=$diveId'),
                      ),
              ),
              const Divider(),
              body,
            ],
          ),
        ),
      ),
    );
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
