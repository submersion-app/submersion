import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/byte_format.dart';
import 'package:submersion/features/backup/data/services/pre_migration_backup_service.dart';
import 'package:submersion/features/backup/domain/entities/backup_type.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/backup/presentation/providers/cross_device_retention_providers.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_actions.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_operation_feedback.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_retention_dialog.dart';
import 'package:submersion/features/backup/presentation/widgets/cross_device_retention_actions.dart';
import 'package:submersion/features/settings/presentation/widgets/settings_section_helpers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/tile_subtitle_action.dart';

/// Storage (issue #5412): how many backups to keep, whether that counts
/// every device's, the backup folder on this device and saving a backup
/// file, each with its dialogs unchanged. Password protection and set-aside
/// databases follow as groups of their own on the Backups page.
class BackupStorageSection extends ConsumerWidget {
  const BackupStorageSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final settings = ref.watch(backupSettingsProvider);
    final notifier = ref.read(backupSettingsProvider.notifier);
    final busy =
        ref.watch(backupOperationProvider).status ==
        BackupOperationStatus.inProgress;
    final folder = settings.backupLocation;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Spaced like the Password protection and History headings, the
        // groups it now sits beside on the page (issue #5412).
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Spacing.s16,
            vertical: Spacing.s8,
          ),
          child: buildSettingsSectionHeader(
            context,
            l10n.backup_section_storage,
          ),
        ),
        ListTile(
          // A new number waits until a cross-device change in flight ends,
          // and until a running backup has finished its own prune (#5304).
          enabled: !busy && !ref.watch(crossDeviceRetentionBusyProvider),
          leading: const Icon(Icons.layers_outlined),
          title: Text(
            settings.keepsAll
                ? l10n.settings_backups_keepAll
                : l10n.settings_backups_keepLast(settings.retentionCount),
          ),
          subtitle: const _RetentionSubtitle(),
          onTap: () async {
            final picked = await showBackupRetentionDialog(
              context,
              selected: settings.retentionCount,
            );
            if (picked != null && context.mounted) {
              await changeRetentionCount(context, ref, picked);
            }
          },
        ),
        if (ref.watch(crossDeviceRetentionAvailableProvider))
          const _CrossDeviceRetentionTile(),
        ListTile(
          leading: const Icon(Icons.folder_outlined),
          title: Text(l10n.settings_backups_folder),
          subtitle: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                notifier.locationLabel ??
                    folder ??
                    l10n.backup_location_default,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Wrap(
                spacing: 16,
                children: [
                  TileSubtitleAction(
                    actionKey: const Key('backup-folder-change'),
                    onPressed: () => pickBackupFolder(context, ref),
                    label: l10n.backup_location_change,
                  ),
                  if (folder != null)
                    TileSubtitleAction(
                      onPressed: notifier.useDefaultBackupLocation,
                      label: l10n.settings_backups_useDefault,
                    ),
                ],
              ),
            ],
          ),
          isThreeLine: true,
        ),
        _SaveBackupFileTile(busy: busy),
      ],
    );
  }
}

/// "Save a backup file", spinning while the file it started is written; the
/// result arrives as a snack bar (issue #5463). Its own context anchors the
/// iPad share popover to this tile.
class _SaveBackupFileTile extends ConsumerStatefulWidget {
  const _SaveBackupFileTile({required this.busy});

  final bool busy;

  @override
  ConsumerState<_SaveBackupFileTile> createState() =>
      _SaveBackupFileTileState();
}

class _SaveBackupFileTileState extends ConsumerState<_SaveBackupFileTile> {
  bool _running = false;

  void _setRunning(bool running) {
    if (mounted) setState(() => _running = running);
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.save_alt),
      title: Text(context.l10n.settings_backups_saveFile),
      trailing: BackupRowSpinner(running: _running),
      enabled: !widget.busy,
      onTap: () => saveBackupFile(context, ref, onRunning: _setRunning),
    );
  }
}

/// The retention explanation plus what the retained backups cost, so the
/// count is chosen knowing that every backup is a full copy of the database
/// (issue #1376).
class _RetentionSubtitle extends ConsumerWidget {
  const _RetentionSubtitle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final history = ref.watch(backupHistoryProvider).value;
    final keepsAll = ref.watch(
      backupSettingsProvider.select((s) => s.keepsAll),
    );
    final explanation = Text(
      keepsAll
          ? l10n.backup_schedule_retention_keepAll_subtitle
          : l10n.backup_schedule_retention_subtitle,
    );
    // With the switch on the number governs the cloud folder, so the cost
    // shown is the folder's: the rows its listing showed (issue #3503).
    final acrossDevices =
        ref.watch(crossDeviceRetentionActiveProvider).value ?? false;
    final String? footprint;
    if (acrossDevices) {
      final listed = [...?history?.where((r) => r.cloudCopyListed)];
      footprint = listed.isEmpty
          ? null
          : l10n.backup_retention_cloudFootprint(
              listed.length,
              formatBytes(listed.fold<int>(0, (sum, r) => sum + r.sizeBytes)),
            );
    } else {
      footprint = history == null || history.isEmpty
          ? null
          : l10n.backup_schedule_retention_footprint(
              history.length,
              formatBytes(history.fold<int>(0, (sum, r) => sum + r.sizeBytes)),
            );
    }
    // Pre-migration copies sit in the same history but never count against
    // the number (issue #5304); said only to a diver who has some.
    final preMigration =
        history?.any((r) => r.type == BackupType.preMigration) ?? false;
    if (footprint == null && !preMigration) return explanation;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        explanation,
        if (footprint != null)
          Text(footprint, key: const ValueKey('backup_retention_footprint')),
        if (preMigration)
          Text(
            l10n.backup_schedule_retention_preMigrationNote(
              PreMigrationBackupService.retainCount,
            ),
            key: const ValueKey('backup_retention_preMigrationNote'),
          ),
      ],
    );
  }
}

/// "Count backups from all devices" (issue #3503): off by default, and on
/// only for the cloud folder it was confirmed for. Disabled while a change
/// is still listing, asking or pruning, so a second tap cannot start
/// another.
class _CrossDeviceRetentionTile extends ConsumerWidget {
  const _CrossDeviceRetentionTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final on = ref.watch(crossDeviceRetentionActiveProvider).value ?? false;
    final busy = ref.watch(crossDeviceRetentionBusyProvider);
    final (keepsAll, keep) = ref.watch(
      backupSettingsProvider.select((s) => (s.keepsAll, s.retentionCount)),
    );
    return SwitchListTile(
      secondary: const Icon(Icons.devices_outlined),
      title: Text(l10n.backup_retention_allDevices_title),
      subtitle: Text(
        !on
            ? l10n.backup_retention_allDevices_off
            : keepsAll
            ? l10n.backup_retention_allDevices_onKeepAll
            : l10n.backup_retention_allDevices_on(keep),
      ),
      value: on,
      onChanged: busy
          ? null
          : (value) => setCrossDeviceRetention(context, ref, value),
    );
  }
}
