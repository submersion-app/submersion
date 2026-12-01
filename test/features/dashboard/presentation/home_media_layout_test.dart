import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dashboard/presentation/home_media_layout.dart';

const _gap = 4.0;

List<Rect> _layout(List<double> ratios, Size size) =>
    layoutHomeMedia(ratios: ratios, size: size, gap: _gap, minRowHeight: 72);

void main() {
  test('nothing to lay out, or no room, places nothing', () {
    expect(_layout(const [], const Size(400, 140)), isEmpty);
    expect(_layout(const [1.5], Size.zero), isEmpty);
  });

  test('every item shown keeps its own shape', () {
    const ratios = [1.5, 2 / 3, 16 / 9, 4 / 3, 2 / 3, 1.5, 1.0, 16 / 9];
    final rects = _layout(ratios, const Size(400, 140));
    expect(rects, isNotEmpty);
    for (var i = 0; i < rects.length; i++) {
      expect(
        rects[i].width / rects[i].height,
        moreOrLessEquals(ratios[i], epsilon: 0.02),
        reason: 'item $i',
      );
    }
  });

  test('everything sits inside the panel', () {
    const ratios = [1.5, 2 / 3, 16 / 9, 4 / 3, 2 / 3, 1.5, 1.0, 16 / 9];
    for (final size in const [Size(400, 140), Size(260, 300), Size(900, 90)]) {
      for (final r in _layout(ratios, size)) {
        expect(r.left, greaterThanOrEqualTo(-0.01), reason: '$size');
        expect(r.top, greaterThanOrEqualTo(-0.01), reason: '$size');
        expect(r.right, lessThanOrEqualTo(size.width + 0.01), reason: '$size');
        expect(
          r.bottom,
          lessThanOrEqualTo(size.height + 0.01),
          reason: '$size',
        );
      }
    }
  });

  test('a full row ends flush with the panel edge', () {
    final rects = _layout(List.filled(12, 1.5), const Size(400, 140));
    final firstRowTop = rects.first.top;
    final row = rects.where((r) => (r.top - firstRowTop).abs() < 0.01);
    expect(
      row.map((r) => r.right).reduce((a, b) => a > b ? a : b),
      moreOrLessEquals(400, epsilon: 0.5),
    );
  });

  test('items are shown in order, the newest first, with none skipped', () {
    final rects = _layout(List.filled(12, 1.5), const Size(400, 140));
    // The rects are the first items of the list, read left to right and
    // top to bottom.
    for (var i = 1; i < rects.length; i++) {
      final prev = rects[i - 1];
      final cur = rects[i];
      final sameRow = (cur.top - prev.top).abs() < 0.01;
      if (sameRow) {
        expect(cur.left, greaterThan(prev.left));
      } else {
        expect(cur.top, greaterThan(prev.top));
      }
    }
  });

  test('a tall panel with plenty of media takes more than one row', () {
    final rects = _layout(List.filled(12, 1.5), const Size(400, 300));
    final rows = rects.map((r) => r.top.round()).toSet();
    expect(rows.length, greaterThan(1));
  });

  test('a few photos in a tall panel are all shown, as large as fits', () {
    final rects = _layout(const [1.5, 1.5], const Size(400, 300));
    expect(rects, hasLength(2));
    // Both on one row, flush with the edge: (400 - 4) / 3 tall.
    expect(rects[0].height, moreOrLessEquals(132, epsilon: 0.01));
    expect(rects[1].right, moreOrLessEquals(400, epsilon: 0.5));
  });

  test('a sliver of an item is drawn at least the minimum tile width', () {
    final rects = layoutHomeMedia(
      ratios: const [1 / 3, 1.5, 1.5, 1.5],
      size: const Size(400, 72),
      gap: _gap,
      minRowHeight: 72,
      minTileWidth: 40,
    );
    expect(rects.first.width, greaterThanOrEqualTo(40 - 0.01));
  });

  test('a 9:16 phone video at the shortest row is not widened', () {
    final rects = layoutHomeMedia(
      ratios: const [9 / 16],
      size: const Size(400, 72),
      gap: _gap,
      minRowHeight: 72,
      minTileWidth: 40,
    );
    expect(
      rects.single.width / rects.single.height,
      moreOrLessEquals(9 / 16, epsilon: 0.01),
    );
  });

  test('a lone portrait photo stands at the panel height, uncropped', () {
    final rects = _layout(const [2 / 3], const Size(400, 140));
    expect(rects, hasLength(1));
    expect(rects.single.height, moreOrLessEquals(140, epsilon: 0.01));
    expect(rects.single.width, moreOrLessEquals(140 * 2 / 3, epsilon: 0.01));
  });

  test('a panorama wider than the panel is shrunk to fit, not cropped', () {
    final rects = _layout(const [3.0], const Size(300, 140));
    expect(rects, hasLength(1));
    expect(rects.single.width, lessThanOrEqualTo(300.01));
    expect(
      rects.single.width / rects.single.height,
      moreOrLessEquals(3, epsilon: 0.01),
    );
  });
}
