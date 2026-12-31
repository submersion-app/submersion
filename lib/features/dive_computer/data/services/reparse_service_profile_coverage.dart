part of 'reparse_service.dart';

/// The check a replay of the archive passes before it writes anything.
extension _ReparseProfileCoverage on ReparseService {
  /// Throws, before anything is written, when replaying the archive gave a
  /// profile that cannot be whole: times that run backwards, a sample or
  /// summary depth that is not a number, or no depth at all where the
  /// parse's own summary, the source or the recording it would replace has
  /// some. A dive with no stored recording is checked too,
  /// since the parse still writes its source's and dive's depths. A shorter
  /// profile is not refused: a parser fix can rightly trim one.
  Future<void> _checkProfileCoverage(
    pigeon.ParsedDive parsed,
    List<ProfileSeriesIdentity> series,
    Set<String> keptIds,
    Set<String> parentRecordings,
    DiveDataSourcesData source,
    List<({String id, String? computerId})> sources,
  ) async {
    final recordings = {
      for (final s in series)
        if ((!keptIds.contains(s.id) || parentRecordings.contains(s.id)) &&
            ReparseService._ownsSeries(
              s,
              sourceId: source.id,
              computerId: source.computerId,
              sources: sources,
            ))
          s.id,
    };
    const incompleteProfile = FormatException(
      'The parser returned an incomplete profile. The dive was left unchanged.',
    );
    var previous = parsed.samples.first.timeSeconds;
    var hasDepth = false;
    for (final sample in parsed.samples) {
      if (sample.timeSeconds < previous || !sample.depthMeters.isFinite) {
        throw incompleteProfile;
      }
      previous = sample.timeSeconds;
      hasDepth |= sample.depthMeters > 0;
    }
    // The summary is written onto the source and the dive as it stands, so a
    // depth that is not a number is refused like a sample's.
    if (!parsed.maxDepthMeters.isFinite || !parsed.avgDepthMeters.isFinite) {
      throw incompleteProfile;
    }
    if (hasDepth) return;
    // A flat profile under a summary that reports depth contradicts itself.
    if (parsed.maxDepthMeters > 0 || (source.maxDepth ?? 0) > 0) {
      throw incompleteProfile;
    }
    if (recordings.isEmpty) return;
    // The source's summary can be missing (an older import), so ask the
    // recordings themselves; their stored maximum needs no samples decoded.
    final deepest = db.diveProfileSeries.maxDepth.max();
    final query = db.selectOnly(db.diveProfileSeries)
      ..addColumns([deepest])
      ..where(db.diveProfileSeries.id.isIn(recordings));
    final row = await query.getSingle();
    if ((row.read(deepest) ?? 0) > 0) throw incompleteProfile;
  }
}
