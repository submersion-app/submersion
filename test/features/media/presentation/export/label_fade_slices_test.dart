import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/presentation/export/label_fade_slices.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';

/// An exported name fades through pre-faded images, one short slice at a
/// time, as the viewer's label does (issue #5375).
void main() {
  /// [slices] are in order and leave no hole between them.
  void expectContiguous(List<FadeSlice> slices) {
    for (var k = 1; k < slices.length; k++) {
      expect(slices[k].startMs, slices[k - 1].endMs, reason: 'slice $k');
    }
    for (final s in slices) {
      expect(s.endMs, greaterThan(s.startMs));
      expect(s.level, inInclusiveRange(1, exportFadeLevels));
    }
  }

  test('fades in, holds in full, then fades out, inside its run', () {
    final slices = labelFadeSlices(
      startMs: 1000,
      endMs: 3000,
      stretchStartMs: 1000,
      stretchEndMs: 3000,
    );
    expectContiguous(slices);
    // Nothing drawn on the stretch's first moment, as in the viewer: the
    // first slice starts one step in, and the last ends one step short.
    expect(slices.first.startMs, 1000 + exportFadeSliceMs);
    expect(slices.last.endMs, 3000 - exportFadeSliceMs);
    final full = slices.where((s) => s.level == exportFadeLevels).toList();
    expect(full, hasLength(1));
    expect(full.single.startMs, lessThanOrEqualTo(1000 + labelFadeMs));
    expect(full.single.endMs, greaterThanOrEqualTo(3000 - labelFadeMs));
    final at = slices.indexOf(full.single);
    for (var k = 1; k <= at; k++) {
      expect(slices[k].level, greaterThan(slices[k - 1].level));
    }
    for (var k = at + 1; k < slices.length; k++) {
      expect(slices[k].level, lessThan(slices[k - 1].level));
    }
    // About one output frame a step.
    for (final s in slices.where((s) => s.level < exportFadeLevels)) {
      expect(s.endMs - s.startMs, lessThanOrEqualTo(2 * exportFadeSliceMs));
    }
  });

  test('a run split off inside its stretch is drawn in full, no fade', () {
    // A pill that flipped to the other side of its animal, say.
    expect(
      labelFadeSlices(
        startMs: 1500,
        endMs: 2500,
        stretchStartMs: 1000,
        stretchEndMs: 3000,
      ),
      [(startMs: 1500, endMs: 2500, level: exportFadeLevels)],
    );
  });

  test('a run that starts mid fade picks the fade up where it is', () {
    final slices = labelFadeSlices(
      startMs: 1100,
      endMs: 2000,
      stretchStartMs: 1000,
      stretchEndMs: 3000,
    );
    expectContiguous(slices);
    expect(slices.first.startMs, 1100);
    expect(slices.first.level, greaterThan(exportFadeLevels ~/ 2));
    expect(slices.first.level, lessThan(exportFadeLevels));
  });

  test('a stretch under 300 ms never reaches full strength', () {
    final slices = labelFadeSlices(
      startMs: 1000,
      endMs: 1200,
      stretchStartMs: 1000,
      stretchEndMs: 1200,
    );
    expectContiguous(slices);
    expect(slices, isNotEmpty);
    expect(slices.every((s) => s.level < exportFadeLevels), isTrue);
  });

  test('a run with no time in it has no slices', () {
    expect(
      labelFadeSlices(
        startMs: 1000,
        endMs: 1000,
        stretchStartMs: 0,
        stretchEndMs: 2000,
      ),
      isEmpty,
    );
  });
}
