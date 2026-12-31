import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/domain/entities/label_mode.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';

import '../data/identification_fixtures.dart';

/// A label fades in and out over [labelFadeMs] at the ends of its track's
/// unbroken stretch, in video time, rather than blipping (issue #5375).
void main() {
  /// [base] without the samples from [fromMs] to [toMs].
  MediaIdentification without(MediaIdentification base, int fromMs, int toMs) =>
      base.copyWith(
        path: [
          for (final s in base.path)
            if (s.ms < fromMs || s.ms > toMs) s,
        ],
      );

  group('fadeOpacity', () {
    test('rises over the first 150 ms and falls over the last', () {
      expect(labelFadeMs, 150);
      expect(fadeOpacity(1000, 1000, 2000), 0);
      expect(fadeOpacity(1075, 1000, 2000), closeTo(0.5, 1e-9));
      expect(fadeOpacity(1150, 1000, 2000), 1);
      expect(fadeOpacity(1500, 1000, 2000), 1);
      expect(fadeOpacity(1925, 1000, 2000), closeTo(0.5, 1e-9));
      expect(fadeOpacity(2000, 1000, 2000), 0);
    });

    test('is nothing outside the stretch', () {
      expect(fadeOpacity(900, 1000, 2000), 0);
      expect(fadeOpacity(2100, 1000, 2000), 0);
    });
  });

  group('visibleStretchAt', () {
    test('is the whole track when nothing breaks it', () {
      final t = track('a', startMs: 1000, endMs: 2000);
      expect(visibleStretchAt(t, 1500), (startMs: 1000, endMs: 2000));
      expect(visibleStretchAt(t, 999), isNull);
      expect(visibleStretchAt(t, 2001), isNull);
    });

    test('rides over a gap the labels bridge, with no dip', () {
      // 1500 to 2250: a 750 ms step, inside labelMaxGapMs.
      final t = without(track('a', startMs: 0, endMs: 4000), 1750, 2000);
      expect(visibleStretchAt(t, 1800), (startMs: 0, endMs: 4000));
      final label = labelsAt([t], 1800, playing: true).single;
      expect(label.opacity, 1);
    });

    test('a longer gap ends one stretch and starts another', () {
      // 1250 to 2750: a 1500 ms step, longer than labelMaxGapMs.
      final t = without(track('a', startMs: 0, endMs: 4000), 1500, 2500);
      expect(visibleStretchAt(t, 1000), (startMs: 0, endMs: 1250));
      expect(visibleStretchAt(t, 3000), (startMs: 2750, endMs: 4000));
      expect(visibleStretchAt(t, 2000), isNull);
    });
  });

  group('labelsAt', () {
    test('carries the fade opacity', () {
      final label = labelsAt([track('a')], 1075, playing: true).single;
      expect(label.opacity, closeTo(0.5, 1e-9));
      expect(labelsAt([track('a')], 1500, playing: true).single.opacity, 1);
    });

    test('draws nothing at opacity 0, so no unseen pill takes a tap', () {
      expect(labelsAt([track('a')], 1000, playing: false), isEmpty);
      expect(labelsAt([track('a')], 2000, playing: true), isEmpty);
    });

    test('a stretch under 300 ms peaks below full at its middle', () {
      final short = track('s', startMs: 1000, endMs: 1250);
      final peak = labelsAt([short], 1125, playing: true).single.opacity;
      expect(peak, closeTo(125 / 150, 1e-9));
      for (var ms = 1001; ms < 1250; ms += 7) {
        final labels = labelsAt([short], ms, playing: true);
        expect(labels.single.opacity, lessThanOrEqualTo(peak), reason: '$ms');
      }
    });
  });

  group('an animal followed twice fades as one', () {
    final followed = track('a', startMs: 0, endMs: 4000);

    /// [followed]'s samples from [fromMs] to [toMs] as track [id].
    MediaIdentification part(
      String id,
      int fromMs,
      int toMs, {
      IdentificationDecision decision = IdentificationDecision.undecided,
      bool confident = true,
      bool suggestable = true,
    }) =>
        track(
          id,
          startMs: fromMs,
          endMs: toMs,
          decision: decision,
          decidedSpeciesId: decision == IdentificationDecision.accepted
              ? 'sp_b'
              : null,
          confident: confident,
          suggestable: suggestable,
        ).copyWith(
          path: [
            for (final s in followed.path)
              if (s.ms >= fromMs && s.ms <= toMs) s,
          ],
        );

    test('handed from one detection to another with a short overlap, the '
        'pill does not dim', () {
      final first = part('a', 0, 2000);
      final second = part(
        'b',
        1750,
        4000,
        decision: IdentificationDecision.accepted,
      );
      final label = labelsAt([first, second], 1875, playing: true).single;
      expect(label.kind, TrackLabelKind.accepted);
      expect(label.opacity, 1);
    });

    test('a label carries the animal\'s fade edges, its detections taken '
        'together', () {
      final first = part('a', 0, 2000);
      final second = part(
        'b',
        1750,
        4000,
        decision: IdentificationDecision.accepted,
      );
      final label = labelsAt([first, second], 3900, playing: true).single;
      expect(label.fadeToMs, 4000);
      expect(label.opacity, closeTo(100 / 150, 1e-9));
      final near = labelsAt([part('c', 1000, 3000)], 1050, playing: true);
      expect(near.single.fadeFromMs, 1000);
    });

    test('a dot shown only while paused lends no strength to a fading '
        'pill', () {
      final unnamed = part('u', 0, 4000, confident: false, suggestable: false);
      final named = part('n', 2000, 4000);
      final paused = labelsAt([unnamed, named], 2030, playing: false).single;
      final playing = labelsAt([unnamed, named], 2030, playing: true).single;
      expect(paused.kind, TrackLabelKind.confident);
      expect(paused.opacity, closeTo(playing.opacity, 1e-9));
      expect(paused.opacity, closeTo(0.2, 1e-9));
    });
  });

  group('an animal followed twice, and a long track', () {
    test('one animal followed twice keeps its pill at the stronger of the '
        'two, not a blink as a tag starts', () {
      final followed = track('a', startMs: 0, endMs: 4000);
      final tagged =
          track(
            'b',
            startMs: 2000,
            endMs: 4000,
            decision: IdentificationDecision.accepted,
            decidedSpeciesId: 'sp_b',
          ).copyWith(
            path: [
              for (final s in followed.path)
                if (s.ms >= 2000) s,
            ],
          );
      final label = labelsAt([followed, tagged], 2030, playing: true).single;
      expect(label.kind, TrackLabelKind.accepted);
      expect(label.opacity, 1);
    });

    test('every moment of a track fades as its whole stretch says, so the '
        'nearby look starts no fade early', () {
      final t = track('a', startMs: 1000, endMs: 2000);
      for (var ms = 1001; ms < 2000; ms++) {
        final labels = labelsAt([t], ms, playing: true);
        expect(
          labels.single.opacity,
          closeTo(fadeOpacity(ms, 1000, 2000), 1e-9),
          reason: '$ms',
        );
      }
    });

    test('a dot shown only while paused is drawn in full, not faded', () {
      final unnamed = track('c', suggestable: false, confident: false);
      // Paused 30 ms into its track: a playing frame draws no dot here.
      final dot = labelsAt([unnamed], 1030, playing: false).single;
      expect(dot.kind, TrackLabelKind.dot);
      expect(dot.opacity, 1);
      // All life dots every animal while playing too: those fade.
      final allLife = labelsAt(
        [unnamed],
        1030,
        playing: true,
        mode: LabelMode.allLife,
      ).single;
      expect(allLife.opacity, closeTo(0.2, 1e-9));
    });

    test('a long track fades as its whole stretch says', () {
      final long = track('l', startMs: 0, endMs: 600000);
      for (final ms in [10, 75, 149, 300000, 599900, 599990]) {
        final stretch = visibleStretchAt(long, ms)!;
        expect(
          labelsAt([long], ms, playing: true).single.opacity,
          closeTo(fadeOpacity(ms, stretch.startMs, stretch.endMs), 1e-9),
          reason: '$ms',
        );
      }
    });
  });

  test('a photo label is always at full strength', () {
    final labels = photoLabels([identification('photo')]);
    expect(labels, isNotEmpty);
    expect(labels.every((l) => l.opacity == 1), isTrue);
  });
}
