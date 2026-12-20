import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_level_line.dart';

/// The dashed level line both trim views draw (issue #5902).
void main() {
  const color = Color(0xFF808080);

  List<_Line> paintFrom(double fromX, double toX) {
    final canvas = _LineCanvas();
    paintTrimLevelLine(canvas, y: 10, fromX: fromX, toX: toX, color: color);
    return canvas.lines;
  }

  test('dashes run from start to end at one height, 4 on and 4 off', () {
    final lines = paintFrom(0, 30);
    expect(
      [for (final l in lines) (l.from, l.to)],
      const [
        (Offset(0, 10), Offset(4, 10)),
        (Offset(8, 10), Offset(12, 10)),
        (Offset(16, 10), Offset(20, 10)),
        (Offset(24, 10), Offset(28, 10)),
      ],
    );
    for (final l in lines) {
      expect(l.color, color.toARGB32());
      expect(l.width, 1);
    }
  });

  test('the last dash stops at the end', () {
    final lines = paintFrom(0, 26);
    expect(lines.last.from, const Offset(24, 10));
    expect(lines.last.to, const Offset(26, 10));
  });

  test('the dash matches the behind view', () {
    expect(kTrimLevelDash, 4);
  });
}

class _Line {
  _Line(this.from, this.to, this.color, this.width);
  final Offset from;
  final Offset to;
  final int color;
  final double width;
}

class _LineCanvas implements Canvas {
  final List<_Line> lines = [];

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) =>
      lines.add(_Line(p1, p2, paint.color.toARGB32(), paint.strokeWidth));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
