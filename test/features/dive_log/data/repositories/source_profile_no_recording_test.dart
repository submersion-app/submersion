import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/data/repositories/source_profile_grouping.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_series_summary.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_series.dart';

/// `hasNoRecordingToAnalyse` answers, from stored summaries alone, what
/// `diveAnalysisSeriesProvider` answers from decoded samples: whether the
/// dive-level analysis (and so the safety review) has one recording to
/// replay.
void main() {
  var next = 0;

  /// A series with no samples loaded, as an undecoded read gives it.
  ProfileSeries series({
    String? sourceId,
    String? computerId,
    int samples = 40,
    int start = 0,
    int end = 60,
  }) => ProfileSeries(
    id: 'series-${next++}',
    diveId: 'dive',
    sourceId: sourceId,
    computerId: computerId,
    isPrimary: true,
    summary: ProfileSeriesSummary(
      sampleCount: samples,
      startTimestamp: start,
      endTimestamp: end,
      maxDepth: 10,
      firstDepth: 0,
      lastDepth: 0,
      hasDecoType: false,
      hasDecoStop: false,
      hasPositiveCeiling: false,
    ),
    samples: const [],
    codecVersion: 1,
    createdAt: 0,
    updatedAt: 0,
  );

  // A primary with no computer of its own, then two computers.
  const sources = <ShownSource>[
    (id: 'meta', computerId: null),
    (id: 'a', computerId: 'dc-a'),
    (id: 'b', computerId: 'dc-b'),
  ];
  const rows = {'meta': 'meta', 'a': 'a', 'b': 'b'};

  bool none(
    List<ProfileSeries> series, {
    List<ShownSource> shownSources = sources,
    Map<String, String> shownIdByRow = rows,
  }) => hasNoRecordingToAnalyse(
    series: series,
    shownSources: shownSources,
    shownIdByRow: shownIdByRow,
  );

  test('a primary with no samples beside two recordings made at once has '
      'no recording to analyse', () {
    expect(
      none([
        series(sourceId: 'a', computerId: 'dc-a'),
        series(sourceId: 'b', computerId: 'dc-b', start: 5, end: 65),
      ]),
      isTrue,
    );
  });

  test('a recording nested inside another overlaps it', () {
    expect(
      none([
        series(sourceId: 'a', computerId: 'dc-a', end: 100),
        series(sourceId: 'b', computerId: 'dc-b', start: 20, end: 40),
      ]),
      isTrue,
    );
  });

  test('the primary source\'s own samples are the recording', () {
    expect(
      none([
        series(sourceId: 'meta'),
        series(sourceId: 'a', computerId: 'dc-a'),
        series(sourceId: 'b', computerId: 'dc-b'),
      ]),
      isFalse,
    );
  });

  test('a series that names no source row belongs to the primary', () {
    expect(
      none([
        series(),
        series(sourceId: 'a', computerId: 'dc-a'),
        series(sourceId: 'b', computerId: 'dc-b'),
      ]),
      isFalse,
    );
  });

  test('one recording beside an empty primary is the whole profile', () {
    expect(none([series(sourceId: 'a', computerId: 'dc-a')]), isFalse);
  });

  test('recordings that follow one another are one timeline, touching at '
      'the boundary included', () {
    expect(
      none([
        series(sourceId: 'a', computerId: 'dc-a'),
        series(sourceId: 'b', computerId: 'dc-b', start: 60, end: 120),
      ]),
      isFalse,
    );
  });

  test('a series with no samples records nothing', () {
    expect(
      none([
        series(sourceId: 'a', computerId: 'dc-a'),
        series(sourceId: 'b', computerId: 'dc-b', samples: 0),
      ]),
      isFalse,
    );
  });

  test('a dive that shows one source, or none, is never interleaved', () {
    expect(
      none(
        [series(sourceId: 'a', computerId: 'dc-a')],
        shownSources: const [(id: 'a', computerId: 'dc-a')],
        shownIdByRow: const {'a': 'a'},
      ),
      isFalse,
    );
    expect(
      none([series()], shownSources: const [], shownIdByRow: const {}),
      isFalse,
    );
  });

  test('two rows that show as one source are one recording', () {
    // The second row collapsed into the first one's chip.
    expect(
      none(
        [
          series(sourceId: 'a', computerId: 'dc-a'),
          series(sourceId: 'a2', computerId: 'dc-a', start: 5, end: 65),
        ],
        shownSources: const [
          (id: 'meta', computerId: null),
          (id: 'a', computerId: 'dc-a'),
        ],
        shownIdByRow: const {'meta': 'meta', 'a': 'a', 'a2': 'a'},
      ),
      isFalse,
    );
  });
}
