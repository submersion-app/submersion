import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/observations/observation.dart';
import 'package:submersion/features/insights/domain/observations/observation_facts.dart';
import 'package:submersion/features/insights/domain/observations/observation_rule_id.dart';
import 'package:submersion/features/insights/domain/observations/observation_target.dart';
import 'package:submersion/features/insights/presentation/formatters/observation_sentence.dart';
import 'package:submersion/features/insights/presentation/providers/observations_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';

/// Opens an Insights category in the detail pane on desktop, or pushes it
/// on a phone, matching how the category list navigates.
void _openInsightsCategory(BuildContext context, String id) {
  if (ResponsiveBreakpoints.isMasterDetail(context)) {
    context.go('/insights?selected=$id');
  } else {
    context.push('/insights/$id');
  }
}

/// "See all": the Observations page, as a detail pane or a pushed page.
void openObservationsPage(BuildContext context) =>
    _openInsightsCategory(context, 'observations');

void openObservationTarget(BuildContext context, ObservationTarget target) {
  switch (target) {
    case InsightsCategoryTarget(:final categoryId):
      _openInsightsCategory(context, categoryId);
    case DiveTarget(:final diveId):
      context.push('/dives/$diveId');
    case SiteTarget(:final siteId):
      context.push('/sites/$siteId');
    case BuddyTarget(:final buddyId):
      context.push('/buddies/$buddyId');
    case DiveLogTarget():
      context.go('/dives');
  }
}

IconData _icon(Observation o) => switch (o.kind) {
  ObservationKind.safety => Icons.health_and_safety_outlined,
  ObservationKind.milestone => Icons.emoji_events_outlined,
  ObservationKind.trend => switch (o.facts) {
    TrendFacts(direction: TrendDirection.down) => Icons.trending_down,
    _ => Icons.trending_up,
  },
  ObservationKind.pattern => Icons.repeat,
};

/// The badge behind an observation's icon: a safety observation takes the
/// warn swatch, the other kinds a container role each, so the kinds read
/// apart at a glance while the icon still names the kind.
({Color fill, Color icon}) _badgeColors(BuildContext context, Observation o) {
  final scheme = Theme.of(context).colorScheme;
  return switch (o.kind) {
    ObservationKind.safety => (
      fill: StatusColors.of(context).warn.container,
      icon: StatusColors.of(context).warn.onContainer,
    ),
    ObservationKind.milestone => (
      fill: scheme.tertiaryContainer,
      icon: scheme.onTertiaryContainer,
    ),
    ObservationKind.trend => (
      fill: scheme.primaryContainer,
      icon: scheme.onPrimaryContainer,
    ),
    ObservationKind.pattern => (
      fill: scheme.secondaryContainer,
      icon: scheme.onSecondaryContainer,
    ),
  };
}

/// Side of the square badge behind an observation's icon.
const double _badgeSize = 32;

/// The icon inside the badge.
const double _badgeIconSize = 18;

enum _Action { dismiss, mute }

/// One observation on its own, in a card of its own: the Observations page.
class ObservationCard extends StatelessWidget {
  final Observation observation;
  const ObservationCard({super.key, required this.observation});

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: ObservationTile(observation: observation),
  );
}

/// One observation as a row: its sentence beside a badge for its kind, a tap
/// to where the numbers live, and a menu to dismiss it or mute its kind, each
/// with Undo. The Overview groups several of these in one card (#5328).
class ObservationTile extends ConsumerWidget {
  final Observation observation;
  const ObservationTile({super.key, required this.observation});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final badge = _badgeColors(context, observation);
    final canDismiss = ref.watch(currentDiverProvider).valueOrNull != null;
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.only(start: Spacing.s12),
      minLeadingWidth: _badgeSize,
      horizontalTitleGap: Spacing.s12,
      visualDensity: VisualDensity.compact,
      leading: Container(
        width: _badgeSize,
        height: _badgeSize,
        decoration: BoxDecoration(
          color: badge.fill,
          borderRadius: BorderRadius.circular(Radii.r8),
        ),
        child: Icon(
          _icon(observation),
          color: badge.icon,
          size: _badgeIconSize,
        ),
      ),
      title: Text(
        observationSentence(observation, l10n, units),
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      onTap: () => openObservationTarget(context, observation.target),
      // Dismissing and muting are kept in the logbook.
      trailing: !offersLogbookChanges
          ? null
          : PopupMenuButton<_Action>(
              tooltip: l10n.insights_observations_actions,
              onSelected: (action) => switch (action) {
                _Action.dismiss => _dismiss(context, ref),
                _Action.mute => _mute(context, ref),
              },
              itemBuilder: (context) => [
                if (canDismiss)
                  PopupMenuItem(
                    value: _Action.dismiss,
                    child: Text(l10n.insights_observations_dismiss),
                  ),
                PopupMenuItem(
                  value: _Action.mute,
                  child: Text(l10n.insights_observations_mute),
                ),
              ],
            ),
    );
  }

  SnackBar _undoBar(String message, String undo, VoidCallback onUndo) =>
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 5),
        // A SnackBar with an action persists by default; force the 5 s
        // dismiss and a close icon (#406).
        persist: false,
        showCloseIcon: true,
        action: SnackBarAction(label: undo, onPressed: onUndo),
      );

  Future<void> _dismiss(BuildContext context, WidgetRef ref) async {
    final diver = ref.read(currentDiverProvider).valueOrNull;
    if (diver == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final repo = ref.read(observationDismissalsRepositoryProvider);
    final rule = observation.ruleId;
    final fingerprint = observation.fingerprint;
    try {
      await repo.dismiss(
        diverId: diver.id,
        rule: rule,
        fingerprint: fingerprint,
      );
    } catch (_) {
      // The repository has logged it; the observation stays visible.
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.insights_observations_dismissFailed)),
      );
      return;
    }
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        _undoBar(
          l10n.insights_observations_dismissed,
          l10n.insights_observations_undo,
          () => unawaited(
            repo
                .undismiss(
                  diverId: diver.id,
                  rule: rule,
                  fingerprint: fingerprint,
                )
                // Logged by the repository; nothing more to show here.
                .catchError((Object _) {}),
          ),
        ),
      );
  }

  Future<void> _mute(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final notifier = ref.read(settingsProvider.notifier);
    final rule = observation.ruleId;
    await notifier.setObservationRuleMuted(rule, true);
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        _undoBar(
          l10n.insights_observations_muted,
          l10n.insights_observations_undo,
          () => unawaited(notifier.setObservationRuleMuted(rule, false)),
        ),
      );
  }
}
