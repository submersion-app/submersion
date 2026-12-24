import 'dart:async';

import 'package:flutter/material.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart'
    show CloudProviderType;
import 'package:submersion/core/services/sync/library_moved.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/auto_update/presentation/providers/hosted_web_site_provider.dart';
import 'package:submersion/features/auto_update/presentation/providers/update_providers.dart';
import 'package:submersion/features/divers/data/repositories/diver_merge_repository.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/domain/data_health/feature_health.dart';
import 'package:submersion/features/settings/presentation/providers/data_health_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sign_in_again_providers.dart';
import 'package:submersion/features/settings/presentation/providers/storage_providers.dart'
    show StoragePlatformCapabilities, storagePlatformCapabilitiesProvider;
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/settings/presentation/pages/troubleshoot_sync_page.dart';
import 'package:submersion/features/settings/presentation/widgets/newer_schema_peer_banner.dart';
import 'package:submersion/features/settings/presentation/widgets/older_schema_peer_banner.dart';
import 'package:submersion/features/settings/presentation/widgets/read_failed_peer_banner.dart';
import 'package:submersion/features/settings/presentation/widgets/settings_pane_navigator.dart';
import 'package:submersion/features/settings/presentation/widgets/skipped_peer_banner.dart';
import 'package:submersion/features/settings/presentation/widgets/sync_now_action.dart';
import 'package:submersion/features/settings/presentation/widgets/sync/database_stopped_reload_button.dart';
import 'package:submersion/features/settings/presentation/widgets/sync/sync_account_switch.dart';
import 'package:submersion/features/settings/presentation/widgets/sync/nearby_devices_section.dart';
import 'package:submersion/features/settings/presentation/widgets/sync/sync_advanced_section.dart';
import 'package:submersion/features/settings/presentation/widgets/sync/sync_using_row.dart';
import 'package:submersion/features/settings/presentation/widgets/accounts/sign_in_again.dart';
import 'package:submersion/features/settings/presentation/widgets/accounts/sign_in_again_button.dart';
import 'package:submersion/features/settings/presentation/widgets/conflict_resolution_dialog.dart';
import 'package:submersion/features/settings/presentation/widgets/encryption_settings_section.dart';
import 'package:submersion/features/settings/presentation/widgets/web/web_sync_rows.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/settings/presentation/widgets/data_health/health_marked_title.dart';

part 'cloud_sync_page_banners.dart';

class CloudSyncPage extends ConsumerStatefulWidget {
  const CloudSyncPage({super.key});

  @override
  ConsumerState<CloudSyncPage> createState() => _CloudSyncPageState();
}

class _CloudSyncPageState extends ConsumerState<CloudSyncPage>
    with _SyncBanners {
  @override
  void initState() {
    super.initState();
    // Recompute on entry. SyncState's counts and cursor are otherwise only
    // written by a sync, so without this the page could report the state as of
    // whenever the notifier was built -- the stale reading behind issue #990.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(syncStateProvider.notifier).refreshState();
    });
  }

  @override
  Widget build(BuildContext context) {
    final syncState = ref.watch(syncStateProvider);
    final selectedProvider = ref.watch(selectedCloudProviderTypeProvider);
    // A persisted Google Drive selection must not enable Sync Now on a build
    // where Drive is unavailable (e.g. a desktop build without the OAuth
    // client compiled in): the account sheet offers no Google Drive there,
    // so an enabled Sync Now with no usable provider would be inconsistent.
    final googleDriveAvailable =
        ref.watch(googleDriveAvailableProvider).value ?? false;
    final selectionUsable =
        selectedProvider != CloudProviderType.googledrive ||
        googleDriveAvailable;
    final hasProvider = selectedProvider != null && selectionUsable;
    final isCustomFolderMode = ref.watch(
      isCloudSyncDisabledByCustomFolderProvider,
    );
    final behaviorSettings = ref.watch(syncBehaviorProvider);

    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.settings_sync_title)),
      body: ListView(
        children: [
          // Show banner when custom folder mode is active
          if (isCustomFolderMode)
            _buildCustomFolderBanner(
              context,
              ref.watch(storagePlatformCapabilitiesProvider),
            ),
          // Surface apparent duplicate diver profiles created across devices.
          if (offersLogbookChanges) ...[
            _buildDuplicateDiversBanner(context, ref),
            // The account sync uses, first, as on every feature page.
            const SyncUsingRow(),
          ],
          _buildSyncStatusCard(context, ref, syncState),
          const Divider(),
          _buildSyncActions(context, ref, syncState, hasProvider),
          if (syncState.conflicts > 0 && offersLogbookChanges) ...[
            const Divider(),
            _buildConflictsSection(context, ref, syncState),
          ],
          const Divider(),
          SwitchListTile(
            key: const Key('sync-keep-in-step'),
            title: HealthMarkedTitle(
              title: Text(context.l10n.settings_sync_keepInStep),
              feature: DataFeature.sync,
              reasons: const {HealthReason.syncAutoOff},
            ),
            subtitle: Text(context.l10n.settings_cloudSync_autoSync_subtitle),
            value: behaviorSettings.autoSyncEnabled,
            onChanged: isCustomFolderMode
                ? null
                : (value) => ref
                      .read(syncBehaviorProvider.notifier)
                      .setAutoSyncEnabled(value),
          ),
          const Divider(),
          // A browser's own rows: where its database lives, the remember
          // switch, Forget this device (issue #4121).
          if (ref.watch(deviceCapabilitiesProvider).isBrowser) ...[
            const WebSyncRows(),
            const Divider(),
          ],
          // Device-to-device sync over Bluetooth, beside the cloud account
          // rather than instead of it (issue #3731); not in a browser.
          if (ref.watch(deviceCapabilitiesProvider).nearby) ...[
            const NearbyDevicesSection(),
            const Divider(),
          ],
          // Encryption, the library's devices and Troubleshoot all change
          // what is in the store.
          if (offersLogbookChanges)
            SyncAdvancedSection(hasProvider: hasProvider),
        ],
      ),
    );
  }

  Widget _buildSyncStatusCard(
    BuildContext context,
    WidgetRef ref,
    SyncState syncState,
  ) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    // From health, not the status: after a restart the status starts as idle
    // while the sign-in problem is still there.
    final needsSignIn =
        ref.watch(syncHealthProvider).reason == HealthReason.syncSignedOut &&
        syncState.status != SyncStatus.syncing;
    final signInGroup = needsSignIn
        ? ref.watch(signInAgainGroupProvider(DataFeature.sync)).value
        : null;
    final title = needsSignIn
        ? l10n.settings_cloudSync_status_signInNeeded
        : _getStatusTitle(l10n, syncState.status);
    final message = signInGroup != null
        ? l10n.settings_cloudSync_signInNeeded_message(signInGroup.label)
        : syncState.message;
    final opensTroubleshoot =
        offersLogbookChanges &&
        (needsSignIn || syncState.status == SyncStatus.error);

    return Semantics(
      label: [
        title,
        if (syncState.lastSync != null)
          l10n.settings_cloudSync_lastSynced(
            _formatDateTime(l10n, syncState.lastSync!),
          ),
        if (syncState.pendingChanges > 0)
          l10n.settings_cloudSync_pendingChanges(syncState.pendingChanges),
      ].join(', '),
      liveRegion: syncState.status == SyncStatus.syncing,
      child: Card(
        margin: const EdgeInsets.all(16),
        // On an error, the whole card is a shortcut into Troubleshoot Sync so a
        // stuck user finds the way out where the error is shown (issue #509).
        child: InkWell(
          onTap: opensTroubleshoot
              ? () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const TroubleshootSyncPage(),
                  ),
                )
              : null,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ExcludeSemantics(child: _buildStatusIcon(syncState.status)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // The card holds what sync is doing; the mark says
                          // what needs the diver (#4561).
                          HealthMarkedTitle(
                            title: Text(
                              title,
                              style: theme.textTheme.titleMedium,
                            ),
                            feature: DataFeature.sync,
                            reasons: const {
                              HealthReason.syncSignedOut,
                              HealthReason.syncNeedsPassphrase,
                              HealthReason.syncAwaitingAdoption,
                              HealthReason.syncFailed,
                              HealthReason.syncOffline,
                              HealthReason.syncNeverSynced,
                              HealthReason.syncPeersHeld,
                            },
                          ),
                          if (message != null)
                            Text(message, style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                    if (opensTroubleshoot) const Icon(Icons.chevron_right),
                  ],
                ),
                if (needsSignIn)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: SignInAgainButton(
                        feature: DataFeature.sync,
                        filled: true,
                        onPressed: (group) => signInAgain(context, ref, group),
                      ),
                    ),
                  ),
                // The card's way out when the browser database broke: a
                // retry or Troubleshoot runs in the same broken page (#5174).
                const DatabaseStoppedReloadButton(),
                if (syncState.status == SyncStatus.syncing &&
                    syncState.progress != null) ...[
                  const SizedBox(height: 16),
                  Semantics(
                    label: l10n.settings_cloudSync_syncProgressPercent(
                      (syncState.progress! * 100).toStringAsFixed(0),
                    ),
                    child: LinearProgressIndicator(value: syncState.progress),
                  ),
                ],
                if (syncState.lastSync != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    l10n.settings_cloudSync_lastSynced(
                      _formatDateTime(l10n, syncState.lastSync!),
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (syncState.pendingChanges > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    l10n.settings_cloudSync_pendingChanges(
                      syncState.pendingChanges,
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusIcon(SyncStatus status) {
    switch (status) {
      case SyncStatus.idle:
        return const Icon(Icons.cloud_outlined, size: 32);
      case SyncStatus.syncing:
        return const SizedBox(
          width: 32,
          height: 32,
          child: CircularProgressIndicator(strokeWidth: 2),
        );
      // Shapes only: the health mark is the page's one status colour
      // (#4561).
      case SyncStatus.success:
        return const Icon(Icons.cloud_done, size: 32);
      case SyncStatus.error:
        return const Icon(Icons.cloud_off, size: 32);
      case SyncStatus.hasConflicts:
        return const Icon(Icons.warning, size: 32);
    }
  }

  String _getStatusTitle(AppLocalizations l10n, SyncStatus status) {
    switch (status) {
      case SyncStatus.idle:
        return l10n.settings_cloudSync_status_readyToSync;
      case SyncStatus.syncing:
        return l10n.settings_cloudSync_status_syncing;
      case SyncStatus.success:
        return l10n.settings_cloudSync_status_syncComplete;
      case SyncStatus.error:
        return l10n.settings_cloudSync_status_syncError;
      case SyncStatus.hasConflicts:
        return l10n.settings_cloudSync_status_conflictsDetected;
    }
  }

  Widget _buildSyncActions(
    BuildContext context,
    WidgetRef ref,
    SyncState syncState,
    bool hasProvider,
  ) {
    final isSyncing = syncState.status == SyncStatus.syncing;
    final selectedProvider = ref.watch(selectedCloudProviderTypeProvider);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (syncState.replaceAwaitingAdoption && offersLogbookChanges)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(
                        Icons.restore_page_outlined,
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          context.l10n.settings_cloudSync_replace_banner(
                            syncState.replaceMarker?.displayName ?? '?',
                          ),
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (syncState.needsPassphrase)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                color: Theme.of(context).colorScheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.lock_outline,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSecondaryContainer,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              context
                                  .l10n
                                  .settings_cloudSync_encryption_statusLockedSubtitle,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      FilledButton.tonal(
                        onPressed: () => runEncryptionUnlockFlow(context, ref),
                        child: Text(
                          context
                              .l10n
                              .settings_cloudSync_encryption_enterPassphrase,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (syncState.firstSyncAwaitingConfirmation)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                color: Theme.of(context).colorScheme.tertiaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        color: Theme.of(
                          context,
                        ).colorScheme.onTertiaryContainer,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          context.l10n.settings_cloudSync_firstSync_banner,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          SkippedPeerBanner(peers: syncState.skippedPeerLabels),
          NewerSchemaPeerBanner(
            peers: syncState.newerSchemaPeerLabels,
            releaseChannel: ref.watch(releaseChannelProvider),
            // A browser has no update channel; the banner advises for the
            // page instead (#4481).
            webSite: ref.watch(deviceCapabilitiesProvider).isBrowser
                ? ref.watch(hostedWebSiteProvider)
                : null,
          ),
          OlderSchemaPeerBanner(peers: syncState.olderSchemaPeerLabels),
          ReadFailedPeerBanner(peers: syncState.readFailedPeerLabels),
          if (syncState.movedMarker != null)
            _buildMovedBanner(context, ref, syncState.movedMarker!),
          // Not while sync is back on that kind: the delete reaches the kind's
          // one settings instance, which then points at the account sync
          // uses now, not the one left.
          if (syncState.cleanupOldBackendProviderId != null &&
              syncState.cleanupOldBackendProviderId != selectedProvider?.name)
            _buildCleanupOfferBanner(
              context,
              ref,
              syncState.cleanupOldBackendProviderId!,
            ),
          FilledButton.icon(
            onPressed: isSyncing || !hasProvider
                ? null
                : () => _onSyncNowPressed(context, ref),
            icon: isSyncing
                ? const ExcludeSemantics(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : const Icon(Icons.sync),
            label: Text(
              isSyncing
                  ? context.l10n.settings_cloudSync_status_syncing
                  : context.l10n.settings_cloudSync_syncNow,
            ),
          ),
          if (!hasProvider)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                context.l10n.settings_cloudSync_selectProviderHint,
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildConflictsSection(
    BuildContext context,
    WidgetRef ref,
    SyncState syncState,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.warning, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: HealthMarkedTitle(
                  title: Text(
                    context.l10n.settings_cloudSync_header_conflicts(
                      syncState.conflicts,
                    ),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  feature: DataFeature.sync,
                  reasons: const {HealthReason.syncConflicts},
                ),
              ),
            ],
          ),
        ),
        ListTile(
          leading: const Icon(Icons.merge_type),
          title: Text(context.l10n.settings_cloudSync_resolveConflicts),
          subtitle: Text(
            context.l10n.settings_cloudSync_conflictItems(syncState.conflicts),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _showConflictResolution(context, ref),
        ),
      ],
    );
  }

  Future<void> _showConflictResolution(
    BuildContext context,
    WidgetRef ref,
  ) async {
    await showDialog(
      context: context,
      builder: (context) => const ConflictResolutionDialog(),
    );
    // Refresh state after resolving conflicts
    ref.read(syncStateProvider.notifier).refreshState();
  }

  /// The gated sync flow lives in [runSyncNow]: the Home sync chip runs it too.
  Future<void> _onSyncNowPressed(BuildContext context, WidgetRef ref) =>
      runSyncNow(context, ref);

  String _formatDateTime(AppLocalizations l10n, DateTime dateTime) {
    final difference = DateTime.now().difference(dateTime);

    if (difference.inMinutes < 1) {
      return l10n.settings_cloudSync_time_justNow;
    } else if (difference.inHours < 1) {
      return l10n.settings_cloudSync_time_minutesAgo(difference.inMinutes);
    } else if (difference.inDays < 1) {
      return l10n.settings_cloudSync_time_hoursAgo(difference.inHours);
    } else if (difference.inDays < 7) {
      return l10n.settings_cloudSync_time_daysAgo(difference.inDays);
    } else {
      // watch, not read: both callers render this into the widget tree, so a
      // preference change while the page is open must repaint it.
      return ref.watch(unitFormatterProvider).formatDate(dateTime);
    }
  }
}
