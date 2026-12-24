import 'package:submersion/core/providers/provider.dart';

/// Who holds each dive's analysis and the inputs it is computed from, so a
/// pass over many dives can let go of only the ones nothing reads.
///
/// Riverpod tells a provider whether it has active listeners, but not anyone
/// else, so each of those providers registers itself ([trackDiveReads]).
class DiveReaders {
  /// Each dive's registered builds, and whether each is the dive's analysis
  /// rather than one of the inputs or something computed from it.
  final _builds = <String, Map<Ref, bool>>{};

  void _add(String diveId, Ref build, {required bool isAnalysis}) {
    (_builds[diveId] ??= {})[build] = isAnalysis;
    // Runs on every rebuild too, and the new build registers itself again.
    build.onDispose(() {
      final builds = _builds[diveId]?..remove(build);
      if (builds != null && builds.isEmpty) _builds.remove(diveId);
    });
  }

  /// Whether any of [diveId]'s registered providers has an active listener.
  /// One that is only being kept warm, or is read by a provider that is
  /// itself unused, is paused and does not count.
  bool isRead(String diveId) =>
      _builds[diveId]?.keys.any((build) => !build.isPaused) ?? false;

  /// Whether [diveId]'s analysis itself has an active listener. Only then
  /// are all of its inputs listened to as well, and follow changes.
  bool isAnalysisRead(String diveId) =>
      _builds[diveId]?.entries.any(
        (entry) => entry.value && !entry.key.isPaused,
      ) ??
      false;
}

final diveReadersProvider = Provider<DiveReaders>((ref) => DiveReaders());

/// Counts [ref]'s provider among the readers of [diveId] while it has an
/// active listener. [isAnalysis] marks the provider of the analysis itself.
///
/// Called before a build first awaits, by every per-dive provider that
/// releasing a dive's analysis invalidates. A build can wait minutes for the
/// dives before it, and has to count as a reader for all of that time.
void trackDiveReads(Ref ref, String diveId, {bool isAnalysis = false}) =>
    ref.read(diveReadersProvider)._add(diveId, ref, isAnalysis: isAnalysis);
