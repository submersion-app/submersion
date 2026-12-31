/// What the viewer's labels menu says of the item on screen, and what it
/// offers to do (issue #4825). Pure, so the rules are tested without
/// widgets.
library;

import 'package:submersion/features/species_id/domain/entities/label_mode.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/original_scan_state.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';

/// How far the app has looked at a photo or video.
enum MediaAnalysisState {
  /// No species model is installed.
  noModel,

  /// Looked at on another device, and no species model here to look again
  /// (issue #4876): what it found shows, nothing more is offered.
  foundNoModel,

  /// As [foundNoModel], but a video the other device scanned only part
  /// way (issue #4926): what it found shows, nothing more is offered, and
  /// it is not done.
  partFoundNoModel,

  /// Never looked at.
  notAnalysed,

  /// A video scanned only in part (issue #4958): what was found so far
  /// shows, and Analyse carries on the scan.
  partial,

  /// Looked at in full, but not as the installed model would leave it: by
  /// another model, for another place, or with its crops not on this
  /// device (issue #4958). Analyse brings it up to date.
  outdated,

  /// Looked at; analysing it would find nothing to do.
  analysed,
}

/// The menu's analyse action.
enum AnalyseAction {
  /// Do what the item needs: analyse it, or carry on a part-scanned video.
  analyse,

  /// Start over from the beginning, bringing dismissed suggestions back.
  analyseAgain,
}

/// The menu's status line.
enum LabelsStatusLine {
  noModel,
  notAnalysed,
  analysing,
  analysingPercent,

  /// A video on a photo service still downloading for its scan: how far
  /// the download has got, before the scan's own percentage.
  downloadingPercent,

  /// The original of a video was asked for (issue #6158), and waits for
  /// others to download or be scanned.
  originalWaiting,

  /// The original downloads; its percentage shows when it is known.
  originalDownloading,

  /// The original could not be downloaded, so nothing was scanned.
  originalFailed,

  /// The original is here, but this device cannot decode it.
  originalUnreadable,
  found,

  /// Looked at only in part (issue #4958): what was found so far, and that
  /// it is not done, as the icon's amber says.
  partlyFound,
}

/// What the menu shows: its status line, with how many were found and how
/// far a video's scan has got, and its analyse action.
typedef LabelsMenuModel = ({
  LabelsStatusLine line,
  int found,
  double? progress,
  AnalyseAction action,
  bool actionEnabled,
});

/// Whether a species model is here to analyse an item in [state] with.
bool hasModel(MediaAnalysisState state) =>
    state != MediaAnalysisState.noModel &&
    state != MediaAnalysisState.foundNoModel &&
    state != MediaAnalysisState.partFoundNoModel;

/// The menu for an item in [state] with [found] animals stored, [busy]
/// while queued or being analysed, [progress] being how far a video's
/// scan has got, and [downloading] how far the download it is scanned from
/// has (a video on a photo service, fetched for the scan). [original] is
/// how far an original asked for has got (issue #6158).
LabelsMenuModel labelsMenuModel({
  required MediaAnalysisState state,
  required int found,
  required bool busy,
  required double? progress,
  double? downloading,
  OriginalScanState? original,
}) {
  final action = state == MediaAnalysisState.analysed
      ? AnalyseAction.analyseAgain
      : AnalyseAction.analyse;
  if (original case OriginalScanQueued() || OriginalScanDownloading()) {
    return (
      line: original is OriginalScanQueued
          ? LabelsStatusLine.originalWaiting
          : LabelsStatusLine.originalDownloading,
      found: found,
      progress: original is OriginalScanDownloading ? original.progress : null,
      action: action,
      actionEnabled: false,
    );
  }
  if (busy && downloading != null) {
    return (
      line: LabelsStatusLine.downloadingPercent,
      found: found,
      progress: downloading,
      action: action,
      actionEnabled: false,
    );
  }
  if (busy) {
    return (
      line: progress != null
          ? LabelsStatusLine.analysingPercent
          : LabelsStatusLine.analysing,
      found: found,
      progress: progress,
      action: action,
      actionEnabled: false,
    );
  }
  final line = switch (state) {
    _ when original is OriginalScanFailed =>
      original.unreadable
          ? LabelsStatusLine.originalUnreadable
          : LabelsStatusLine.originalFailed,
    MediaAnalysisState.noModel => LabelsStatusLine.noModel,
    MediaAnalysisState.notAnalysed => LabelsStatusLine.notAnalysed,
    // Looked at only in part: what was found so far, and that it is not
    // done (issue #4958).
    MediaAnalysisState.partial ||
    MediaAnalysisState.partFoundNoModel => LabelsStatusLine.partlyFound,
    // Looked at in full: what was found, as for a finished analysis.
    MediaAnalysisState.outdated ||
    MediaAnalysisState.analysed ||
    MediaAnalysisState.foundNoModel => LabelsStatusLine.found,
  };
  return (
    line: line,
    found: found,
    progress: null,
    action: action,
    actionEnabled: hasModel(state),
  );
}

/// What the labels button shows of the item on screen at a glance (issue
/// #4926), so the diver can tell which items still need analysing without
/// opening the menu.
enum LabelsButtonStatus {
  /// Never looked at, or nothing here can look at it.
  notAnalysed,

  /// Queued or being analysed now.
  analysing,

  /// A video scanned only part way, here or on another device.
  partial,

  /// Looked at in full, but not as the installed model would leave it
  /// (issue #4958).
  outdated,

  /// Looked at; analysing it would find nothing to do. Results another
  /// device found count too, where no model here can look again.
  analysed,
}

/// The labels button's status for an item in [state] (null while it has
/// not been read), [busy] while queued or being analysed.
LabelsButtonStatus labelsButtonStatus({
  required MediaAnalysisState? state,
  required bool busy,
}) {
  if (busy) return LabelsButtonStatus.analysing;
  return switch (state) {
    null ||
    MediaAnalysisState.noModel ||
    MediaAnalysisState.notAnalysed => LabelsButtonStatus.notAnalysed,
    MediaAnalysisState.partial ||
    MediaAnalysisState.partFoundNoModel => LabelsButtonStatus.partial,
    MediaAnalysisState.outdated => LabelsButtonStatus.outdated,
    // Another device's results count: what it found is on the item.
    MediaAnalysisState.analysed ||
    MediaAnalysisState.foundNoModel => LabelsButtonStatus.analysed,
  };
}

/// What the viewer says once an Analyse the diver asked for has finished,
/// when its finds would draw no name (issue #4872): without it the tap
/// looks as if it did nothing.
enum AnalysedNotice {
  /// It found nothing.
  nothingFound,

  /// It found animals, but could name none of them: Names draws no pill.
  noneNamed,
}

/// How many of [found] count as found: a dismissed one does not.
int foundCount(List<MediaIdentification> found) =>
    found.where((i) => i.decision != IdentificationDecision.rejected).length;

/// The notice for what an Analyse left on an item, [found] being its
/// identifications as the naming level in force reads them; null when one
/// has a name to show, its pill being answer enough.
AnalysedNotice? analysedNotice(List<MediaIdentification> found) {
  if (foundCount(found) == 0) return AnalysedNotice.nothingFound;
  final named = found.any(
    (i) => switch (labelKind(i, playing: false, mode: LabelMode.names)) {
      TrackLabelKind.confident ||
      TrackLabelKind.suggestion ||
      TrackLabelKind.accepted => true,
      _ => false,
    },
  );
  return named ? null : AnalysedNotice.noneNamed;
}
