import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/overlay_export/exported_divers.dart';
import 'package:submersion/features/media/presentation/export/diver_label_runs.dart';
import 'package:submersion/features/media/presentation/export/species_label_runs.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';

import '../../../species_id/data/identification_fixtures.dart';

const _frame = Size(1280, 720);

/// A diver followed every 250 ms over [spans] (start, end), at [y] then
/// moving to [toY] across the whole of it.
ExportedDiverTrack _diver({
  List<(int, int)> spans = const [(1000, 3000)],
  double y = 0.4,
  double? toY,
  List<DiverNameMoment> names = const [DiverNameMoment(ms: 2000, name: 'Sam')],
}) {
  final first = spans.first.$1, last = spans.last.$2;
  return ExportedDiverTrack(
    trackId: 't',
    path: [
      for (final (start, end) in spans)
        for (var ms = start; ms <= end; ms += 250)
          TrackSample(
            ms: ms,
            box: IdentificationBox(
              x: 0.4,
              y: y + ((toY ?? y) - y) * (ms - first) / (last - first),
              width: 0.2,
              height: 0.3,
            ),
          ),
    ],
    names: names,
  );
}

/// Where named divers' names are in an exported clip (issue #5887).
void main() {
  test('the shared key geometry is the species labels\' own', () {
    final found = track('a', confident: true);
    final species = labelKeysAt(
      shown: [found],
      unconfirmedSpeciesIds: const {},
      ms: 1500,
      frame: _frame,
      scale: 1.5,
    ).single;
    final key = labelKeyFor(species.$1.box, 1500, frame: _frame, scale: 1.5);
    expect(key.dot, species.$2.dot);
    expect(key.pillCentre, species.$2.pillCentre);
    expect(key.pillBelow, species.$2.pillBelow);
  });

  test('one name in view gives one run, keyed every 100 ms, no fade', () {
    final runs = diverLabelRuns(
      tracks: [_diver()],
      clipMs: 4000,
      frame: _frame,
      scale: 1,
    );
    expect(runs, hasLength(1));
    final run = runs.single;
    expect(run.name, 'Sam');
    expect(run.keys.first.ms, 1000);
    expect(run.keys.last.ms, 3000);
    expect(run.keys, hasLength(21));
    expect(run.startMs, 1000);
    // Shown through its last sample, not a step past it.
    expect(run.endMs, 3001);
  });

  test('a run spans exactly the tracked stretch, off the 100 ms beat', () {
    // Samples from 1010 to 3010: keyed from 1100 to 3000, shown from the
    // first sample to the last, as the player shows the diver.
    final runs = diverLabelRuns(
      tracks: [
        ExportedDiverTrack(
          trackId: 't',
          path: [
            for (var ms = 1010; ms <= 3010; ms += 250)
              TrackSample(
                ms: ms,
                box: const IdentificationBox(
                  x: 0.4,
                  y: 0.4,
                  width: 0.2,
                  height: 0.3,
                ),
              ),
          ],
          names: const [DiverNameMoment(ms: 2000, name: 'Sam')],
        ),
      ],
      clipMs: 4000,
      frame: _frame,
      scale: 1,
    );
    expect(runs.single.keys.first.ms, 1100);
    expect(runs.single.keys.last.ms, 3000);
    expect(runs.single.startMs, 1010);
    expect(runs.single.endMs, 3011);
  });

  test('the last run ends with the clip', () {
    final runs = diverLabelRuns(
      tracks: [
        _diver(spans: const [(0, 4000)]),
      ],
      clipMs: 4000,
      frame: _frame,
      scale: 1,
    );
    expect(runs.single.endMs, 4000);
  });

  test('a diver out of view for a while gets two runs, none in the gap', () {
    final runs = diverLabelRuns(
      tracks: [
        _diver(spans: const [(500, 1500), (3000, 3800)]),
      ],
      clipMs: 4000,
      frame: _frame,
      scale: 1,
    );
    expect(runs, hasLength(2));
    for (final run in runs) {
      for (final key in run.keys) {
        expect(key.ms < 1600 || key.ms >= 3000, isTrue, reason: '${key.ms}');
      }
    }
    // Each ends with its stretch's last sample, never into the gap.
    expect(runs.first.endMs, 1501);
    expect(runs.last.startMs, 3000);
    expect(runs.last.endMs, 3751);
  });

  test('a pill moving to the other side starts a new run', () {
    final runs = diverLabelRuns(
      tracks: [_diver(y: 0.4, toY: 0)],
      clipMs: 4000,
      frame: _frame,
      scale: 1,
    );
    expect(runs.length, greaterThanOrEqualTo(2));
    for (final run in runs) {
      expect(
        run.keys.map((k) => k.pillBelow).toSet(),
        hasLength(1),
        reason: 'a run keeps its pill on one side',
      );
    }
  });

  test('two names on one diver switch at their midpoint', () {
    final runs = diverLabelRuns(
      tracks: [
        _diver(
          spans: const [(0, 4000)],
          names: const [
            DiverNameMoment(ms: 1000, name: 'Sam'),
            DiverNameMoment(ms: 3000, name: 'Alex'),
          ],
        ),
      ],
      clipMs: 4000,
      frame: _frame,
      scale: 1,
    );
    expect(runs.map((r) => r.name), ['Sam', 'Alex']);
    expect(runs.first.keys.last.ms, 2000);
    expect(runs.last.keys.first.ms, 2100);
    // A hand-over in view leaves no gap.
    expect(runs.first.endMs, runs.last.startMs);
  });

  test('a track with no names draws nothing', () {
    final nameless = _diver(names: const []);
    expect(
      diverLabelRuns(tracks: [nameless], clipMs: 4000, frame: _frame, scale: 1),
      isEmpty,
    );
    expect(
      diverKeysAt(tracks: [nameless], ms: 2000, frame: _frame, scale: 1),
      isEmpty,
    );
  });

  test('the keys at one moment, for the preview', () {
    final keys = diverKeysAt(
      tracks: [_diver()],
      ms: 2000,
      frame: _frame,
      scale: 1,
    );
    expect(keys.single.$1, 'Sam');
    expect(
      diverKeysAt(tracks: [_diver()], ms: 3500, frame: _frame, scale: 1),
      isEmpty,
    );
  });

  test('a photo gives one run per named diver, at its box', () {
    const box = IdentificationBox(x: 0.1, y: 0.3, width: 0.2, height: 0.4);
    final runs = photoDiverRuns(
      marks: const [
        ExportedDiverMark(box: box, name: 'Me'),
        ExportedDiverMark(
          box: IdentificationBox(x: 0.6, y: 0.3, width: 0.2, height: 0.4),
          name: 'Sam',
        ),
      ],
      frame: _frame,
      scale: 1,
    );
    expect(runs.map((r) => r.name), ['Me', 'Sam']);
    expect(runs.first.keys.single.dot, const Offset(0.2 * 1280, 0.5 * 720));
    expect(runs.first.startMs, 0);
    expect(runs.first.endMs, 1);
  });
}
