import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/providers/google_web_client_id_provider.dart';
import 'package:submersion/core/services/accounts/account_group.dart';
import 'package:submersion/core/services/accounts/account_identity.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_usage_service.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/dropbox/dropbox_auth_store.dart';
import 'package:submersion/core/services/cloud_storage/google_drive_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/icloud_native_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/backup/presentation/providers/backup_copy_providers.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/settings/presentation/providers/account_group_providers.dart';
import 'package:submersion/features/settings/presentation/pages/git_config_page.dart';
import 'package:submersion/features/settings/presentation/pages/immich_settings_page.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/accounts/own_server_form.dart';
import 'package:submersion/features/settings/presentation/widgets/cloud_provider_authenticate.dart';
import 'package:submersion/features/settings/presentation/widgets/dropbox_connect_dialog.dart';
import 'package:submersion/features/settings/presentation/widgets/google_web_client_id_dialog.dart';
import 'package:submersion/features/settings/presentation/widgets/sync/sync_account_switch.dart';
import 'package:submersion/features/settings/presentation/widgets/web/google_client_id_change.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/sheet_messenger_scope.dart';

final _log = LoggerService.forClass(OwnServerForm);

/// Whether this build can run [kind]'s sign-in at all: one with no Google
/// client, or no Dropbox app key, cannot, and offers none (the account page
/// applies the same rule to Sign in again). [read] is a container's or a
/// ref's.
Future<bool> canSignInOnThisBuild(
  T Function<T>(ProviderListenable<T>) read,
  AccountKind kind,
) async => switch (kind) {
  AccountKind.googledrive => await read(googleDriveAvailableProvider.future),
  AccountKind.dropbox => read(dropboxConfiguredProvider),
  _ => true,
};

/// Runs [group]'s own sign-in on this device ("Sign in again", spec section
/// 7.6): Google and Dropbox their OAuth flows, an own server its form with
/// only the secret to type. iCloud has none (the Apple ID manages it) and
/// returns false. True when the account is signed in afterwards.
///
/// With [expectedAccount], a Google or Dropbox sign-in to another account is
/// refused before anything of it is kept: false, with the account it was
/// handed to [onDifferentAccount] (issue #3811). For Dropbox,
/// [expectedAccountId] (its `account_id`) decides instead where the new
/// sign-in has one, since several Dropbox accounts can share an email; it
/// defaults to the id [group] has on record, [expectedAccount] to its email,
/// and a refusal no caller handles is shown in a dialog.
Future<bool> signInToGroup(
  BuildContext context,
  WidgetRef ref,
  AccountGroup group, {
  WebDavCheck? webdavCheck,
  String? expectedAccount,
  String? expectedAccountId,
  ValueChanged<String>? onDifferentAccount,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final bool ok;
  switch (group.kind) {
    case AccountKind.googledrive:
      ok = await _signInGoogle(
        context,
        ref,
        expectedAccount: expectedAccount,
        onDifferentAccount: onDifferentAccount,
      );
      if (ok) {
        await _recordIdentity(
          container,
          group.rows.first,
          AccountKind.googledrive,
        );
      }
    case AccountKind.dropbox:
      // The account's own id decides even for a caller that names none (the
      // account page, the chooser, Set up Photos): another workspace behind
      // the same email must not take over this account's connection. A
      // caller with no handler for the refusal has it shown here. Where no
      // id is on record yet (its old token was refused before one was read),
      // the account's email is checked instead.
      String? refused;
      ok = await _signInDropbox(
        context,
        group.rows.first.id,
        expectedAccount: expectedAccount ?? group.identifier,
        expectedAccountId: expectedAccountId ?? group.providerAccountId,
        onDifferentAccount: onDifferentAccount ?? (a) => refused = a,
      );
      final other = refused;
      if (other != null && context.mounted) {
        await _showRefusedAccount(
          context,
          expected: expectedAccount ?? group.identifier,
          signedIn: other,
        );
      }
      if (ok) {
        await _recordIdentity(container, group.rows.first, AccountKind.dropbox);
      }
    case AccountKind.s3 || AccountKind.webdav:
      ok =
          await showOwnServerPage(
            context,
            existing: group,
            webdavCheck: webdavCheck,
          ) !=
          null;
      // Sync reads the legacy settings, which only the switch rewrites; only
      // for the row this device already syncs through, never a server that
      // merely has a default sync folder.
      final syncRow = group.syncRowHere;
      if (ok && syncRow != null && context.mounted) {
        await switchSyncToRow(context, ref, syncRow);
      }
    case AccountKind.git:
      final saved = await showGitAccountPage(context, existing: group);
      // Another repository or branch is saved as another account: this one
      // still has no keys here, so it is not signed in, and the new one is
      // listed for the diver to pick.
      ok = saved != null && saved.id == group.rows.first.id;
      if (saved != null && !ok) _refresh(container);
      // As for an own server, only when this device syncs through it.
      final syncRow = group.syncRowHere;
      if (ok && syncRow != null && context.mounted) {
        await switchSyncToRow(context, ref, syncRow);
      }
    case AccountKind.immich:
      // Another user's key saves another account, as for Git.
      final saved = await showImmichSignInPage(
        context,
        serverUrl: group.rows.first.accountIdentifier,
      );
      ok = saved != null && saved.id == group.rows.first.id;
      if (saved != null && !ok) _refresh(container);
    case AccountKind.icloud || AccountKind.adobeLightroom:
      ok = false;
  }
  if (ok) {
    _refresh(container);
    await _clearBackupSignInNeed(container, group);
    await _refreshSyncAfterSignIn(container, group);
  }
  return ok;
}

/// The sentence that tells the diver the account they signed in to,
/// [signedIn], is not the one Submersion uses, [expected]. An account told
/// apart by its id can share the expected one's address, or be on record by
/// id alone: naming both would then read as the same account, or as an empty
/// name. A refused workspace account arrives as "address (Team)"
/// (DropboxAuthManager's mismatch label), so its address is compared on its
/// own: the team alone tells the two apart, and the sentence names it once.
String differentAccountBody(
  AppLocalizations l10n, {
  required String? expected,
  required String signedIn,
}) {
  final wanted = (expected ?? '').trim().toLowerCase();
  final got = signedIn.trim().toLowerCase();
  final indistinct =
      wanted.isEmpty || got == wanted || got.startsWith('$wanted (');
  return indistinct
      ? l10n.settings_accounts_differentAccount_otherAccountBody(signedIn)
      : l10n.settings_accounts_differentAccount_body(expected!, signedIn);
}

/// Tells the diver a sign-in was refused as another account, for a caller
/// with no handling of its own. A dialog, once the connect dialog has
/// closed: a snack bar would sit under a sheet the sign-in started from.
Future<void> _showRefusedAccount(
  BuildContext context, {
  required String? expected,
  required String signedIn,
}) {
  final l10n = context.l10n;
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.settings_accounts_differentAccount_title),
      content: Text(
        differentAccountBody(l10n, expected: expected, signedIn: signedIn),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(MaterialLocalizations.of(dialogContext).okButtonLabel),
        ),
      ],
    ),
  );
}

/// The stored reason a backup copy failed no longer holds once its account
/// is signed in, from wherever. Best effort: a sign-in has already succeeded,
/// and the next backup overwrites the flag anyway.
Future<void> _clearBackupSignInNeed(
  ProviderContainer container,
  AccountGroup group,
) async {
  try {
    // Before the target, which probes every account.
    if (!container.read(backupSettingsProvider).lastCloudCopyNeedsSignIn) {
      return;
    }
    final target = await readBackupCopyTarget(container);
    // By a row, not the key: signing in can regroup an own server.
    final rowId = group.rows.first.id;
    final copyRows = backupCopyGroupOf(target)?.rows ?? const [];
    if (!copyRows.any((r) => r.id == rowId)) return;
    await container
        .read(backupSettingsProvider.notifier)
        .clearCloudCopyNeedsSignIn();
  } catch (e, stack) {
    _log.warning(
      'Could not clear the backup sign-in flag',
      error: e,
      stackTrace: stack,
    );
  }
}

/// What sync knows about signing in, which Data health reads: the failure on
/// record (sync's provider holds only one) and whether it is signed in. Only
/// for sync's account: another's sign-in changes neither, and a refresh would
/// wipe whatever sync is showing. During a sync it runs too: the refresh
/// keeps a running sync's status and updates only what sign-in changed
/// (issue #5812), so a sync that fails on the old grant does not leave the
/// account reading as signed out.
Future<void> _refreshSyncAfterSignIn(
  ProviderContainer container,
  AccountGroup group,
) async {
  final usesSync =
      !group.usagesKnown ||
      group.usages.any((u) => u.kind == AccountUsageKind.databaseSync);
  if (!usesSync) return;
  try {
    await container
        .read(syncFailureProvider.notifier)
        .clearFor(container.read(cloudStorageProviderProvider)?.providerId);
  } catch (e, stack) {
    _log.warning(
      'Could not clear the sync failure',
      error: e,
      stackTrace: stack,
    );
  }
  await container.read(syncStateProvider.notifier).refreshState();
}

/// Adds an account of [offer]'s kind (the account sheet's "Add an account"):
/// signs in, then records the roster row. Returns the row, or null when the
/// diver cancelled or the sign-in failed.
Future<ConnectedAccount?> addAccountRow(
  BuildContext context,
  WidgetRef ref,
  AccountKindOffer offer, {
  Set<AccountKind> kinds = const {AccountKind.s3, AccountKind.webdav},
  WebDavCheck? webdavCheck,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = context.l10n;
  final accounts = ref.read(connectedAccountsRepositoryProvider);
  Future<ConnectedAccount> ensure(AccountKind kind, String label) => accounts
      .ensure(kind: kind, naturalKey: naturalKeyForKind(kind)!, label: label);

  ConnectedAccount? row;
  switch (offer) {
    case AccountKindOffer.googleDrive:
      if (await _signInGoogle(context, ref)) {
        row = await ensure(
          AccountKind.googledrive,
          l10n.settings_cloudSync_provider_googleDrive,
        );
        await _recordIdentity(container, row, AccountKind.googledrive);
      }
    case AccountKindOffer.dropbox:
      // Dropbox has one row (its id is fixed), so adding it again signs in
      // to the account that row already is: another account, even behind
      // the same email, must not take over its connection or its id. By the
      // id where the row has one, else by its email.
      final existing = await accounts.getById(
        accountIdFor(
          kind: AccountKind.dropbox,
          naturalKey: naturalKeyForKind(AccountKind.dropbox)!,
        ),
      );
      if (!context.mounted) return null;
      String? refused;
      final kept = await _connectDropbox(
        context,
        expectedAccount: existing?.accountIdentifier,
        expectedAccountId: existing?.providerAccountId,
        onDifferentAccount: (a) => refused = a,
      );
      final other = refused;
      if (other != null && context.mounted) {
        await _showRefusedAccount(
          context,
          expected: existing?.accountIdentifier,
          signedIn: other,
        );
      }
      if (kept) {
        row = await ensure(
          AccountKind.dropbox,
          l10n.settings_cloudSync_provider_dropbox_title,
        );
        await container
            .read(accountCredentialsStoreProvider)
            .rekeyFromLegacy(
              legacyKey: DropboxAuthStore.storageKey,
              accountId: row.id,
              overwrite: true,
            );
        await _recordIdentity(container, row, AccountKind.dropbox);
      }
    case AccountKindOffer.icloud:
      final availability = await ref.read(iCloudAvailabilityProvider.future);
      if (availability == ICloudAvailability.available) {
        row = await ensure(
          AccountKind.icloud,
          l10n.settings_cloudSync_provider_icloud,
        );
      } else if (context.mounted) {
        // The message for the state iCloud is in: signed out, unsupported,
        // or not reachable just now.
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              connectionErrorMessage(
                l10n,
                CloudProviderType.icloud,
                availability,
                l10n.settings_cloudSync_provider_icloud,
                '',
              ),
            ),
          ),
        );
      }
    case AccountKindOffer.ownServer:
      if (!context.mounted) return null;
      row = await showOwnServerPage(
        context,
        kinds: kinds,
        webdavCheck: webdavCheck,
      );
    case AccountKindOffer.git:
      if (!context.mounted) return null;
      row = await showGitAccountPage(context);
  }
  if (row != null) _refresh(container);
  return row;
}

/// Records which account the diver signed in to (the Google address, the
/// Dropbox account), shown under the account's name as the provider tiles
/// showed it, so two Google accounts can be told apart, and for Dropbox the
/// account's own id, which the next sign-in is checked against. Best effort.
///
/// Takes the container, as the Dropbox helpers do: the widget that started a
/// sign-in can be gone by the time it finishes, and with it its WidgetRef.
Future<void> _recordIdentity(
  ProviderContainer container,
  ConnectedAccount row,
  AccountKind kind,
) async {
  if (kind == AccountKind.dropbox) {
    await _recordDropboxAccountId(container, row);
  }
  try {
    final provider = kind == AccountKind.googledrive
        ? container.read(
            cloudStorageProviderForProvider(CloudProviderType.googledrive),
          )
        : container.read(dropboxStorageProviderInstanceProvider);
    final email = (await provider.getUserEmail())?.trim();
    if (email == null || email.isEmpty || email == row.accountIdentifier) {
      return;
    }
    await container
        .read(connectedAccountsRepositoryProvider)
        .updateLabels(row.id, accountIdentifier: email);
  } catch (e, stack) {
    _log.warning(
      'Could not read the signed-in account',
      error: e,
      stackTrace: stack,
    );
  }
}

/// Records the `account_id` of the Dropbox account just signed in to on
/// [row]. Best effort, as [_recordIdentity] is: the sign-in has succeeded.
Future<void> _recordDropboxAccountId(
  ProviderContainer container,
  ConnectedAccount row,
) async {
  try {
    final auth = await container
        .read(dropboxStorageProviderInstanceProvider)
        .loadAuth();
    final accountId = auth?.accountId;
    if (accountId == null) return;
    await container
        .read(connectedAccountsRepositoryProvider)
        .setProviderAccountId(row.id, accountId);
  } catch (e, stack) {
    _log.warning(
      'Could not record the Dropbox account id',
      error: e,
      stackTrace: stack,
    );
  }
}

Future<bool> _signInGoogle(
  BuildContext context,
  WidgetRef ref, {
  String? expectedAccount,
  ValueChanged<String>? onDifferentAccount,
}) async {
  final provider = ref.read(
    cloudStorageProviderForProvider(CloudProviderType.googledrive),
  );
  final messenger = ScaffoldMessenger.maybeOf(context);
  final pageMessenger = SheetMessengerScope.pageMessengerOf(context);
  final route = ModalRoute.of(context);
  final l10n = context.l10n;
  final colors = Theme.of(context).colorScheme;
  // The failure message can outlive the sheet or page that asked.
  final navigator = Navigator.of(context, rootNavigator: true);
  // A browser signs in with Submersion's own web client where the site is
  // one it is authorised for, else with the user's own client id, asked
  // for once before the first sign-in (issue #4121).
  final browser = ref.read(deviceCapabilitiesProvider).isBrowser;
  final ownClientId =
      browser && ref.read(googleBuiltInWebClientIdProvider) == null;
  if (ownClientId) {
    final stored = await ref.read(googleWebClientIdStoreProvider).read();
    if (!context.mounted) return false;
    if (stored == null) {
      final entered = await showDialog<bool>(
        context: context,
        builder: (_) => const GoogleWebClientIdDialog(),
      );
      if (entered != true) return false;
      if (!context.mounted) return false;
    }
    // Changed since Google's sign-in started on this page: it would still
    // use the old id until a reload (issue #4167).
    if (!await googleClientIdReady(context)) return false;
    if (!context.mounted) return false;
    // An earlier failure stays up for a while: not over this sign-in.
    for (final m in {messenger, pageMessenger}) {
      m?.hideCurrentSnackBar();
    }
  }
  try {
    await authenticateWithBrowserWait(
      context,
      provider,
      CloudProviderType.googledrive,
      // `is` rather than a cast: tests stand in other providers here.
      signIn: provider is GoogleDriveStorageProvider
          ? () => provider.authenticateAs(expectedAccount)
          : null,
      isBrowser: browser,
    );
    return true;
  } on CloudAuthCancelled {
    return false;
  } on CloudAccountMismatchException catch (e) {
    onDifferentAccount?.call(e.signedInAs);
    return false;
  } catch (e, stack) {
    _log.warning('Google sign-in failed', error: e, stackTrace: stack);
    // Said, as the provider tile said it: a failed sign-in must not look
    // like nothing happened. The account sheet can be dragged away during the
    // sign-in, and its messenger with it; the page under it says it then.
    final sheetOpen = route?.isActive ?? true;
    (sheetOpen ? messenger : pageMessenger)?.showSnackBar(
      SnackBar(
        content: Text(
          connectionErrorMessage(
            l10n,
            CloudProviderType.googledrive,
            null,
            provider.providerName,
            errorDisplayText(e),
          ),
          style: ownClientId ? TextStyle(color: colors.onError) : null,
        ),
        backgroundColor: ownClientId ? colors.error : Colors.red,
        // A client id that does not cover this site fails in Google's own
        // popup, and all the page hears is that the popup closed: so the way
        // to correct it is offered on every failure (issue #4167).
        action: ownClientId
            ? SnackBarAction(
                label: l10n.web_googleClientId_change,
                textColor: colors.onError,
                onPressed: () {
                  if (navigator.mounted) {
                    changeGoogleClientId(navigator.context);
                  }
                },
              )
            : null,
        persist: false,
        duration: Duration(seconds: ownClientId ? 10 : 4),
      ),
    );
    return false;
  }
}

Future<bool> _connectDropbox(
  BuildContext context, {
  String? expectedAccount,
  String? expectedAccountId,
  ValueChanged<String>? onDifferentAccount,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final connected = await showDialog<bool>(
    context: context,
    builder: (_) => DropboxConnectDialog(
      provider: container.read(dropboxStorageProviderInstanceProvider),
      expectedAccount: expectedAccount,
      expectedAccountId: expectedAccountId,
      onDifferentAccount: onDifferentAccount,
    ),
  );
  container.invalidate(dropboxAuthDataProvider);
  return connected == true;
}

Future<bool> _signInDropbox(
  BuildContext context,
  String accountId, {
  String? expectedAccount,
  String? expectedAccountId,
  ValueChanged<String>? onDifferentAccount,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final connected = await _connectDropbox(
    context,
    expectedAccount: expectedAccount,
    expectedAccountId: expectedAccountId,
    onDifferentAccount: onDifferentAccount,
  );
  if (!connected) return false;
  await container
      .read(accountCredentialsStoreProvider)
      .rekeyFromLegacy(
        legacyKey: DropboxAuthStore.storageKey,
        accountId: accountId,
        overwrite: true,
      );
  return true;
}

void _refresh(ProviderContainer container) =>
    refreshAccountState(container.invalidate);
