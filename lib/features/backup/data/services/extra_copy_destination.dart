import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';

/// An account each backup is also copied to (issue #3782), as the backup
/// service is handed it: fixed when the service is built, so a change in
/// Settings during a backup cannot send part of it elsewhere.
class ExtraCopyDestination {
  const ExtraCopyDestination(this.accountId, this.provider);

  /// The roster row the copy goes to.
  final String accountId;

  /// Null when this device cannot reach the account (a row the roster no
  /// longer has, still being looked up, or no adapter for its kind). The
  /// backup service then asks its [CopyAccountResolver]; a row the roster
  /// does not confirm gets no copy.
  final CloudStorageProvider? provider;
}

/// The provider for the roster row [accountId], built from the roster when
/// asked (issue #5675); null when this device no longer has the row, or has
/// no adapter for its kind. It reaches an old backup's copy in an account
/// that is no longer an extra destination or the main copy's, or whose row
/// was still being looked up when the backup service was built.
typedef CopyAccountResolver =
    Future<CloudStorageProvider?> Function(String accountId);
