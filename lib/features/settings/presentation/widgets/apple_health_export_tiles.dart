import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_import/data/services/health_export_sweep.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_export_providers.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_export_scheduler_provider.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_settings_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/app_date_picker.dart';

/// The earliest date the backfill reaches back to.
final _firstBackfillDay = DateTime(1950);

/// "Save dives to Apple Health" and its backfill (issue #2931), in the Apple
/// Health card. Turning it on asks Health for permission to save workouts
/// and binds it to the current diver from today; "Also save earlier dives"
/// moves that start back and saves what it now covers, with progress. While
/// saving is on without permission for active energy, a tile asks for that.
class AppleHealthExportTiles extends ConsumerWidget {
  const AppleHealthExportTiles({super.key, required this.boundDiverLine});

  /// The "For: Alex" line the card shows under each switch.
  final Widget? Function(String? diverId) boundDiverLine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(healthExportServiceProvider) == null) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final settings = ref.watch(healthSettingsProvider);
    final since = settings.exportSince;
    final on = settings.exportDiverId != null && since != null;
    final units = ref.watch(unitFormatterProvider);
    final needsEnergy =
        on && ref.watch(healthExportEnergyAllowedProvider).value == false;

    return Column(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.favorite_border),
          value: on,
          title: Text(l10n.settings_appleHealth_export_title),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.settings_appleHealth_export_subtitle),
              if (on)
                Text(
                  l10n.settings_appleHealth_export_since(
                    units.formatDate(since),
                  ),
                ),
              ?boundDiverLine(settings.exportDiverId),
            ],
          ),
          onChanged: (value) => _toggle(context, ref, value),
        ),
        if (needsEnergy)
          ListTile(
            leading: const Icon(Icons.local_fire_department_outlined),
            title: Text(l10n.settings_appleHealth_energy_title),
            subtitle: Text(l10n.settings_appleHealth_energy_subtitle),
            onTap: () => _allowEnergy(context, ref),
          ),
        if (on)
          ListTile(
            leading: const Icon(Icons.history),
            title: Text(l10n.settings_appleHealth_backfill_title),
            subtitle: Text(l10n.settings_appleHealth_backfill_subtitle),
            // Nothing earlier to reach once the start is the first day.
            enabled: fromWallClockUtc(since).isAfter(_firstBackfillDay),
            onTap: () => _backfill(context, ref, since),
          ),
      ],
    );
  }

  Future<void> _toggle(BuildContext context, WidgetRef ref, bool on) async {
    final notifier = ref.read(healthSettingsProvider.notifier);
    if (!on) {
      await notifier.disableExport();
      return;
    }
    final diverId = ref.read(currentDiverIdProvider);
    final service = ref.read(healthExportServiceProvider);
    if (diverId == null || service == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final scheduler = ref.read(healthExportSchedulerProvider);
    if (!await service.isAvailable()) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.diveLog_appleHealth_unavailable)),
      );
      return;
    }
    if (!await service.requestAuthorization()) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.diveLog_appleHealth_denied)),
      );
      return;
    }
    // From the start of today, as the diver's clock reads it: dives store
    // that wall clock.
    final now = asWallClockUtc(DateTime.now());
    await notifier.enableExport(
      diverId,
      since: DateTime.utc(now.year, now.month, now.day),
    );
    unawaited(scheduler.poke());
  }

  /// Asks Health for active energy, then saves the dives waiting for it.
  /// Health only shows its sheet for what it has not asked before, so a diver
  /// who refused is sent to where it can be changed.
  Future<void> _allowEnergy(BuildContext context, WidgetRef ref) async {
    final service = ref.read(healthExportServiceProvider);
    if (service == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final denied = context.l10n.settings_appleHealth_energy_denied;
    final container = ProviderScope.containerOf(context);
    final scheduler = ref.read(healthExportSchedulerProvider);
    await service.requestAuthorization();
    final allowed = await service.canSaveEnergy();
    container.invalidate(healthExportEnergyAllowedProvider);
    if (allowed) {
      unawaited(scheduler.poke());
    } else {
      messenger.showSnackBar(SnackBar(content: Text(denied)));
    }
  }

  Future<void> _backfill(
    BuildContext context,
    WidgetRef ref,
    DateTime since,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final container = ProviderScope.containerOf(context);
    final yearEarlier = DateTime(since.year - 1, since.month, since.day);
    final picked = await showAppDatePicker(
      context: context,
      initialDate: yearEarlier.isBefore(_firstBackfillDay)
          ? _firstBackfillDay
          : yearEarlier,
      firstDate: _firstBackfillDay,
      lastDate: fromWallClockUtc(since),
      helpText: l10n.settings_appleHealth_backfill_subtitle,
    );
    if (picked == null || !context.mounted) return;
    await ref
        .read(healthSettingsProvider.notifier)
        .setExportSince(DateTime.utc(picked.year, picked.month, picked.day));
    if (!context.mounted) return;
    final progress = ValueNotifier<(int, int)>((0, 0));
    // Its own route, to close: another dialog (a stale draft prompt on
    // resume) can open over it meanwhile.
    final route = Completer<Route<void>>();
    final dialog = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        final own = ModalRoute.of(context);
        if (own != null && !route.isCompleted) route.complete(own);
        return AlertDialog(
          content: ValueListenableBuilder<(int, int)>(
            valueListenable: progress,
            builder: (context, value, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(
                  value: value.$2 == 0 ? null : value.$1 / value.$2,
                ),
                const SizedBox(height: Spacing.s16),
                Text(
                  context.l10n.settings_appleHealth_backfill_progress(
                    value.$1,
                    value.$2,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    final HealthExportSweepResult? result;
    try {
      result = await runHealthExportNow(
        container,
        onProgress: (done, total) => progress.value = (done, total),
      );
    } finally {
      _close(await route.future);
      await dialog;
      progress.dispose();
    }
    if (result == null) return;
    messenger.showSnackBar(SnackBar(content: Text(_summary(l10n, result))));
  }

  /// Closes [route] wherever it is in its navigator's stack.
  void _close(Route<void> route) {
    final navigator = route.navigator;
    if (navigator == null || !route.isActive) return;
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  String _summary(AppLocalizations l10n, HealthExportSweepResult result) {
    if (result.notAllowed) return l10n.diveLog_appleHealth_denied;
    final done = l10n.settings_appleHealth_backfill_done(
      result.saved,
      result.skipped,
    );
    if (result.failed == 0) return done;
    return '$done ${l10n.settings_appleHealth_backfill_failed(result.failed)}';
  }
}
