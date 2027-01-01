import 'dart:typed_data';

/// Which pixels of a stamp photo are ink: one byte per pixel, row by row.
class StampMask {
  StampMask._(this.width, this.height, this._bits);

  /// A mask of [width] by [height] pixels with no ink.
  factory StampMask.blank(int width, int height) =>
      StampMask._(width, height, Uint8List(width * height));

  final int width;
  final int height;
  final Uint8List _bits;

  /// Whether the pixel at [x], [y] is ink; outside the mask is paper.
  bool at(int x, int y) =>
      x >= 0 && y >= 0 && x < width && y < height && _bits[y * width + x] != 0;

  void set(int x, int y) => _bits[y * width + x] = 1;

  void clear(int x, int y) => _bits[y * width + x] = 0;

  /// The number of ink pixels.
  int get inkCount {
    var n = 0;
    for (final b in _bits) {
      n += b;
    }
    return n;
  }
}
