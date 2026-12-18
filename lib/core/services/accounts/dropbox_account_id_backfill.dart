import 'dart:async';

import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/adapters/dropbox_account_adapter.dart';
import 'package:submersion/core/services/cloud_storage/dropbox/dropbox_auth_manager.dart';
import 'package:submersion/core/services/logger_service.dart';

/// Records the Dropbox `account_id` on every Dropbox roster row this device is
/// signed in to and that has none yet (rows signed in before v455).
///
/// "Sign in again" checks a sign-in against that id, and only runs once Dropbox
/// has refused the token, when the id can no longer be read. So it is read
/// here, while the token still works: after every completed sync (see
/// SyncNotifier), never at launch, since a roster write before the pull would
/// stamp a fresh clock on a stale row and undo a peer's edit to it. A device
/// with no sync backend has no peers, so it runs at launch instead
/// ([runWhenNotSyncing]), writing without a clock. A row with an id costs one
/// database read; one without asks Dropbox through the row's own stored
/// connection, which then keeps the answer, and is asked again no sooner than
/// [retryAfter] if it gets none. A row with no email on record (one seeded from the pre-account
/// config) gets the stored connection's email too, so a refused sign-in can
/// name the account.
class DropboxAccountIdBackfill {
  DropboxAccountIdBackfill({
    ConnectedAccountsRepository? accounts,
    DropboxAccountAdapter? adapter,
    SyncRepository? syncRepository,
    Duration? lookupTimeout,
    DateTime Function()? now,
  }) : _accounts = accounts ?? ConnectedAccountsRepository(),
       _adapter = adapter ?? DropboxAccountAdapter(),
       _syncRepository = syncRepository,
       _lookupTimeout = lookupTimeout ?? defaultLookupTimeout,
       _now = now ?? DateTime.now;

  /// How long a row whose id could not be read waits before it is asked
  /// again. The pass runs after every completed sync, which can be every few
  /// minutes; a row signed out here or refused by Dropbox should not cost a
  /// request each time.
  static const retryAfter = Duration(hours: 1);

  /// How long one row's lookup may take. The after-sync pass runs while the
  /// sync lock is held, and the token and account requests have no deadline
  /// of their own, so a Dropbox that never answers would otherwise block
  /// every later sync.
  static const defaultLookupTimeout = Duration(seconds: 20);

  static final _log = LoggerService.forClass(DropboxAccountIdBackfill);

  final ConnectedAccountsRepository _accounts;
  final DropboxAccountAdapter _adapter;
  final SyncRepository? _syncRepository;
  final Duration _lookupTimeout;
  final DateTime Function() _now;

  /// When each row was last asked for and left without an id, this app run.
  final _lastTried = <String, DateTime>{};

  /// [run] for a device with no sync backend selected, at launch: nothing
  /// else would run it there, and with no peers there is no newer edit for
  /// its write to undo. A syncing device is left to the after-sync pass.
  /// Never throws.
  Future<void> runWhenNotSyncing() async {
    try {
      final syncing =
          await (_syncRepository ?? SyncRepository()).getCloudProvider() !=
          null;
      if (syncing) return;
    } catch (e) {
      _log.warning('Could not read the sync backend: $e');
      return;
    }
    // No clock: if sync is turned on later, a peer's newer copy of the row
    // must still win the first pull, which a fresh stamp here would prevent
    // however the two are timed. The id spreads with the row's next edit.
    await run(stamp: false);
  }

  /// Never throws: a row that cannot be read (signed out, refused token, no
  /// network) is asked again by a pass at least [retryAfter] later. With
  /// [stamp] false, nothing it writes gets a new clock or a pending mark.
  Future<void> run({bool stamp = true}) async {
    try {
      final rows = await _accounts.getAll();
      for (final row in rows) {
        if (row.kind != AccountKind.dropbox || row.providerAccountId != null) {
          continue;
        }
        final tried = _lastTried[row.id];
        if (tried != null && _now().difference(tried) < retryAfter) continue;
        // Set before asking, so a lookup that fails or finds nothing waits.
        _lastTried[row.id] = _now();
        try {
          final manager = _adapter.authManagerFor(row);
          // A lookup past the deadline is left for the next run. Its late
          // answer only reaches the connection's own store, never the
          // roster, so it cannot land in the middle of a later pull.
          final accountId = await manager.currentAccountId().timeout(
            _lookupTimeout,
          );
          if (accountId == null) continue;
          // Only where still unset: a sign-in or a sync may have recorded an
          // id while this one was being asked for.
          final recorded = await _accounts.setProviderAccountId(
            row.id,
            accountId,
            onlyIfUnset: true,
            stamp: stamp,
          );
          if (recorded) {
            await _recordEmailIfMissing(row.id, manager, stamp: stamp);
          }
        } catch (e) {
          _log.warning('Could not read the Dropbox account id: $e');
        }
      }
    } catch (e, stack) {
      _log.warning(
        'Dropbox account id backfill failed',
        error: e,
        stackTrace: stack,
      );
    }
  }

  Future<void> _recordEmailIfMissing(
    String rowId,
    DropboxAuthManager manager, {
    required bool stamp,
  }) async {
    final held = (await _accounts.getById(rowId))?.accountIdentifier?.trim();
    if (held != null && held.isNotEmpty) return;
    final auth = await manager.loadAuth();
    final email = (auth?.email ?? auth?.displayName)?.trim();
    if (email == null || email.isEmpty) return;
    await _accounts.updateLabels(rowId, accountIdentifier: email, stamp: stamp);
  }
}
