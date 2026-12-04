import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/byte_format.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/backup/data/services/backup_attribution.dart';
import 'package:submersion/features/backup/data/services/cross_device_retention.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Asks before a lower "Keep" number removes backups, listing every one with
/// its date, where it is and its size. True to go ahead.
///
/// [local] is this device's own prune (issue #5304), [cloudPlan] the
/// cross-device one (issue #3503) without the backups [local] already
/// covers. Either may be empty, not both.
Future<bool> showRetentionConfirmDialog(
  BuildContext context, {
  required int keepCount,
  CrossDeviceRetentionPlan? cloudPlan,
  List<BackupRecord> local = const [],
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _RetentionConfirmDialog(
        keepCount: keepCount,
        cloudPlan: cloudPlan,
        local: local,
      ),
    ) ??
    false;

/// Up to this many rows the list shrinks to its content; past it the rows
/// are laid out lazily in the space the dialog gives. A handful of screens'
/// worth, so the common case never leaves empty space.
const _shrinkWrapRows = 40;

/// One row of the dialog's list.
sealed class _Row {
  const _Row();
}

class _HeaderRow extends _Row {
  const _HeaderRow(this.text);
  final String text;
}

class _LocalRow extends _Row {
  const _LocalRow(this.record);
  final BackupRecord record;
}

class _CloudRow extends _Row {
  const _CloudRow(this.candidate);
  final RetentionCandidate candidate;
}

class _RetentionConfirmDialog extends ConsumerWidget {
  const _RetentionConfirmDialog({
    required this.keepCount,
    required this.cloudPlan,
    required this.local,
  });

  final int keepCount;
  final CrossDeviceRetentionPlan? cloudPlan;
  final List<BackupRecord> local;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final cloud = cloudPlan?.toDelete ?? const <RetentionCandidate>[];
    final count = local.length + cloud.length;
    final size = formatBytes(
      local.fold<int>(0, (sum, r) => sum + r.sizeBytes) +
          (cloudPlan?.totalBytes ?? 0),
    );
    // Headers only when both kinds are listed; one kind needs none.
    final headed = local.isNotEmpty && cloud.isNotEmpty;
    final rows = <_Row>[
      if (headed) _HeaderRow(l10n.backup_retention_section_device),
      for (final r in local) _LocalRow(r),
      if (headed) _HeaderRow(l10n.backup_retention_section_cloud),
      for (final c in cloud) _CloudRow(c),
    ];
    final pinnedKept = cloudPlan?.pinnedKept ?? 0;
    final deviceNewestKept = cloudPlan?.deviceNewestKept ?? 0;

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s12,
        Spacing.s16,
        Spacing.s4,
      ),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );

    return AlertDialog(
      title: Text(l10n.backup_retention_confirm_title(count)),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              local.isEmpty
                  ? l10n.backup_retention_confirm_body(keepCount, size)
                  : l10n.backup_retention_confirm_bodyAll(keepCount, size),
            ),
            if (pinnedKept > 0) ...[
              const SizedBox(height: Spacing.s8),
              Text(l10n.backup_retention_confirm_pinnedKept(pinnedKept)),
            ],
            if (deviceNewestKept > 0) ...[
              const SizedBox(height: Spacing.s8),
              Text(
                l10n.backup_retention_confirm_deviceNewestKept(
                  deviceNewestKept,
                ),
              ),
            ],
            const SizedBox(height: Spacing.s12),
            Flexible(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(Radii.r8),
                ),
                // Rows are built as they scroll in: lowering from Keep all
                // can list thousands (PR #5305 review). A short list still
                // shrinks to fit; a long one fills the space it is given,
                // since shrink-wrapping would lay out every row.
                child: ListView.builder(
                  shrinkWrap: rows.length <= _shrinkWrapRows,
                  itemCount: rows.length,
                  itemBuilder: (context, i) => switch (rows[i]) {
                    _HeaderRow(:final text) => header(text),
                    _LocalRow(:final record) => ListTile(
                      dense: true,
                      title: Text(
                        units.formatDateTime(record.timestamp, l10n: l10n),
                      ),
                      subtitle: switch (_where(context, record)) {
                        final where? => Text(where),
                        null => null,
                      },
                      trailing: Text(formatBytes(record.sizeBytes)),
                    ),
                    _CloudRow(:final candidate) => ListTile(
                      dense: true,
                      title: Text(
                        units.formatDateTime(candidate.timestamp, l10n: l10n),
                      ),
                      subtitle: Text(_source(context, candidate.ownership)),
                      // An unknown size is left blank, never "0 B".
                      trailing: switch (candidate.file.sizeBytes) {
                        final size? => Text(formatBytes(size)),
                        null => null,
                      },
                    ),
                  },
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.backup_retention_confirm_action(count)),
        ),
      ],
    );
  }

  /// Where this device's backup [r] is kept, all of which goes with it, or
  /// null for an old record that names neither copy. A copy in another
  /// account goes too, so it counts as a cloud copy (PR #5305 review).
  String? _where(BuildContext context, BackupRecord r) {
    final l10n = context.l10n;
    final onDevice = r.localPath != null;
    final inCloud = r.cloudFileId != null || r.extraCloudCopies.isNotEmpty;
    if (onDevice && inCloud) return l10n.backup_retention_where_deviceAndCloud;
    if (onDevice) return l10n.backup_retention_where_device;
    if (inCloud) return l10n.backup_retention_where_cloud;
    return null;
  }

  String _source(BuildContext context, BackupOwnership ownership) =>
      switch (ownership) {
        BackupOwnership.thisDevice =>
          context.l10n.backup_retention_source_thisDevice,
        BackupOwnership.otherDevice =>
          context.l10n.backup_retention_source_anotherDevice,
        BackupOwnership.unattributed =>
          context.l10n.backup_retention_source_unknown,
      };
}
