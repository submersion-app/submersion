import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/data_quality/domain/detectors/source_conflict_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';

import '../../helpers/quality_test_helpers.dart';

/// Issue #5925: a logbook source whose runtime spans the primary recording
/// and the other segments of the dive (a pre-dip, the pause) is no duration
/// conflict when those segments account for its extra length.
void main() {
  const det = SourceConflictDetector();
  final entry = DateTime.utc(2026, 7, 1, 10);

  DiveDataSource src({
    required String id,
    required int startOffset,
    required int duration,
    bool primary = false,
    double? maxDepth,
    String? sourceFormat,
    bool withExit = true,
  }) => DiveDataSource(
    id: id,
    diveId: 'd1',
    isPrimary: primary,
    sourceFormat: sourceFormat,
    maxDepth: maxDepth,
    duration: duration,
    entryTime: entry.add(Duration(seconds: startOffset)),
    exitTime: withExit
        ? entry.add(Duration(seconds: startOffset + duration))
        : null,
    importedAt: entry,
    createdAt: entry,
  );

  List<QualitySample> trace(int from, int to, double depth) => [
    for (var t = from; t <= to; t += 10) QualitySample(t: t, depth: depth),
  ];

  Iterable<QualityFinding> durationOf(List<QualityFinding> out, String id) =>
      out.where(
        (f) =>
            f.params['sourceId'] == id && f.params.containsKey('sourceSeconds'),
      );

  // Times in seconds from the logbook's entry: logbook 0..5500, pre-dip
  // 30..400 (a source of its own), main dive 1000..5480 downloaded and
  // primary.
  final logbook = src(id: 'log', startOffset: 0, duration: 5500, maxDepth: 40);
  final preDip = src(id: 'pre', startOffset: 30, duration: 370, maxDepth: 2);
  final main = src(
    id: 'dc',
    startOffset: 1000,
    duration: 4480,
    primary: true,
    maxDepth: 40,
    sourceFormat: 'dive_computer',
  );

  test('a logbook without a trace of its own that spans the pre-dip and '
      'the main dive is no duration conflict', () {
    final out = det.detect(
      makeContext(
        dive: makeTestDive(),
        sources: [logbook, preDip, main],
        samples: trace(0, 4480, 40),
        sourceSamples: {'dc': trace(0, 4480, 40)},
      ),
    );
    expect(durationOf(out, 'log'), isEmpty);
  });

  test('a logbook with a trace of its own that spans the pre-dip and the '
      'main dive is no duration conflict', () {
    final out = det.detect(
      makeContext(
        dive: makeTestDive(),
        sources: [logbook, preDip, main],
        samples: trace(0, 4480, 40),
        sourceSamples: {'dc': trace(1000, 5480, 40), 'log': trace(0, 5500, 40)},
      ),
    );
    expect(durationOf(out, 'log'), isEmpty);
  });

  test('a spanning logbook known by its duration only is covered', () {
    final out = det.detect(
      makeContext(
        dive: makeTestDive(),
        sources: [
          src(id: 'log', startOffset: 0, duration: 5500, withExit: false),
          src(id: 'pre', startOffset: 30, duration: 370, withExit: false),
          main,
        ],
      ),
    );
    expect(durationOf(out, 'log'), isEmpty);
  });

  test('a pre-dip shorter than a minute still accounts for the logbook '
      'start', () {
    final out = det.detect(
      makeContext(
        dive: makeTestDive(),
        sources: [
          logbook,
          src(id: 'pre', startOffset: 30, duration: 40, maxDepth: 1.5),
          main,
        ],
      ),
    );
    expect(out, isEmpty);
  });

  test('a recording after the primary accounts for the logbook end', () {
    final out = det.detect(
      makeContext(
        dive: makeTestDive(),
        sources: [
          src(id: 'log', startOffset: 0, duration: 4800, maxDepth: 40),
          src(
            id: 'dc',
            startOffset: 0,
            duration: 3600,
            primary: true,
            maxDepth: 40,
            sourceFormat: 'dive_computer',
          ),
          src(id: 'post', startOffset: 4500, duration: 300, maxDepth: 3),
        ],
      ),
    );
    expect(durationOf(out, 'log'), isEmpty);
  });

  test('a spanning logbook nothing accounts for is still compared on '
      'duration', () {
    final out = det.detect(
      makeContext(dive: makeTestDive(), sources: [logbook, main]),
    );
    expect(durationOf(out, 'log').single.params['sourceSeconds'], 5500);
  });

  test('a logbook that starts long before the pre-dip is still compared '
      'on duration', () {
    final out = det.detect(
      makeContext(
        dive: makeTestDive(),
        sources: [
          logbook,
          src(id: 'pre', startOffset: 600, duration: 200, maxDepth: 2),
          main,
        ],
      ),
    );
    expect(durationOf(out, 'log'), hasLength(1));
  });

  test('a recording that overlaps the primary does not account for the '
      'logbook start', () {
    // A second computer worn for the whole session starts with the logbook
    // but does not lie in the part before the primary.
    final out = det.detect(
      makeContext(
        dive: makeTestDive(),
        sources: [
          logbook,
          src(id: 'buddy', startOffset: 0, duration: 5500, maxDepth: 40.5),
          main,
        ],
      ),
    );
    expect(durationOf(out, 'log'), hasLength(1));
  });

  test('a logbook that runs past both ends needs both accounted for', () {
    final out = det.detect(
      makeContext(
        dive: makeTestDive(),
        sources: [
          src(id: 'log', startOffset: 0, duration: 6500, maxDepth: 40),
          preDip,
          main,
        ],
      ),
    );
    expect(durationOf(out, 'log'), hasLength(1));
  });

  test('a spanning logbook is still compared on depth', () {
    final out = det.detect(
      makeContext(
        dive: makeTestDive(),
        sources: [
          src(id: 'log', startOffset: 0, duration: 5500, maxDepth: 25),
          preDip,
          main,
        ],
      ),
    );
    final logFindings = out.where((f) => f.params['sourceId'] == 'log');
    expect(logFindings.single.params['sourceMaxDepth'], 25);
  });
}
