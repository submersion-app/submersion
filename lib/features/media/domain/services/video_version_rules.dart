import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';

/// The version a server video plays: the one [chosen] by hand for this
/// viewing, else what [setting] says on [network]. A [network] that could
/// not be read (null) is not Wi-Fi.
VideoVersion versionToPlay({
  required bool hasOriginal,
  required VideoVersion? chosen,
  required PlayOriginals setting,
  required NetworkKind? network,
}) {
  if (!hasOriginal) return VideoVersion.smaller;
  if (chosen != null) return chosen;
  return switch (setting) {
    PlayOriginals.never => VideoVersion.smaller,
    PlayOriginals.always => VideoVersion.original,
    PlayOriginals.onWifi =>
      network == NetworkKind.unmetered
          ? VideoVersion.original
          : VideoVersion.smaller,
  };
}

/// Whether to ask before a scan downloads an original: when the default
/// picked it ([byDefault]) and the device is not on Wi-Fi. An original the
/// diver asked for by name shows its size on the item, so it never asks.
bool asksBeforeScanningOriginal({
  required bool byDefault,
  required NetworkKind? network,
}) => byDefault && network != NetworkKind.unmetered;
