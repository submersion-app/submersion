import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_import/data/services/health_body_measurement_import_service.dart';
import 'package:submersion/features/dive_import/presentation/providers/dive_import_providers.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_settings_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/apple_health_export_tiles.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Apple Health switches (issues #637, #2931): automatic import of Apple
/// Watch dives, heart rate, recovery and sleep on dives, and saving dives to
/// Health. iOS only; each asks Health for what it needs when turned on, and
/// names the diver it belongs to, who stays its diver if the app switches
/// profiles.
class AppleHealthSettingsSection extends ConsumerWidget {
  const AppleHealthSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // defaultTargetPlatform (not dart:io) so widget tests can override it.
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final settings = ref.watch(healthSettingsProvider);
    final divers = ref.watch(allDiversProvider).value ?? const [];
    String? nameOf(String? id) =>
        divers.where((d) => d.id == id).firstOrNull?.name;

    Future<void> toggle({required bool metrics, required bool on}) async {
      final notifier = ref.read(healthSettingsProvider.notifier);
      if (!on) {
        await (metrics
            ? notifier.disableMetrics()
            : notifier.disableAutoImport());
        return;
      }
      final diverId = ref.read(currentDiverIdProvider);
      final health = ref.read(healthImportServiceProvider);
      if (diverId == null || health == null) return;
      final completed = metrics
          ? await health.requestMetricsPermissions()
          : await health.requestPermissions();
      if (!completed) return;
      await (metrics
          ? notifier.enableMetrics(diverId)
          : notifier.enableAutoImport(diverId));
    }

    Future<void> toggleBodyComposition(bool on) async {
      final notifier = ref.read(healthSettingsProvider.notifier);
      if (!on) {
        await notifier.disableBodyComposition();
        return;
      }
      final diverId = ref.read(currentDiverIdProvider);
      final health = ref.read(healthImportServiceProvider);
      if (diverId == null || health == null) return;
      final completed = await health.requestBodyCompositionPermissions();
      if (!completed) return;
      await notifier.enableBodyComposition(diverId);
      try {
        await HealthBodyMeasurementImportService(
          health: health,
          measurements: ref.read(diverHealthMeasurementRepositoryProvider),
        ).run(
          diverId: diverId,
          start: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
          end: DateTime.now().toUtc(),
        );
      } catch (e, stackTrace) {
        LoggerService.forClass(AppleHealthSettingsSection).error(
          'Historical Apple Health body measurement import failed',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }

    Widget subtitle(String text, String? boundDiverId) {
      final name = nameOf(boundDiverId);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text),
          if (boundDiverId != null && name != null)
            Text(l10n.settings_appleHealth_boundDiver(name)),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Card(
        child: Column(
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.watch),
              value: settings.autoImportDiverId != null,
              title: Text(l10n.settings_appleHealth_autoImport_title),
              subtitle: subtitle(
                l10n.settings_appleHealth_autoImport_subtitle,
                settings.autoImportDiverId,
              ),
              onChanged: (on) => toggle(metrics: false, on: on),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.monitor_heart_outlined),
              value: settings.metricsDiverId != null,
              title: Text(l10n.settings_appleHealth_metrics_title),
              subtitle: subtitle(
                l10n.settings_appleHealth_metrics_subtitle,
                settings.metricsDiverId,
              ),
              onChanged: (on) => toggle(metrics: true, on: on),
            ),
            AppleHealthExportTiles(
              boundDiverLine: (id) {
                final name = nameOf(id);
                return id == null || name == null
                    ? null
                    : Text(l10n.settings_appleHealth_boundDiver(name));
              },
            ),
            SwitchListTile(
              secondary: const Icon(Icons.accessibility_new_outlined),
              value: settings.bodyCompositionDiverId != null,
              title: Text(l10n.settings_appleHealth_bodyComposition_title),
              subtitle: subtitle(
                l10n.settings_appleHealth_bodyComposition_subtitle,
                settings.bodyCompositionDiverId,
              ),
              onChanged: toggleBodyComposition,
            ),
          ],
        ),
      ),
    );
  }
}
