import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/features/safety/presentation/formatters/no_fly_format.dart';
import 'package:submersion/features/safety/presentation/info/no_fly_info.dart';
import 'package:submersion/features/safety/presentation/providers/flight_window_providers.dart';
import 'package:submersion/features/safety/presentation/providers/no_fly_providers.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_tool_pane.dart';
import 'package:submersion/features/safety/presentation/widgets/flight_window_card.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';

/// Flying-after-diving status: the DAN/UHMS guideline countdown from the
/// most recent dives. Lives in the Planning section.
class NoFlyPage extends ConsumerStatefulWidget {
  /// Renders without its own Scaffold and AppBar, for the Planning detail
  /// pane. See [PlanningToolPane].
  final bool embedded;

  const NoFlyPage({super.key, this.embedded = false});

  @override
  ConsumerState<NoFlyPage> createState() => _NoFlyPageState();
}

class _NoFlyPageState extends ConsumerState<NoFlyPage> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // Refresh the countdown display once a minute while the page is open.
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final statusAsync = ref.watch(noFlyStatusProvider);

    final content = ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Only render the all-clear/active card once we actually have a
        // result. During the very first load or an error with no prior
        // value, show an explicit placeholder instead of silently implying
        // "no restriction" -- misleading for a safety readout. A refresh
        // after data exists keeps the retained value (no flicker).
        if (statusAsync.hasValue)
          NoFlyStatusCard(status: statusAsync.value)
        else if (statusAsync.hasError)
          _NoFlyStatusPlaceholder(
            icon: Icons.error_outline,
            text: l10n.common_label_error,
          )
        else
          _NoFlyStatusPlaceholder(
            icon: Icons.hourglass_empty,
            text: l10n.common_label_loading,
          ),
        // Forward-looking window for the active trip's return flight, if
        // one is set. The page's minute ticker keeps the countdown fresh.
        Builder(
          builder: (context) {
            // This provider follows the trip's window, so a refresh there is
            // a reload here, which must not hide the card for a frame.
            final flight = ref
                .watch(activeTripFlightWindowProvider)
                .when(
                  skipLoadingOnReload: true,
                  data: (status) => status,
                  error: (_, _) => null,
                  loading: () => null,
                );
            if (flight == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FlightWindowCard(status: flight),
            );
          },
        ),
      ],
    );

    if (widget.embedded) {
      return PlanningToolPane(
        title: l10n.safetySettings_noFlyHeader,
        child: content,
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.safetySettings_noFlyHeader)),
      // The widget's link opens it over the shell, so nothing above it keeps
      // the sides clear of a cutout or camera (issue #6253).
      body: SafeArea(top: false, bottom: false, child: content),
    );
  }
}

/// The no-fly countdown card (also usable on other surfaces).
class NoFlyStatusCard extends ConsumerWidget {
  final NoFlyStatus? status;

  const NoFlyStatusCard({required this.status, super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final now = DateTime.now().toUtc();
    final active = status != null && status!.isActiveAt(now);

    if (!active) {
      return Card(
        child: ListTile(
          leading: Icon(Icons.flight_takeoff, color: theme.colorScheme.primary),
          title: Text(l10n.safetyHub_noFly_clear_title),
          subtitle: Text(l10n.safetyHub_noFly_clear_subtitle),
        ),
      );
    }

    final remaining = status!.remaining(now);
    final units = ref.watch(unitFormatterProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.airplanemode_inactive,
                  color: theme.colorScheme.tertiary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    l10n.safetyHub_noFly_active_title(
                      formatNoFlyRemaining(remaining),
                    ),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                HeaderInfoButton(
                  title: l10n.safetySettings_noFlyHeader,
                  content: (context) =>
                      noFlyInfo(context.l10n, infoUnits(context)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              l10n.safetyHub_noFly_until(formatNoFlyWhen(status!.until, units)),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 4),
            Text(
              _categoryText(l10n, status!.category),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.safetyHub_noFly_disclaimer,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _categoryText(AppLocalizations l10n, NoFlyCategory category) {
    final hours = status!.interval.inHours;
    return switch (category) {
      NoFlyCategory.single => l10n.safetyHub_noFly_category_single(hours),
      NoFlyCategory.repetitive => l10n.safetyHub_noFly_category_repetitive(
        hours,
      ),
      NoFlyCategory.deco => l10n.safetyHub_noFly_category_deco(hours),
    };
  }
}

/// Neutral placeholder shown while the no-fly status is still loading or has
/// failed to load, so the page never implies "no restriction" before it knows.
class _NoFlyStatusPlaceholder extends StatelessWidget {
  final IconData icon;
  final String text;

  const _NoFlyStatusPlaceholder({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: ListTile(
        leading: Icon(icon, color: theme.colorScheme.onSurfaceVariant),
        title: Text(text),
      ),
    );
  }
}
