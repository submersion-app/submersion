import 'dart:math' as math;
import 'dart:ui' show Rect, Size;

import 'package:submersion/features/media/presentation/widgets/justified_row_packer.dart';

/// Where each of Home's recent media goes in a panel of [size], given each
/// item's shape in [ratios] (width / height), newest first (issue #5258).
///
/// The rows are the library's justified rows ([packJustifiedRows]): every
/// item at its own shape, a full row ending flush with the panel edge. A
/// panel has a fixed height, so this tries each number of rows from one up
/// to as many as fit at [minRowHeight], packing each at an equal share of
/// the height, and shrinks any that come out taller than the panel to fit,
/// keeping every shape. It keeps the count that shows the most items, and
/// among those the one that fills the most of the panel: a full panel gets
/// the old grid's density, a few photos are shown as large as they fit.
///
/// [minTileWidth] keeps a sliver of an item wide enough to tap: the
/// packer draws one narrower than it at that width, cropped to fit.
///
/// The result holds one rect per item shown, in the order of [ratios]: the
/// newest items, as many as the rows hold. Items past them are not shown.
List<Rect> layoutHomeMedia({
  required List<double> ratios,
  required Size size,
  required double gap,
  required double minRowHeight,
  double minTileWidth = 0,
}) {
  if (ratios.isEmpty || size.width <= 0 || size.height <= 0) return const [];
  final maxRows = math.max(
    1,
    ((size.height + gap) / (minRowHeight + gap)).floor(),
  );
  var best = const <Rect>[];
  var bestCover = 0.0;
  for (var count = 1; count <= maxRows; count++) {
    final rects = _rowsAt(ratios, size, gap, count, minTileWidth);
    final cover = rects.fold(0.0, (sum, r) => sum + r.width * r.height);
    // A hair more cover is a tie, which the fewer rows keep.
    if (rects.length > best.length ||
        (rects.length == best.length && cover > bestCover + 0.5)) {
      best = rects;
      bestCover = cover;
    }
  }
  return best;
}

/// The first [count] justified rows of [ratios] packed at an equal share of
/// [size]'s height, shrunk to fit it if they come out taller.
List<Rect> _rowsAt(
  List<double> ratios,
  Size size,
  double gap,
  int count,
  double minTileWidth,
) {
  final rows = packJustifiedRows(
    ratios: ratios,
    paneWidth: size.width,
    targetHeight: (size.height - gap * (count - 1)) / count,
    gap: gap,
    minTileWidth: minTileWidth,
  ).take(count).toList();
  final height =
      rows.fold(0.0, (sum, r) => sum + r.height) + gap * (rows.length - 1);
  final scale = height > size.height ? size.height / height : 1.0;
  final rects = <Rect>[];
  var y = 0.0;
  for (final row in rows) {
    var x = 0.0;
    for (final width in row.widths) {
      rects.add(
        Rect.fromLTWH(x * scale, y * scale, width * scale, row.height * scale),
      );
      x += width + gap;
    }
    y += row.height + gap;
  }
  return rects;
}
