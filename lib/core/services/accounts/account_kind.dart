import 'package:submersion/core/data/repositories/sync_repository.dart';

/// The kinds of endpoints a ConnectedAccount can represent. All but
/// [adobeLightroom] and [immich] mirror [CloudProviderType]; media-source
/// connector kinds have no cloud provider equivalent.
enum AccountKind {
  dropbox,
  googledrive,
  icloud,
  s3,
  webdav,
  git,
  adobeLightroom,
  immich;

  /// The sync/media-store provider this kind corresponds to, or null for
  /// media-source connector kinds.
  CloudProviderType? get cloudProviderType => switch (this) {
    AccountKind.dropbox => CloudProviderType.dropbox,
    AccountKind.googledrive => CloudProviderType.googledrive,
    AccountKind.icloud => CloudProviderType.icloud,
    AccountKind.s3 => CloudProviderType.s3,
    AccountKind.webdav => CloudProviderType.webdav,
    AccountKind.git => CloudProviderType.git,
    AccountKind.adobeLightroom || AccountKind.immich => null,
  };

  /// Whether this kind is a media-source connector (Lightroom, Immich)
  /// rather than a sync or media-store provider.
  bool get isMediaConnector => cloudProviderType == null;

  static AccountKind fromCloudProviderType(CloudProviderType type) =>
      switch (type) {
        CloudProviderType.dropbox => AccountKind.dropbox,
        CloudProviderType.googledrive => AccountKind.googledrive,
        CloudProviderType.icloud => AccountKind.icloud,
        CloudProviderType.s3 => AccountKind.s3,
        CloudProviderType.webdav => AccountKind.webdav,
        CloudProviderType.git => AccountKind.git,
      };
}
