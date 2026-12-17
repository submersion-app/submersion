import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/domain/services/dive_photo_matcher.dart';

import '../../../../helpers/test_database.dart';

/// The real matcher, keeping how many dives each asset was matched against.
class _CountingMatcher extends DivePhotoMatcher {
  _CountingMatcher();

  final divesPerAsset = <int>[];

  @override
  TimestampMatch matchTimestamp({
    required DateTime takenAt,
    required List<DiveBounds> dives,
  }) {
    divesPerAsset.add(dives.length);
    return super.matchTimestamp(takenAt: takenAt, dives: dives);
  }
}

/// A match's verdict, comparable with `expect`: a record compares a list
/// field by identity, so the candidates are joined.
(TimestampMatchKind, String?, String) _verdict(TimestampMatch m) =>
    (m.kind, m.diveId, m.candidateDiveIds.join(','));

void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  ConnectorScanCore core(DivePhotoMatcher matcher) => ConnectorScanCore(
    mediaRepository: MediaRepository(),
    diveRepository: DiveRepository(),
    enqueueUpload: (_) {},
    matcher: matcher,
  );

  ConnectorAsset asset(String id, DateTime takenAt) =>
      ConnectorAsset(id: id, isVideo: false, takenAt: takenAt);

  DiveBounds dive(String id, DateTime entry, Duration length) =>
      DiveBounds(diveId: id, entryTime: entry, exitTime: entry.add(length));

  // A scan of a whole logbook matched every asset against every dive, on
  // the UI isolate: thousands of dives froze the app.
  test('each asset is matched against the dives near it, not the whole '
      'logbook', () async {
    final matcher = _CountingMatcher();
    final daily = [
      for (var day = 0; day < 2000; day++)
        dive(
          'd$day',
          DateTime.utc(2020, 1, 1, 10).add(Duration(days: day)),
          const Duration(minutes: 40),
        ),
    ];

    final matched = await core(matcher).match(
      [
        asset('during', DateTime.utc(2021, 6, 1, 10, 20)),
        asset('between', DateTime.utc(2021, 6, 2, 3)),
      ],
      bounds: daily,
      summary: ConnectorScanSummary(),
    );

    expect(matcher.divesPerAsset, everyElement(lessThanOrEqualTo(1)));
    expect(matched.map((m) => _verdict(m.$2)), [
      (TimestampMatchKind.confident, 'd517', ''),
      (TimestampMatchKind.none, null, ''),
    ]);
  });

  test('matches as a match over every dive would, the candidates of an '
      'ambiguous one in the same order', () async {
    final start = DateTime.utc(2024, 3, 1, 8);
    // Out of order on purpose, with a long dive whose window holds the
    // short ones after it, and two dives close enough to share photos.
    final bounds = [
      dive(
        'late',
        start.add(const Duration(hours: 5)),
        const Duration(minutes: 50),
      ),
      dive('long', start, const Duration(hours: 6)),
      dive(
        'early',
        start.add(const Duration(hours: 1)),
        const Duration(minutes: 30),
      ),
      dive(
        'next',
        start.add(const Duration(hours: 7)),
        const Duration(minutes: 45),
      ),
      dive(
        'far',
        start.add(const Duration(days: 30)),
        const Duration(minutes: 45),
      ),
    ];
    final assets = [
      for (var minutes = -120; minutes <= 10 * 60; minutes += 7)
        asset('m$minutes', start.add(Duration(minutes: minutes))),
      asset('far', start.add(const Duration(days: 30, minutes: 10))),
      asset('nowhere', start.add(const Duration(days: 12))),
    ];

    final matched = await core(
      const DivePhotoMatcher(),
    ).match(assets, bounds: bounds, summary: ConnectorScanSummary());

    expect(matched.map((m) => m.$1.id), [for (final a in assets) a.id]);
    for (final (asset, match) in matched) {
      expect(
        _verdict(match),
        _verdict(
          const DivePhotoMatcher().matchTimestamp(
            takenAt: asset.takenAt!,
            dives: bounds,
          ),
        ),
        reason: asset.id,
      );
    }
    expect(
      matched.map((m) => m.$2.kind),
      containsAll([
        TimestampMatchKind.confident,
        TimestampMatchKind.ambiguous,
        TimestampMatchKind.none,
      ]),
    );
  });
}
