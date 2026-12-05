import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/presentation/export/species_label_runs.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';
import 'package:submersion/features/species_id/presentation/widgets/track_label_view.dart';

import '../../../species_id/data/identification_fixtures.dart';

/// Which species names an exported video carries, and where (issue #5143).
void main() {
  const frame = Size(1920, 1080);

  List<LabelRun> runs(
    List<MediaIdentification> shown, {
    Set<String> unconfirmed = const {},
  }) => speciesLabelRuns(
    shown: shown,
    unconfirmedSpeciesIds: unconfirmed,
    clipMs: 5000,
    frame: frame,
    scale: 1.5,
  );

  test('a confident name and a tag are exported', () {
    final result = runs([
      track('a', confident: true),
      track(
        'b',
        decision: IdentificationDecision.accepted,
        decidedSpeciesId: 'sp_b',
      ).copyWith(
        path: [
          for (var ms = 1000; ms <= 2000; ms += 250)
            TrackSample(
              ms: ms,
              box: const IdentificationBox(
                x: 0.6,
                y: 0.5,
                width: 0.2,
                height: 0.1,
              ),
            ),
        ],
      ),
    ]);
    expect(result.map((r) => r.label.kind).toSet(), {
      TrackLabelKind.confident,
      TrackLabelKind.accepted,
    });
  });

  test('a suggestion under the confident bar is never exported', () {
    expect(runs([track('a', confident: false)]), isEmpty);
  });

  test('an unnamed animal gets no dot', () {
    expect(runs([track('a', suggestable: false, confident: false)]), isEmpty);
  });

  test('a tag the app applied and the diver has not confirmed is exported', () {
    final result = runs(
      [
        track(
          'a',
          decision: IdentificationDecision.accepted,
          decidedSpeciesId: 'sp_a',
        ),
      ],
      unconfirmed: {'sp_a'},
    );
    expect(result, hasLength(1));
  });

  test('keys every 100 ms, in output pixels', () {
    final run = runs([track('a', confident: true)]).single;
    final steps = [
      for (var k = 1; k < run.keys.length; k++)
        run.keys[k].ms - run.keys[k - 1].ms,
    ];
    expect(steps.toSet(), {100});
    for (final key in run.keys) {
      expect(key.dot.dx, inInclusiveRange(0, frame.width));
      expect(key.dot.dy, inInclusiveRange(0, frame.height));
    }
    // The fixture's box is 0.2 wide from x 0.1 at its start: its middle.
    expect(
      run.keys.first.dot.dx,
      closeTo(0.2 * frame.width, frame.width * 0.02),
    );
  });

  test('the pill sits a scaled pill height and gap above the dot', () {
    final key = runs([track('a', confident: true)]).single.keys.first;
    expect(key.pillBelow, isFalse);
    // Pill centre: the box top, less the gap and half a pill, scaled.
    expect(
      key.dot.dy - key.pillCentre.dy,
      greaterThan(TrackLabelGeometry.gap * 1.5),
    );
  });

  test('a pill that flips below its animal starts a new run', () {
    // Near the top from 1.5 s: no room above, so the pill goes below.
    final flipping = track('a', confident: true, endMs: 3000).copyWith(
      path: [
        for (var ms = 1000; ms <= 3000; ms += 250)
          TrackSample(
            ms: ms,
            box: IdentificationBox(
              x: 0.3,
              y: ms < 1500 ? 0.5 : 0.0,
              width: 0.2,
              height: 0.1,
            ),
          ),
      ],
    );
    final result = runs([flipping]);
    expect(result.length, greaterThanOrEqualTo(2));
    expect(result.first.keys.every((k) => !k.pillBelow), isTrue);
    expect(result.last.keys.every((k) => k.pillBelow), isTrue);
    expect(result.last.startMs, greaterThanOrEqualTo(result.first.endMs));
  });

  test('a run holds its last key for one step', () {
    final run = runs([track('a', confident: true)]).single;
    expect(run.endMs, run.keys.last.ms + 100);
  });

  test('a run that starts its stretch starts with it, its first key held, '
      'so the name fades in from nothing (issue #5375)', () {
    final run = runs([
      track('a', confident: true).copyWith(
        path: [
          for (var ms = 1030; ms <= 2030; ms += 250)
            TrackSample(
              ms: ms,
              box: const IdentificationBox(
                x: 0.3,
                y: 0.5,
                width: 0.2,
                height: 0.1,
              ),
            ),
        ],
      ),
    ]).single;
    expect(run.keys.first.ms, 1100);
    expect(run.startMs, 1030);
    expect(run.stretchStartMs, 1030);
  });

  group('each run knows its track\'s stretch (issue #5375)', () {
    test('a run over the whole track has the track\'s ends', () {
      final run = runs([track('a', confident: true)]).single;
      expect(run.stretchStartMs, 1000);
      expect(run.stretchEndMs, 2000);
    });

    test('a run split off inside its stretch starts at its first key', () {
      final flipping = track('a', confident: true, endMs: 3000).copyWith(
        path: [
          for (var ms = 1000; ms <= 3000; ms += 250)
            TrackSample(
              ms: ms,
              box: IdentificationBox(
                x: 0.3,
                y: ms < 1500 ? 0.5 : 0.0,
                width: 0.2,
                height: 0.1,
              ),
            ),
        ],
      );
      final last = runs([flipping]).last;
      expect(last.startMs, last.keys.first.ms);
    });

    test(
      'runs split by a pill changing sides fade only at the fish\'s own ends',
      () {
        final flipping = track('a', confident: true, endMs: 3000).copyWith(
          path: [
            for (var ms = 1000; ms <= 3000; ms += 250)
              TrackSample(
                ms: ms,
                box: IdentificationBox(
                  x: 0.3,
                  y: ms < 1500 ? 0.5 : 0.0,
                  width: 0.2,
                  height: 0.1,
                ),
              ),
          ],
        );
        final result = runs([flipping]);
        expect(result.length, greaterThanOrEqualTo(2));
        // Faded at the fish's own ends, never where the pill changed sides.
        expect(result.first.stretchStartMs, 1000);
        expect(result.last.stretchEndMs, 3000);
        for (var k = 1; k < result.length; k++) {
          expect(
            result[k - 1].stretchEndMs,
            greaterThanOrEqualTo(result[k - 1].endMs + labelFadeMs),
          );
          expect(
            result[k].stretchStartMs,
            lessThanOrEqualTo(result[k].startMs - labelFadeMs),
          );
        }
      },
    );

    test('a fish in view from the video\'s start fades in from 0 ms, as '
        'the viewer draws it', () {
      final run = runs([
        track('a', confident: true, startMs: 0, endMs: 1000),
      ]).single;
      expect(run.stretchStartMs, 0);
      // Its first key is at 100 ms, at 0 ms it is not yet drawn.
      expect(run.keys.first.ms, 100);
      expect(run.startMs, 0);
    });

    group('one fish followed twice', () {
      final followed = track('a', confident: true, startMs: 0, endMs: 4000);

      /// A tag's track of the same fish, over [followed]'s boxes.
      MediaIdentification tagged(int fromMs, int toMs) =>
          track(
            'b',
            startMs: fromMs,
            endMs: toMs,
            decision: IdentificationDecision.accepted,
            decidedSpeciesId: 'sp_b',
          ).copyWith(
            path: [
              for (final s in followed.path)
                if (s.ms >= fromMs && s.ms <= toMs) s,
            ],
          );

      void expectNoOverlap(List<LabelRun> result) {
        for (var k = 1; k < result.length; k++) {
          expect(
            result[k].startMs,
            greaterThanOrEqualTo(result[k - 1].endMs),
            reason: 'run $k',
          );
        }
      }

      test('a name starting under a suggestion the export never draws fades '
          'in', () {
        final suggestion = track(
          's',
          confident: false,
          startMs: 0,
          endMs: 4000,
        );
        final named = track('a', confident: true, startMs: 2000, endMs: 4000)
            .copyWith(
              path: [
                for (final s in suggestion.path)
                  if (s.ms >= 2000) s,
              ],
            );
        final run = runs([suggestion, named]).single;
        expect(run.label.kind, TrackLabelKind.confident);
        expect(run.startMs, 2000);
        expect(run.stretchStartMs, 2000);
      });

      test('both detections ending within one step still fade out', () {
        const box = IdentificationBox(x: 0.3, y: 0.5, width: 0.2, height: 0.1);
        List<TrackSample> samples(int fromMs, int lastMs) => [
          for (var ms = fromMs; ms < lastMs - 200; ms += 250)
            TrackSample(ms: ms, box: box),
          TrackSample(ms: lastMs, box: box),
        ];
        final a = track('a', confident: true).copyWith(path: samples(0, 1995));
        final b = track(
          'b',
          decision: IdentificationDecision.accepted,
          decidedSpeciesId: 'sp_b',
        ).copyWith(path: samples(1000, 1990));
        final last = runs([a, b]).last;
        expect(last.keys.last.ms, 1900);
        expect(last.stretchEndMs, 1995);
      });

      test('a tag starting under a name shown in full does not fade in', () {
        final result = runs([followed, tagged(2000, 4000)]);
        expectNoOverlap(result);
        final tag = result.singleWhere(
          (r) => r.label.kind == TrackLabelKind.accepted,
        );
        expect(tag.startMs, 2100);
        expect(
          tag.stretchStartMs,
          lessThanOrEqualTo(tag.startMs - labelFadeMs),
        );
      });

      test('a tag ending under a name still shown does not fade out, nor '
          'does the name fade back in', () {
        final result = runs([followed, tagged(1000, 2000)]);
        expectNoOverlap(result);
        final tag = result.singleWhere(
          (r) => r.label.kind == TrackLabelKind.accepted,
        );
        expect(tag.stretchEndMs, greaterThanOrEqualTo(tag.endMs + labelFadeMs));
        final after = result.lastWhere(
          (r) => r.label.kind == TrackLabelKind.confident,
        );
        expect(after.startMs, greaterThanOrEqualTo(2000));
        expect(
          after.stretchStartMs,
          lessThanOrEqualTo(after.startMs - labelFadeMs),
        );
      });
    });

    test('a photo\'s run never fades', () {
      final run = photoLabelRuns(
        shown: [identification('a').copyWith(confident: true)],
        unconfirmedSpeciesIds: const {},
        frame: frame,
        scale: 1.5,
      ).single;
      expect(run.stretchStartMs, lessThanOrEqualTo(-labelFadeMs));
      expect(run.stretchEndMs, greaterThanOrEqualTo(run.endMs + labelFadeMs));
    });
  });

  group('photoLabelRuns', () {
    test(
      'a photo\'s named fish is one key at its box, suggestions left out',
      () {
        final result = photoLabelRuns(
          shown: [
            identification('a').copyWith(
              confident: true,
              box: const IdentificationBox(
                x: 0.4,
                y: 0.5,
                width: 0.2,
                height: 0.2,
              ),
            ),
            identification('b').copyWith(
              confident: false,
              box: const IdentificationBox(
                x: 0.1,
                y: 0.1,
                width: 0.1,
                height: 0.1,
              ),
            ),
          ],
          unconfirmedSpeciesIds: const {},
          frame: frame,
          scale: 1.5,
        );
        expect(result, hasLength(1));
        final key = result.single.keys.single;
        expect(key.dot.dx, closeTo(0.5 * frame.width, 0.5));
        expect(key.dot.dy, closeTo(0.6 * frame.height, 0.5));
      },
    );
  });
}
