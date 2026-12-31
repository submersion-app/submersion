import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_repair/database_repair_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_job_provider.dart';
import 'package:submersion/features/settings/domain/data_health/feature_health.dart';
import 'package:submersion/features/settings/presentation/providers/repair_database_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/data_health/health_symbol.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Settings > Data > Data tools > Repair database (issue #6053): one button
/// that backs the library up and runs every repair the app has over it, then
/// says what each step put right.
///
/// Its route covers the whole window, navigation included, so that a running
/// repair cannot be left.
class RepairDatabasePage extends ConsumerWidget {
  const RepairDatabasePage({super.key});

  /// Keeps lines readable in a desktop window. A layout width, so not on the
  /// spacing scale.
  static const double _maxWidth = 640;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final repair = ref.watch(repairDatabaseProvider);
    final syncing = ref.watch(isSyncingProvider);
    // An import can run on after its wizard closed, and a repair would take
    // the dive it is half way through for a broken one.
    final importing = ref.watch(
      importJobProvider.select((job) => job.isRunning),
    );
    final report = repair.report;
    const gap = SizedBox(height: Spacing.s12);

    return PopScope(
      canPop: !repair.running,
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.settings_repairDatabase_title)),
        // Opens over the shell, so nothing above it keeps the sides clear of a
        // cutout or of the folded iPhone Duo's camera (issue #6253).
        body: SafeArea(
          top: false,
          bottom: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Spacing.s16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _maxWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.settings_repairDatabase_intro,
                      style: textTheme.bodyLarge,
                    ),
                    gap,
                    Text(
                      ref.watch(deviceCapabilitiesProvider).isBrowser
                          ? l10n.settings_repairDatabase_downloadFirst
                          : l10n.settings_repairDatabase_backupFirst,
                      style: textTheme.bodyLarge,
                    ),
                    if (ref.watch(isSyncEnabledProvider)) ...[
                      gap,
                      Text(l10n.settings_repairDatabase_otherDevices),
                    ],
                    const SizedBox(height: Spacing.s24),
                    FilledButton(
                      onPressed: repair.running || syncing || importing
                          ? null
                          : () => unawaited(
                              ref
                                  .read(repairDatabaseProvider.notifier)
                                  .run(
                                    backupNote:
                                        l10n.settings_repairDatabase_backupNote,
                                  ),
                            ),
                      child: Text(l10n.settings_repairDatabase_action),
                    ),
                    if ((syncing || importing) && !repair.running) ...[
                      const SizedBox(height: Spacing.s8),
                      Text(
                        importing
                            ? l10n.settings_repairDatabase_waitForImport
                            : l10n.settings_repairDatabase_waitForSync,
                        textAlign: TextAlign.center,
                      ),
                    ],
                    if (report != null) ...[
                      const SizedBox(height: Spacing.s24),
                      if (!repair.running) _Outcome(report),
                      for (final step in report.steps.values) _StepRow(step),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How the whole repair ended, above its steps and read out when it appears.
class _Outcome extends StatelessWidget {
  const _Outcome(this.report);

  final RepairReport report;

  bool _failed(RepairStep step) =>
      report.steps[step]?.state == RepairStepState.failed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final damaged = _failed(RepairStep.file);
    final message = damaged
        ? l10n.settings_repairDatabase_resultDamaged
        : _failed(RepairStep.backup)
        ? l10n.settings_repairDatabase_resultNoBackup
        : !report.allDone
        ? l10n.settings_repairDatabase_resultPartly
        : report.foundNothing
        ? l10n.settings_repairDatabase_resultClean
        : l10n.settings_repairDatabase_resultRepaired;
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (damaged) ...[
            const SizedBox(height: Spacing.s8),
            OutlinedButton(
              // Not pushed: this page covers the shell the Backups page
              // belongs to.
              onPressed: () => context.go('/settings/backup'),
              child: Text(l10n.settings_repairDatabase_openBackups),
            ),
          ],
        ],
      ),
    );
  }
}

/// One step: its symbol, its name and, in words, where it stands.
class _StepRow extends StatelessWidget {
  const _StepRow(this.result);

  final RepairStepResult result;

  static const double _symbolSize = 24;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: switch (result.state) {
        RepairStepState.running => const SizedBox.square(
          dimension: _symbolSize,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
        RepairStepState.done => const HealthSymbol(
          level: HealthLevel.healthy,
          size: _symbolSize,
        ),
        RepairStepState.failed => const HealthSymbol(
          level: HealthLevel.failing,
          size: _symbolSize,
        ),
        RepairStepState.waiting || RepairStepState.skipped =>
          const HealthSymbol(level: HealthLevel.notSetUp, size: _symbolSize),
      },
      title: Text(switch (result.step) {
        RepairStep.file => l10n.settings_repairDatabase_stepFile,
        RepairStep.backup => l10n.settings_repairDatabase_stepBackup,
        RepairStep.structure => l10n.settings_repairDatabase_stepStructure,
        RepairStep.diveDetails => l10n.settings_repairDatabase_stepDives,
        RepairStep.computers => l10n.settings_repairDatabase_stepComputers,
      }),
      subtitle: Text(_status(l10n)),
    );
  }

  String _status(AppLocalizations l10n) {
    final fixed = l10n.settings_repairDatabase_fixed(result.corrected);
    return switch (result.state) {
      RepairStepState.waiting => l10n.settings_repairDatabase_waiting,
      RepairStepState.running => l10n.settings_repairDatabase_working,
      RepairStepState.skipped => l10n.settings_repairDatabase_notRun,
      RepairStepState.failed =>
        result.corrected == 0
            ? l10n.settings_repairDatabase_failed
            : l10n.settings_repairDatabase_failedPartly(fixed),
      RepairStepState.done => switch (result.step) {
        RepairStep.file => l10n.settings_repairDatabase_noDamage,
        RepairStep.backup => l10n.settings_repairDatabase_backupSaved,
        _ => fixed,
      },
    };
  }
}
