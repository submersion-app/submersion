import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/adapters/dropbox_account_adapter.dart';
import 'package:submersion/core/services/logger_service.dart';

/// Records the Dropbox `account_id` on every Dropbox roster row this device
/// is signed in to and that has none yet (rows signed in before v450).
///
/// "Sign in again" checks a sign-in against that id, and only runs once
/// Dropbox has refused the token, when the id can no longer be read. So it
/// is read here, at startup, while the token still works. A row with an id
/// costs one database read; one without asks Dropbox once, through the
/// row's own stored connection, which then keeps the answer.
class DropboxAccountIdBackfill {
  DropboxAccountIdBackfill({
    ConnectedAccountsRepository? accounts,
    DropboxAccountAdapter? adapter,
  }) : _accounts = accounts ?? ConnectedAccountsRepository(),
       _adapter = adapter ?? DropboxAccountAdapter();

  static final _log = LoggerService.forClass(DropboxAccountIdBackfill);

  final ConnectedAccountsRepository _accounts;
  final DropboxAccountAdapter _adapter;

  /// Never throws: a row that cannot be read (signed out, refused token, no
  /// network) is left for the next launch.
  Future<void> run() async {
    try {
      final rows = await _accounts.getAll();
      for (final row in rows) {
        if (row.kind != AccountKind.dropbox || row.providerAccountId != null) {
          continue;
        }
        try {
          final accountId = await _adapter
              .authManagerFor(row)
              .currentAccountId();
          if (accountId == null) continue;
          await _accounts.setProviderAccountId(row.id, accountId);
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
}
