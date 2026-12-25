// Adapted from plan
// `docs/design/plans/2026-04-28-media-source-extension-phase3c.md`
// Task 7. Deviations from the plan code:
//
// - The plan's [ManifestSubscription] is presumed to expose a `copyWith`
//   method (line 2293 explicitly notes the agent should adapt). The real
//   Phase 3b entity is an [Equatable] value type with no `copyWith`. We
//   call the repository's narrowly-scoped methods directly:
//     - `setActive(id, bool)` for the toggle.
//     - `deleteById(id)` for Delete.
//     - `updateUrlAndDisplayName(id, manifestUrl: ..., displayName: ...)`
//       — a Phase 3c seam added alongside this card (mirrors Task 6's
//       `NetworkCredentialsService.updateDisplayName` precedent).
// - The plan's "Poll now" calls `poller.pollNow(subscriptionId)` and
//   surfaces an `added / changed / removed` count in a snackbar. The
//   real [SubscriptionPoller] has no per-subscription entry point; we
//   add `pollNow(subscriptionId, now)` returning `Future<bool>` as a
//   second Phase 3c seam. The card surfaces a single
//   "Poll triggered" / "Poll failed" toast — the per-row state row is
//   what carries the success/failure detail (next poll-time, last error)
//   and the [manifestSubscriptionsProvider] re-renders after invalidation.
// - `subscriptionPollerProvider` lives in `media_resolver_providers.dart`,
//   not `network_sources_providers.dart`. Imported from there.
// - `clock.now()` is used for the test-friendly "now" in poll calls so
//   `package:fake_async` can drive the timing in future integration
//   tests. The current widget tests don't exercise `fakeAsync`; they
//   only check that the call happens.
// - Subtitle composition mirrors Task 6's `_relativeFromMillis` style:
//   short, human-readable, joined with a separator. We surface
//   `lastError` (when set) so the user can see "why isn't this polling?"
//   without drilling further.
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/media/data/parsers/manifest_format.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/network_sources_providers.dart';
import 'package:submersion/features/media/presentation/widgets/poll_interval_options.dart';
import 'package:submersion/features/media/presentation/widgets/share_password_flow.dart';
import 'package:submersion/features/media/presentation/widgets/synology_password_dialog.dart';
import 'package:submersion/features/media/presentation/widgets/synology_photos_logo.dart';
import 'package:submersion/features/settings/domain/data_health/feature_health.dart';
import 'package:submersion/features/settings/presentation/widgets/data_health/health_symbol.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Which subscriptions a [ManifestSubscriptionCard] lists: shared Synology
/// Photos albums have a page of their own (issue #5984), and Network
/// sources lists the other feeds.
enum SubscriptionListKind { feeds, synologyAlbums }

/// Whether [sub] reads a shared Synology Photos album, recognised by the
/// shape of its link: nothing stored says so, so older app versions list it
/// with the feeds as before.
bool isSynologySubscription(ManifestSubscription sub) =>
    SynologyShareLink.tryParseShareUrl(sub.manifestUrl) != null;

/// Settings -> Network Sources -> Manifest subscriptions card, and the list
/// of shared albums on the Synology Photos page ([kind]).
///
/// Lists `media_subscriptions` rows joined with their per-device
/// `media_subscription_state`. Per row:
/// - Display name (or manifest URL if no display name) + format chip
/// - Last poll status / next poll time / last error (subtitle)
/// - `isActive` toggle (trailing switch)
/// - Action menu (Poll now, Edit, Delete)
class ManifestSubscriptionCard extends ConsumerWidget {
  const ManifestSubscriptionCard({
    super.key,
    this.kind = SubscriptionListKind.feeds,
  });

  final SubscriptionListKind kind;

  bool get _albums => kind == SubscriptionListKind.synologyAlbums;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncSubs = ref
        .watch(manifestSubscriptionsProvider)
        .whenData(
          (all) => [
            for (final s in all)
              if (isSynologySubscription(s) == _albums) s,
          ],
        );
    final l10n = context.l10n;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              _albums
                  ? l10n.settings_synology_albumsTitle
                  : l10n.media_manifest_cardTitle,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          asyncSubs.when(
            data: (subs) => subs.isEmpty
                ? ListTile(
                    leading: _albums
                        ? const SynologyPhotosLogo()
                        : const Icon(Icons.feed_outlined),
                    title: Text(
                      _albums
                          ? l10n.settings_synology_emptyTitle
                          : l10n.media_manifest_emptyTitle,
                    ),
                    subtitle: Text(
                      _albums
                          ? l10n.settings_synology_emptySubtitle
                          : l10n.media_manifest_emptySubtitle,
                    ),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < subs.length; i++) ...[
                        _SubscriptionTile(sub: subs[i]),
                        if (i < subs.length - 1) const Divider(height: 1),
                      ],
                    ],
                  ),
            loading: () =>
                ListTile(title: Text(context.l10n.media_manifest_loading)),
            error: (e, _) => ListTile(
              leading: const Icon(Icons.error_outline),
              title: Text(context.l10n.media_manifest_loadError),
              subtitle: Text('$e'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SubscriptionTile extends ConsumerWidget {
  const _SubscriptionTile({required this.sub});
  final ManifestSubscription sub;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A failing subscription carries the same mark the data health puts on
    // the rows leading here, so the one that needs the diver is found.
    final failing = sub.lastError != null && sub.lastError!.isNotEmpty;
    final album = isSynologySubscription(sub);
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      leading: failing
          ? const HealthSymbol(
              key: Key('manifestSubscriptionFailing'),
              level: HealthLevel.attention,
              size: 24,
            )
          : album
          ? const SynologyPhotosLogo()
          : const Icon(Icons.feed_outlined),
      title: Row(
        children: [
          Expanded(
            child: Text(
              sub.displayName ?? sub.manifestUrl,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // A shared album is stored as JSON only for older versions'
          // sake; the format says nothing to the diver.
          if (!album) ...[
            const SizedBox(width: 8),
            _FormatChip(format: sub.format),
          ],
        ],
      ),
      subtitle: Text(
        _subtitle(context.l10n),
        style: failing ? TextStyle(color: colors.error) : null,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: sub.isActive,
            onChanged: (v) => _setActive(context, ref, v),
          ),
          PopupMenuButton<_SubAction>(
            tooltip: context.l10n.common_action_more,
            onSelected: (a) => _handle(context, ref, a),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: _SubAction.poll,
                child: Text(context.l10n.media_manifest_actionPollNow),
              ),
              PopupMenuItem(
                value: _SubAction.edit,
                child: Text(context.l10n.common_action_edit),
              ),
              PopupMenuItem(
                value: _SubAction.delete,
                child: Text(context.l10n.common_action_delete),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _subtitle(AppLocalizations l10n) {
    final parts = <String>[];
    if (sub.lastError != null && sub.lastError!.isNotEmpty) {
      parts.add(
        l10n.media_manifest_lastError(localizedPollError(l10n, sub.lastError!)),
      );
    } else if (sub.lastPolledAt != null) {
      parts.add(
        l10n.media_manifest_lastPolled(_relative(l10n, sub.lastPolledAt!)),
      );
    } else {
      parts.add(l10n.media_manifest_neverPolled);
    }
    if (sub.nextPollAt != null) {
      parts.add(
        l10n.media_manifest_nextPoll(_nextRelative(l10n, sub.nextPollAt!)),
      );
    }
    return parts.join('  -  ');
  }

  Future<void> _setActive(BuildContext context, WidgetRef ref, bool v) async {
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(manifestSubscriptionRepositoryProvider);
    try {
      await repo.setActive(sub.id, v);
      if (!context.mounted) return;
      ref.invalidate(manifestSubscriptionsProvider);
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(context.l10n.media_manifest_updateError('$e'))),
      );
    }
  }

  Future<void> _handle(
    BuildContext context,
    WidgetRef ref,
    _SubAction action,
  ) async {
    switch (action) {
      case _SubAction.poll:
        await _pollNow(context, ref);
      case _SubAction.edit:
        await _showEditDialog(context, ref);
      case _SubAction.delete:
        await _confirmAndDelete(context, ref);
    }
  }

  Future<void> _pollNow(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final poller = ref.read(subscriptionPollerProvider);
    final label = sub.displayName ?? sub.manifestUrl;
    final l10n = context.l10n;
    try {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.media_manifest_polling(label))),
      );
      var polled = await poller.pollNow(sub.id, clock.now().toUtc());
      if (!context.mounted) return;
      polled = await _askForSharePassword(context, ref, polled: polled);
      if (!context.mounted) return;
      // pollNow records a failed poll rather than throwing, so "Polled" alone
      // would report a broken feed as fine. The recorded error says what
      // went wrong.
      final error = polled
          ? (await ref
                    .read(manifestSubscriptionRepositoryProvider)
                    .getById(sub.id))
                ?.lastError
          : null;
      if (!context.mounted) return;
      ref.invalidate(manifestSubscriptionsProvider);
      messenger.hideCurrentSnackBar();
      if (error != null && error.isNotEmpty) {
        final colors = Theme.of(context).colorScheme;
        messenger.showSnackBar(
          SnackBar(
            key: const Key('manifestPollErrorSnackBar'),
            backgroundColor: colors.errorContainer,
            duration: const Duration(seconds: 10),
            content: Text(
              '$label: '
              '${l10n.media_manifest_pollError(localizedPollError(l10n, error))}',
              style: TextStyle(color: colors.onErrorContainer),
            ),
          ),
        );
        return;
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            polled
                ? l10n.media_manifest_polled(label)
                : l10n.media_manifest_notFound,
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      // In place of the "Polling" message, not queued behind it.
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.media_manifest_pollError('$e'))),
        );
    }
  }

  /// After a poll of a Synology Photos share that failed for want of a
  /// password (none saved, or the saved one refused), asks for it, saves it
  /// for the share and polls again, until the poll gets past the password or
  /// the user cancels. Returns what the last poll returned.
  Future<bool> _askForSharePassword(
    BuildContext context,
    WidgetRef ref, {
    required bool polled,
  }) {
    // Feeds that are no share never want one; skip the read.
    if (SynologyShareLink.tryParseShareUrl(sub.manifestUrl) == null) {
      return Future.value(polled);
    }
    return resolveSharePassword(
      context,
      ref,
      subscriptionId: sub.id,
      polled: polled,
    );
  }

  Future<void> _confirmAndDelete(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.l10n.media_manifest_deleteTitle(
            sub.displayName ?? sub.manifestUrl,
          ),
        ),
        content: Text(dialogContext.l10n.media_manifest_deleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(dialogContext.l10n.common_action_delete),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!context.mounted) return;
    // Read before the delete: it refreshes the list, which can take this
    // tile away, and its ref with it, before the delete returns.
    final subscriptions = ref.read(manifestSubscriptionRepositoryProvider);
    final poller = isSynologySubscription(sub)
        ? ref.read(subscriptionPollerProvider)
        : null;
    try {
      await subscriptions.deleteById(sub.id);
      // The other albums of the NAS take over the photos they still list
      // (issue #5983), now rather than at their next poll.
      if (poller != null) {
        unawaited(
          poller.pollOtherAlbumsOnNas(
            sub.manifestUrl,
            clock.now().toUtc(),
            exceptSubscriptionId: sub.id,
          ),
        );
      }
      if (!context.mounted) return;
      ref.invalidate(manifestSubscriptionsProvider);
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(context.l10n.media_manifest_deleteError('$e'))),
      );
    }
  }

  Future<void> _showEditDialog(BuildContext context, WidgetRef ref) async {
    final urlController = TextEditingController(text: sub.manifestUrl);
    final nameController = TextEditingController(text: sub.displayName ?? '');
    var interval = sub.pollIntervalSeconds;
    final intervals = pollIntervalOptionsIncluding(sub.pollIntervalSeconds);
    // An album is listed and read by its share link: any other link would
    // take it off the Synology Photos page and never load.
    final album = isSynologySubscription(sub);
    String? linkError;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          scrollable: true,
          title: Text(dialogContext.l10n.media_manifest_editTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: urlController,
                decoration: InputDecoration(
                  labelText: dialogContext.l10n.media_manifest_urlLabel,
                  errorText: linkError,
                  errorMaxLines: 4,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: nameController,
                decoration: InputDecoration(
                  labelText: dialogContext.l10n.common_label_displayName,
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                key: const Key('manifestSubscriptionInterval'),
                initialValue: interval,
                decoration: InputDecoration(
                  labelText: context.l10n.media_pollInterval_checkEvery,
                ),
                items: [
                  for (final option in intervals)
                    DropdownMenuItem(
                      value: option.seconds,
                      child: Text(option.label(context.l10n)),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) interval = v;
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(dialogContext.l10n.common_action_cancel),
            ),
            FilledButton(
              onPressed: () {
                final link = urlController.text.trim();
                if (album && SynologyShareLink.tryParseShareUrl(link) == null) {
                  setDialogState(
                    () => linkError =
                        dialogContext.l10n.media_synologyAdd_notAShare,
                  );
                  return;
                }
                Navigator.of(dialogContext).pop(true);
              },
              child: Text(dialogContext.l10n.common_action_save),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final repo = ref.read(manifestSubscriptionRepositoryProvider);
      await repo.updateUrlAndDisplayName(
        sub.id,
        manifestUrl: urlController.text.trim(),
        displayName: nameController.text.isEmpty ? null : nameController.text,
      );
      if (interval != sub.pollIntervalSeconds) {
        await repo.setPollInterval(sub.id, interval);
      }
      if (!context.mounted) return;
      ref.invalidate(manifestSubscriptionsProvider);
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(context.l10n.media_manifest_saveError('$e'))),
      );
    }
  }
}

class _FormatChip extends StatelessWidget {
  const _FormatChip({required this.format});
  final ManifestFormat format;
  @override
  Widget build(BuildContext context) {
    return Chip(
      label: Text(format.name.toUpperCase()),
      visualDensity: VisualDensity.compact,
      labelStyle: Theme.of(context).textTheme.labelSmall,
    );
  }
}

enum _SubAction { poll, edit, delete }

/// Short relative-past formatter ("5m ago", "2h ago"). Matches the format
/// produced by Task 6's `_relativeFromMillis` helper. Uses `clock.now()`
/// so `package:fake_async` can drive the time in tests.
String _relative(AppLocalizations l10n, DateTime when) {
  final diff = clock.now().toUtc().difference(when.toUtc());
  if (diff.inMinutes < 1) return l10n.common_relativeTime_justNow;
  if (diff.inHours < 1) {
    return l10n.common_relativeTime_minutesAgo(diff.inMinutes);
  }
  if (diff.inDays < 1) {
    return l10n.common_relativeTime_hoursAgo(diff.inHours);
  }
  if (diff.inDays < 30) {
    return l10n.common_relativeTime_daysAgo(diff.inDays);
  }
  return l10n.common_relativeTime_monthsAgo((diff.inDays / 30).floor());
}

/// Short relative-future formatter ("in 5m", "in 2h"). Returns "overdue"
/// when the target is in the past — the scheduler will pick that row up
/// on the next periodic cycle.
String _nextRelative(AppLocalizations l10n, DateTime when) {
  final diff = when.toUtc().difference(clock.now().toUtc());
  if (diff.isNegative) return l10n.common_relativeTime_overdue;
  if (diff.inMinutes < 1) return l10n.common_relativeTime_inLessThanMinute;
  if (diff.inHours < 1) {
    return l10n.common_relativeTime_inMinutes(diff.inMinutes);
  }
  if (diff.inDays < 1) {
    return l10n.common_relativeTime_inHours(diff.inHours);
  }
  return l10n.common_relativeTime_inDays(diff.inDays);
}
