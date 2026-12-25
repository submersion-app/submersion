import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/presentation/render/lake_path_lines.dart';

void main() {
  group('thinnedPathIndices', () {
    test('keeps only the ends of a straight line', () {
      final line = [
        for (var i = 0; i < 100; i++)
          vm.Vector3(i.toDouble(), -i / 2, i.toDouble()),
      ];
      expect(thinnedPathIndices(line, 0.2), [0, 99]);
    });

    test('keeps a point farther off than the tolerance, drops a nearer '
        'one', () {
      List<vm.Vector3> bent(double off) => [
        vm.Vector3(0, 0, 0),
        vm.Vector3(5, off, 0),
        vm.Vector3(10, 0, 0),
      ];
      expect(thinnedPathIndices(bent(0.3), 0.2), [0, 1, 2]);
      expect(thinnedPathIndices(bent(0.1), 0.2), [0, 2]);
    });

    test('keeps the far end of a path that turns back on itself', () {
      final there = [
        vm.Vector3(0, 0, 0),
        vm.Vector3(50, 0, 0),
        vm.Vector3(10, 0, 0),
      ];
      expect(thinnedPathIndices(there, 0.2), [0, 1, 2]);
    });

    test('keeps the shape of a closed loop', () {
      final loop = [
        for (var i = 0; i <= 360; i++)
          vm.Vector3(
            20 * math.cos(i * math.pi / 180),
            0,
            20 * math.sin(i * math.pi / 180),
          ),
      ];
      final kept = thinnedPathIndices(loop, 0.2);
      expect(kept.length, inInclusiveRange(8, 60));
      expect((kept.first, kept.last), (0, 360));
      // Every dropped point is still within the tolerance of the line.
      for (var k = 1; k < kept.length; k++) {
        final a = loop[kept[k - 1]], b = loop[kept[k]];
        for (var i = kept[k - 1] + 1; i < kept[k]; i++) {
          final along = b - a;
          final t = ((loop[i] - a).dot(along) / along.length2).clamp(0.0, 1.0);
          expect((loop[i] - (a + along * t)).length, lessThanOrEqualTo(0.2001));
        }
      }
    });

    test('leaves short lists alone', () {
      expect(thinnedPathIndices([], 0.2), isEmpty);
      expect(thinnedPathIndices([vm.Vector3.zero()], 0.2), [0]);
      expect(thinnedPathIndices([vm.Vector3.zero(), vm.Vector3.zero()], 0.2), [
        0,
        1,
      ]);
    });

    test('a long dive on the spot costs two points', () {
      final still = List.generate(3600, (_) => vm.Vector3(1, -20, 3));
      expect(thinnedPathIndices(still, 0.2), [0, 3599]);
    });
  });

  group('LakeLineRefresh', () {
    const size = ui.Size(800, 600);

    test('is due once for each view, not for every frame', () {
      final refresh = LakeLineRefresh();
      var view = vm.Matrix4.identity();
      expect(refresh.due(size, (_) => view), isTrue);
      // The camera hands out a new, equal matrix each frame.
      view = vm.Matrix4.identity();
      expect(refresh.due(size, (_) => view), isFalse);
      view = vm.Matrix4.translationValues(1, 0, 0);
      expect(refresh.due(size, (_) => view), isTrue);
      expect(refresh.due(const ui.Size(800, 500), (_) => view), isTrue);
      expect(refresh.due(const ui.Size(800, 500), (_) => view), isFalse);
    });

    test('is due again for new lines', () {
      final refresh = LakeLineRefresh();
      vm.Matrix4 view(ui.Size _) => vm.Matrix4.identity();
      expect(refresh.due(size, view), isTrue);
      refresh.reset();
      expect(refresh.due(size, view), isTrue);
    });

    test('never asks a view without an area for its transform, which would '
        'throw', () {
      final refresh = LakeLineRefresh();
      vm.Matrix4 none(ui.Size _) => throw StateError('no projection');
      expect(refresh.due(const ui.Size(800, 0), none), isFalse);
      expect(refresh.due(ui.Size.zero, none), isFalse);
      // Back at its size it draws at once.
      expect(refresh.due(size, (_) => vm.Matrix4.identity()), isTrue);
    });
  });
}
