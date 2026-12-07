import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/media_store/data/kept_copy_failures_repository.dart';
import 'package:submersion/features/media_store/presentation/providers/offline_copies_providers.dart';
import 'package:submersion/shared/widgets/tile_subtitle_action.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens the list of offline copies that could not be downloaded.
Future<void> showOfflineCopiesFailures(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => const OfflineCopiesFailuresSheet(),
    );

/// Each failed item with when it was taken, its file name and why, a Retry
/// per item and a Retry all (issue #5443).
class OfflineCopiesFailuresSheet extends ConsumerWidget {
  const OfflineCopiesFailuresSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final failures =
        ref.watch(offlineCopiesSummaryProvider).value?.failures ?? const [];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Spacing.s16,
                0,
                Spacing.s8,
                Spacing.s8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.settings_offline_failuresTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: () => _retry(ref, null),
                    child: Text(l10n.settings_offline_retryAll),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: failures.length,
                itemBuilder: (context, index) =>
                    _FailureTile(failure: failures[index]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Read before any await: the sheet may close while the retry is written,
/// and a disposed widget's ref cannot be read.
Future<void> _retry(WidgetRef ref, String? hash) async {
  final failures = ref.read(keptCopyFailuresRepositoryProvider);
  final keeperFuture = ref.read(offlineCopiesKeeperProvider.future);
  await (hash == null ? failures.retryAll() : failures.retry(hash));
  final keeper = await keeperFuture;
  if (keeper != null) unawaited(keeper.reconcile());
}

class _FailureTile extends ConsumerWidget {
  const _FailureTile({required this.failure});

  final KeptCopyFailure failure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final item = ref.watch(offlineFailureItemProvider(failure.mediaId)).value;
    final reason = switch (failure.kind) {
      KeptCopyErrorKind.notFound => l10n.settings_offline_errorNotFound,
      KeptCopyErrorKind.hashMismatch => l10n.settings_offline_errorHash,
      KeptCopyErrorKind.transient ||
      KeptCopyErrorKind.noSpace => l10n.settings_offline_errorTransient,
    };
    final taken = item?.takenAt;
    final name = item?.originalFilename ?? failure.contentHash;
    return ListTile(
      leading: const Icon(Icons.error_outline),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            taken == null
                ? reason
                : '${ref.watch(unitFormatterProvider).formatDate(taken)}, '
                      '$reason',
          ),
          TileSubtitleAction(
            label: l10n.settings_offline_retry,
            onPressed: () => _retry(ref, failure.contentHash),
          ),
        ],
      ),
    );
  }
}
