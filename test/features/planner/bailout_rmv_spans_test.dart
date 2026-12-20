import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/planner/domain/services/bailout_rmv_phases.dart';

void main() {
  group('bailoutRmvSpans (#5646)', () {
    test('problem solving inside the hypercapnia phase, then stressed to the '
        'end of the first deco stop, then deco', () {
      final spans = bailoutRmvSpans(
        phases: const BailoutRmvPhases(
          hypercapniaAmv: 60,
          hypercapniaSeconds: 240,
          stressedAmv: 30,
          decoAmv: 15,
          stressedUntilSeconds: 600,
        ),
        holdSeconds: 60,
        ttsSeconds: 1200,
      );
      expect(
        [for (final s in spans) (s.kind, s.startSeconds, s.endSeconds, s.amv)],
        [
          (BailoutRmvPhaseKind.problemSolving, 0, 60, 60.0),
          (BailoutRmvPhaseKind.hypercapnia, 60, 240, 60.0),
          (BailoutRmvPhaseKind.stressed, 240, 600, 30.0),
          (BailoutRmvPhaseKind.deco, 600, 1200, 15.0),
        ],
      );
    });

    test('without hypercapnia or hold: stressed, then deco', () {
      final spans = bailoutRmvSpans(
        phases: const BailoutRmvPhases(
          hypercapniaAmv: 30,
          hypercapniaSeconds: 0,
          stressedAmv: 30,
          decoAmv: 15,
          stressedUntilSeconds: 300,
        ),
        holdSeconds: 0,
        ttsSeconds: 900,
      );
      expect(
        [for (final s in spans) s.kind],
        [BailoutRmvPhaseKind.stressed, BailoutRmvPhaseKind.deco],
      );
    });

    test('no deco stop leaves one stressed span to the surface', () {
      final spans = bailoutRmvSpans(
        phases: const BailoutRmvPhases(
          hypercapniaAmv: 30,
          hypercapniaSeconds: 0,
          stressedAmv: 30,
          decoAmv: 15,
        ),
        holdSeconds: 0,
        ttsSeconds: 300,
      );
      expect(spans, hasLength(1));
      expect(spans.single.kind, BailoutRmvPhaseKind.stressed);
      expect(spans.single.endSeconds, 300);
    });

    test('a hold longer than the hypercapnia phase changes rate inside it', () {
      final spans = bailoutRmvSpans(
        phases: const BailoutRmvPhases(
          hypercapniaAmv: 60,
          hypercapniaSeconds: 60,
          stressedAmv: 30,
          decoAmv: 15,
          stressedUntilSeconds: 600,
        ),
        holdSeconds: 120,
        ttsSeconds: 900,
      );
      expect(
        [for (final s in spans) (s.kind, s.amv)],
        [
          (BailoutRmvPhaseKind.problemSolving, 60.0),
          (BailoutRmvPhaseKind.problemSolving, 30.0),
          (BailoutRmvPhaseKind.stressed, 30.0),
          (BailoutRmvPhaseKind.deco, 15.0),
        ],
      );
    });

    test('nothing to show without an ascent', () {
      expect(
        bailoutRmvSpans(
          phases: const BailoutRmvPhases(
            hypercapniaAmv: 30,
            hypercapniaSeconds: 0,
            stressedAmv: 30,
            decoAmv: 15,
          ),
          holdSeconds: 0,
          ttsSeconds: 0,
        ),
        isEmpty,
      );
    });
  });
}
