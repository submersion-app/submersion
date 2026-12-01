import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_import/data/services/health_export_sweep.dart';
import 'package:submersion/features/dive_import/presentation/health_auto_export.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_export_providers.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_settings_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// "Save dives to Apple Health" and its backfill (issue #2931), in the Apple
/// Health card. Turning it on asks Health for permission to save workouts
/// and binds it to the current diver from today; "Also save earlier dives"
/// moves that start back and saves what it now covers, with progress.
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
        if (on)
          ListTile(
            leading: const Icon(Icons.history),
            title: Text(l10n.settings_appleHealth_backfill_title),
            subtitle: Text(l10n.settings_appleHealth_backfill_subtitle),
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
    final container = ProviderScope.containerOf(context);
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
    unawaited(runHealthAutoExport(container));
  }

  Future<void> _backfill(
    BuildContext context,
    WidgetRef ref,
    DateTime since,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final container = ProviderScope.containerOf(context);
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(since.year - 1, since.month, since.day),
      firstDate: DateTime(1950),
      lastDate: fromWallClockUtc(since),
      helpText: l10n.settings_appleHealth_backfill_subtitle,
    );
    if (picked == null || !context.mounted) return;
    await ref
        .read(healthSettingsProvider.notifier)
        .setExportSince(DateTime.utc(picked.year, picked.month, picked.day));
    if (!context.mounted) return;
    final progress = ValueNotifier<(int, int)>((0, 0));
    final dialog = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        content: ValueListenableBuilder<(int, int)>(
          valueListenable: progress,
          builder: (context, value, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LinearProgressIndicator(
                value: value.$2 == 0 ? null : value.$1 / value.$2,
              ),
              const SizedBox(height: 16),
              Text(
                context.l10n.settings_appleHealth_backfill_progress(
                  value.$1,
                  value.$2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final HealthExportSweepResult? result;
    try {
      result = await runHealthAutoExport(
        container,
        onProgress: (done, total) => progress.value = (done, total),
      );
    } finally {
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
      await dialog;
      progress.dispose();
    }
    if (result == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          result.notAllowed
              ? l10n.diveLog_appleHealth_denied
              : l10n.settings_appleHealth_backfill_done(
                  result.saved,
                  result.skipped,
                ),
        ),
      ),
    );
  }
}
