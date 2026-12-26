import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';

/// Readers that read the original of a video on a server rather than its
/// smaller copy (issue #6158). A mark on the reader itself, so a scan is
/// told by what it really read, however that reader reached it.
final Expando<bool> _originals = Expando<bool>('readsOriginal');

/// Marks [reader] as reading an original.
VideoFileReader markOriginalReader(VideoFileReader reader) {
  _originals[reader] = true;
  return reader;
}

/// Whether [reader] was marked as reading an original.
bool readsOriginal(VideoFileReader reader) => _originals[reader] ?? false;

/// The scans on this device that read a server video's original (issue
/// #6158), by run id, kept after they finish. Another device that gets the
/// results does not learn which version they came from.
class OriginalScanRecord {
  OriginalScanRecord(SharedPreferences prefs)
    : _prefs = prefs,
      _runs = (prefs.getStringList(_key) ?? const []).toSet(),
      _smaller = (prefs.getStringList(_smallerKey) ?? const []).toSet();

  /// Empty, with nothing behind it.
  OriginalScanRecord.unstored()
    : _prefs = null,
      _runs = const {},
      _smaller = const {};

  static const _key = 'species_id_original_runs';
  static const _smallerKey = 'species_id_smaller_runs';

  final SharedPreferences? _prefs;
  Set<String> _runs;

  /// Those that read the smaller copy of a video whose original can be
  /// played: a scan in neither list is from before there was one.
  Set<String> _smaller;

  bool get isEmpty => _runs.isEmpty;

  /// Whether the scan [runId] read an original.
  bool contains(String? runId) => runId != null && _runs.contains(runId);

  /// Whether it was told which version the scan [runId] read.
  bool knows(String? runId) =>
      runId != null && (_runs.contains(runId) || _smaller.contains(runId));

  /// The scan [runId] is about to start. Told before its run is stored, so
  /// a scan of an original is never taken for one of the smaller copy. One
  /// of the smaller copy is kept only where the video [hasOriginal].
  Future<void> started(
    String runId, {
    required bool original,
    bool hasOriginal = false,
  }) async {
    if (original) {
      await _keep({..._runs, runId});
    } else if (hasOriginal) {
      await _keepSmaller({..._smaller, runId});
    }
  }

  /// The scan [runId] is gone: another took its place.
  Future<void> replaced(String? runId) async {
    if (contains(runId)) await _keep({..._runs}..remove(runId));
    if (_smaller.contains(runId)) {
      await _keepSmaller({..._smaller}..remove(runId));
    }
  }

  Future<void> _keepSmaller(Set<String> runs) async {
    _smaller = runs;
    await _prefs?.setStringList(_smallerKey, runs.toList());
  }

  Future<void> _keep(Set<String> runs) async {
    _runs = runs;
    await _prefs?.setStringList(_key, runs.toList());
  }
}
