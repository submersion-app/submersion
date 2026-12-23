import 'package:submersion/core/providers/provider.dart';

/// Who holds each dive's analysis and the inputs it is computed from, so a
/// pass over many dives can let go of only the ones nothing reads.
///
/// Riverpod tells a provider whether it has active listeners, but not anyone
/// else, so each of those providers registers itself ([trackDiveReads]).
class DiveReaders {
  final _builds = <String, Set<Ref>>{};

  void _add(String diveId, Ref build) {
    (_builds[diveId] ??= {}).add(build);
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
      _builds[diveId]?.any((build) => !build.isPaused) ?? false;
}

final diveReadersProvider = Provider<DiveReaders>((ref) => DiveReaders());

/// Counts [ref]'s provider among the readers of [diveId] while it has an
/// active listener.
///
/// Called before a build first awaits, by every per-dive provider that
/// releasing a dive's analysis invalidates. A build can wait minutes for the
/// dives before it, and has to count as a reader for all of that time.
void trackDiveReads(Ref ref, String diveId) =>
    ref.read(diveReadersProvider)._add(diveId, ref);
