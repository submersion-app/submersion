import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/species_id/domain/entities/original_scan_state.dart';

/// One analyse item of the labels menu: the [version] it reads, whether its
/// label says so ([named], rather than plain "Analyse"), and the size of
/// the original it would download.
typedef AnalyseChoice = ({
  VideoVersion version,
  bool named,
  bool enabled,
  int? bytes,
});

/// The labels menu's analyse items (issue #6158): the default version, then
/// the other where there is a choice, and whether an original on its way
/// can be stopped.
typedef AnalyseChoices = ({
  AnalyseChoice first,
  AnalyseChoice? second,
  bool stop,
});

/// The items for a photo or video. [offersChoice] is whether its server
/// has two versions; [actionEnabled] whether anything here can analyse;
/// [busy] whether a scan waits or runs, [scanningOriginal] one of the
/// original; [original] how far a download of the original has got.
///
/// The original can be asked for while the smaller copy is scanned, since
/// that scan usually started by itself when the video was opened.
AnalyseChoices analyseChoices({
  required bool offersChoice,
  required bool originalByDefault,
  required bool actionEnabled,
  required bool busy,
  required bool scanningOriginal,
  required OriginalScanState? original,
  required int? originalBytes,
  required bool originalHere,
}) {
  final onItsWay = switch (original) {
    OriginalScanQueued() || OriginalScanDownloading() => true,
    OriginalScanFailed() || null => false,
  };
  AnalyseChoice choice(VideoVersion version, {required bool named}) {
    final isOriginal = version == VideoVersion.original;
    return (
      version: version,
      named: named,
      enabled:
          actionEnabled &&
          !onItsWay &&
          (isOriginal ? !(busy && scanningOriginal) : !busy),
      bytes: isOriginal && !originalHere ? originalBytes : null,
    );
  }

  final byDefault = offersChoice && originalByDefault
      ? VideoVersion.original
      : VideoVersion.smaller;
  final other = byDefault == VideoVersion.original
      ? VideoVersion.smaller
      : VideoVersion.original;
  return (
    first: choice(byDefault, named: false),
    second: offersChoice ? choice(other, named: true) : null,
    stop: onItsWay,
  );
}
