import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_location.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The folder a Dropbox account shows the app's own folder as: with App
/// folder access every path is inside it.
const _dropboxAppFolder = 'Apps/Submersion';

/// Where an account of [kind] keeps backup copies, as a line for the
/// Backups page (issue #5411): a diver who could not find their copies
/// looked in the wrong folder, or in a Drive that never lists them.
///
/// [location] is the copy row's own server location, which places a WebDAV
/// copy under its sync folder and an S3 copy in its bucket and prefix. Null
/// for a kind that holds no backups, and for a WebDAV or S3 copy whose
/// location is not known.
String? backupCopyPlaceText(
  AppLocalizations l10n,
  AccountKind kind,
  AccountLocation? location,
) {
  const backups = BackupService.cloudBackupFolderName;
  String inFolder(String parent) =>
      l10n.settings_backups_copyFolder(_join(parent, backups));
  return switch (kind) {
    // Without its location the parent folder is unknown, and a bare
    // "Submersion Backups" would send the diver to the wrong place.
    AccountKind.webdav =>
      location is WebDavAccountLocation ? inFolder(location.folder) : null,
    AccountKind.s3 =>
      location is S3AccountLocation
          ? inFolder(_join(location.bucket, location.folder))
          : null,
    AccountKind.dropbox => inFolder(_dropboxAppFolder),
    AccountKind.git => inFolder(''),
    AccountKind.googledrive => l10n.settings_backups_copyHiddenGoogleDrive,
    AccountKind.icloud => l10n.settings_backups_copyHiddenICloud,
    AccountKind.adobeLightroom || AccountKind.immich => null,
  };
}

/// [parent] and [child] joined with one slash, leaving out an empty
/// [parent] and any slashes it starts or ends with.
String _join(String parent, String child) {
  final trimmed = parent.replaceAll(RegExp(r'^/+|/+$'), '');
  return trimmed.isEmpty ? child : '$trimmed/$child';
}
