import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/accounts/account_group.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_location.dart';
import 'package:submersion/core/services/accounts/account_provider_adapter.dart';
import 'package:submersion/core/services/accounts/account_usage_service.dart';
import 'package:submersion/core/services/accounts/adapters/s3_account_adapter.dart';
import 'package:submersion/core/services/accounts/adapters/webdav_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/core/services/cloud_storage/icloud_native_service.dart';
import 'package:submersion/core/services/media_store/media_store_attach_state.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/settings/presentation/providers/pending_setup_items_provider.dart';
import 'package:submersion/features/shared_library/presentation/providers/shared_library_providers.dart';

/// The account roster with per-device sign-in status. Statuses are derived
/// live (keychain probe / session check); invalidate after any
/// connect/disconnect elsewhere.
final connectedAccountsWithStatusProvider =
    FutureProvider.autoDispose<List<(domain.ConnectedAccount, AccountStatus)>>(
      (ref) => _withStatus(ref, null),
      retry: _noRetry,
    );

/// [connectedAccountsWithStatusProvider] for the kinds an [accountKindsKey]
/// names: a page that lists only own servers probes no Google session.
final connectedAccountsOfKindsWithStatusProvider = FutureProvider.autoDispose
    .family<List<(domain.ConnectedAccount, AccountStatus)>, String>(
      (ref, kindsKey) => _withStatus(ref, _kindsOf(kindsKey)),
      retry: _noRetry,
    );

/// A stable family key for a set of kinds.
String accountKindsKey(Set<AccountKind> kinds) =>
    (kinds.map((k) => k.name).toList()..sort()).join(',');

Set<AccountKind> _kindsOf(String key) => {
  for (final name in key.split(','))
    ?AccountKind.values.where((k) => k.name == name).firstOrNull,
};

Future<List<(domain.ConnectedAccount, AccountStatus)>> _withStatus(
  Ref ref,
  Set<AccountKind>? kinds,
) async {
  final repository = ref.watch(connectedAccountsRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchAccountsChanges());
  // Before the first await: a read nothing holds is disposed while it waits,
  // and a disposed Ref throws (issue #3780).
  final registry = ref.watch(accountProviderRegistryProvider);
  final accounts = [
    for (final a in await repository.getAll())
      if (kinds == null || kinds.contains(a.kind)) a,
  ];
  // Status probes hit the keychain / provider sessions: run them
  // concurrently so one slow probe cannot serialize the page load.
  return Future.wait([
    for (final account in accounts)
      () async {
        final adapter = registry.capabilityFor<AccountProviderAdapter>(
          account.kind,
        );
        return (
          account,
          adapter == null
              ? AccountStatus.unavailable
              : await adapter.status(account),
        );
      }(),
  ]);
}

/// What each account is used for on this device (issue #3388), from the
/// same [AccountUsageService] the pending-setup card routes with.
final connectedAccountUsageProvider =
    FutureProvider.autoDispose<AccountUsageSnapshot>((ref) async {
      // Re-read on any change to what the usages come from, the page stays
      // mounted under the Settings routes that make those changes: shared
      // libraries (table updates), the sync selection (setSyncAccount and
      // setCloudProvider notify the sync event bus) and the media store
      // attachment (every attach change fires markerMismatchChanges).
      final libraries = ref.watch(sharedLibraryStoreProvider);
      // The backup copy's account is a device preference, read with the
      // others; choosing or turning off the copy re-reads the usages.
      ref.watch(
        backupSettingsProvider.select(
          (s) => (s.cloudBackupEnabled, s.copyAccountId),
        ),
      );
      ref
        ..invalidateSelfWhen(libraries.watchLibraries())
        ..invalidateSelfWhen(SyncEventBus.changes)
        ..invalidateSelfWhen(MediaStoreAttachState.markerMismatchChanges);
      return AccountUsageService(
        attachState: MediaStoreAttachState(
          prefs: ref.watch(sharedPreferencesProvider),
        ),
        libraries: libraries,
        backupPreferences: ref.watch(backupPreferencesProvider),
      ).load();
    }, retry: _noRetry);

/// The diver's accounts: roster rows grouped by server, each with its
/// sign-in state and what it is used for on this device (issue #3482).
///
/// Probes every row (keychain, provider sessions), so only the pages that
/// show accounts read it. The Settings > Data page does only while a cloud
/// copy is missing, to tell whether its account needs a sign-in.
final accountGroupsProvider = FutureProvider.autoDispose<List<AccountGroup>>(
  (ref) => _groups(ref, ref.watch(connectedAccountsWithStatusProvider.future)),
  retry: _noRetry,
);

/// [accountGroupsProvider] for the kinds an [accountKindsKey] names (the
/// shared library pages list own servers only).
final accountGroupsOfKindsProvider = FutureProvider.autoDispose
    .family<List<AccountGroup>, String>(
      (ref, kindsKey) => _groups(
        ref,
        ref.watch(connectedAccountsOfKindsWithStatusProvider(kindsKey).future),
      ),
      retry: _noRetry,
    );

Future<List<AccountGroup>> _groups(
  Ref ref,
  Future<List<(domain.ConnectedAccount, AccountStatus)>> statuses,
) async {
  // The usage read starts with the status probes, not after them. A failed
  // usage read still lists the accounts; they say their usage is unknown,
  // and a sign-out asks first as it always has.
  final usageRead = ref
      .watch(connectedAccountUsageProvider.future)
      .then<AccountUsageSnapshot?>((u) => u, onError: (Object _) => null);
  final registry = ref.watch(accountProviderRegistryProvider);
  final withStatus = await statuses;
  final usage = await usageRead;
  final s3 = registry.capabilityFor<S3AccountAdapter>(AccountKind.s3);
  final webdav = registry.capabilityFor<WebDavAccountAdapter>(
    AccountKind.webdav,
  );
  // Rows the roster cannot place yet: this device's own stored config tells
  // which server they are on.
  final local = <String, AccountLocation>{};
  await Future.wait([
    for (final (account, _) in withStatus)
      if (account.location == null)
        () async {
          final location = switch (account.kind) {
            AccountKind.s3 => switch (await s3?.loadConfig(account)) {
              final c? => S3AccountLocation.fromConfig(c),
              null => null,
            },
            AccountKind.webdav => switch (await webdav?.loadConfig(account)) {
              final c? => WebDavAccountLocation.fromConfig(c),
              null => null,
            },
            _ => null,
          };
          if (location != null) local[account.id] = location;
        }(),
  ]);
  return groupAccounts(
    rows: [for (final (account, _) in withStatus) account],
    statusById: {
      for (final (account, status) in withStatus) account.id: status,
    },
    localLocationById: local,
    usagesOf: usage?.usagesOf ?? (_) => const [],
    usagesKnown: usage != null,
  );
}

/// Recomputes everything that shows an account's state, after a change the
/// database does not tick for (a keychain write: a sign-in, a sign-out, a
/// switch). Takes `container.invalidate` or `ref.invalidate`, so pages,
/// sheets and helpers share the one list.
void refreshAccountState(void Function(ProviderOrFamily provider) invalidate) {
  invalidate(connectedAccountsWithStatusProvider);
  invalidate(connectedAccountsOfKindsWithStatusProvider);
  invalidate(connectedAccountUsageProvider);
  invalidate(accountGroupsProvider);
  invalidate(accountGroupsOfKindsProvider);
  invalidate(pendingSetupItemsProvider);
  refreshImmichState(invalidate);
}

/// No automatic retry for the account providers: Riverpod retries a thrown
/// Exception (a keychain PlatformException) with backoff for about 38 s,
/// keeping `.future` pending, so the pages and the sheet would spin and the
/// failed-usage fallback would never run. A failure shows at once; the next
/// roster or sync tick reads again.
Duration? _noRetry(int _, Object _) => null;

/// A kind the diver can add here, in the order the account sheet lists them
/// (spec section 7.4). S3 and WebDAV are one entry, "My own server"; a Git
/// repository has its own, since its setup differs (branch, token help, the
/// public-repository check).
enum AccountKindOffer { icloud, googleDrive, dropbox, ownServer, git }

/// The kinds this platform and build can sign in to, gated exactly as the
/// sync page gates its providers today.
///
/// Null while a check that could add a kind is still running. A list shown
/// before then grew a row once the check answered, which moved every row
/// below it: a tap aimed at My own server opened Dropbox (issue #4612). A
/// check that fails settles as "not offered". A chooser that cannot show the
/// pending kinds anyway reads [accountKindOfferChecksProvider] instead.
final offerableAccountKindsProvider =
    Provider.autoDispose<List<AccountKindOffer>?>((ref) {
      final checks = ref.watch(accountKindOfferChecksProvider);
      return checks.pending.isEmpty ? checks.offers : null;
    });

/// The kinds offered so far, and the kinds whose check is still running
/// (left out of [offers] until it answers).
typedef AccountKindOfferChecks = ({
  List<AccountKindOffer> offers,
  Set<AccountKindOffer> pending,
});

/// What [offerableAccountKindsProvider] is built from, for a chooser that
/// allows only some kinds: it waits only while a kind it shows is pending.
final accountKindOfferChecksProvider =
    Provider.autoDispose<AccountKindOfferChecks>((ref) {
      final caps = ref.watch(deviceCapabilitiesProvider);
      // Asked only where the kind could be offered, so a check that never
      // answers on another platform cannot hold the list back.
      final icloudCheck = caps.cloudICloud && ref.watch(isApplePlatformProvider)
          ? ref.watch(iCloudAvailabilityProvider)
          : null;
      final driveCheck = caps.cloudGoogleDrive
          ? ref.watch(googleDriveAvailableProvider)
          : null;
      bool pending(AsyncValue<Object?>? check) =>
          check != null && !check.hasValue && !check.hasError;
      final icloud = icloudCheck?.value;
      return (
        offers: [
          if (icloud != null && icloud != ICloudAvailability.unsupported)
            AccountKindOffer.icloud,
          if (driveCheck?.value ?? false) AccountKindOffer.googleDrive,
          if (ref.watch(dropboxConfiguredProvider)) AccountKindOffer.dropbox,
          AccountKindOffer.ownServer,
          if (caps.cloudGit) AccountKindOffer.git,
        ],
        pending: {
          if (pending(icloudCheck)) AccountKindOffer.icloud,
          if (pending(driveCheck)) AccountKindOffer.googleDrive,
        },
      );
    });

/// The kind an offer adds; own servers pick S3 or WebDAV in their form.
AccountKind? kindOfOffer(AccountKindOffer offer) => switch (offer) {
  AccountKindOffer.icloud => AccountKind.icloud,
  AccountKindOffer.googleDrive => AccountKind.googledrive,
  AccountKindOffer.dropbox => AccountKind.dropbox,
  AccountKindOffer.ownServer => null,
  AccountKindOffer.git => AccountKind.git,
};
