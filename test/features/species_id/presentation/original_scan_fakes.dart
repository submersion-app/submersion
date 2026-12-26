import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/services/original_scan_lane.dart';
import 'package:submersion/features/species_id/data/services/scan_video_downloads.dart';
import 'package:submersion/features/species_id/domain/entities/original_scan_state.dart';

class _NoTarget implements OriginalScanTarget {
  @override
  void awaitOriginal(String mediaId) {}

  @override
  void originalAbandoned(String mediaId) {}

  @override
  bool scansOriginal(String mediaId) => false;

  @override
  Future<bool> scan(
    MediaItem item, {
    GeoPoint? location,
    required bool again,
    required bool onScreen,
  }) async => true;
}

/// A lane that records what it is asked for and downloads nothing; a test
/// says where each video has got to with [show].
class RecordingScanLane extends OriginalScanLane {
  RecordingScanLane([Map<String, OriginalScanState> initial = const {}])
    : super(
        target: _NoTarget(),
        downloads: ScanVideoDownloads(root: () async => 'unused'),
        isHere: (_) async => false,
        open: (_) => throw UnimplementedError(),
        extensionOf: (_) => '.mp4',
        stillHere: (_) async => true,
        databaseGeneration: () => 0,
      ) {
    state = initial;
  }

  /// Each original asked for, and whether from the start.
  final asked = <(String, bool)>[];
  final stopped = <String>[];
  final onScreen = <String>{};

  void show(String mediaId, OriginalScanState? now) => state = {
    for (final e in state.entries)
      if (e.key != mediaId) e.key: e.value,
    mediaId: ?now,
  };

  @override
  Future<void> ask(
    MediaItem item, {
    GeoPoint? location,
    required bool again,
  }) async => asked.add((item.id, again));

  @override
  void stop(String mediaId) {
    stopped.add(mediaId);
    show(mediaId, null);
  }

  @override
  void shown(String mediaId) => onScreen.add(mediaId);

  @override
  void hidden(String mediaId) => onScreen.remove(mediaId);
}
