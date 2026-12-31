import 'dart:typed_data';

/// The part of a decoded [size] x [size] RGBA tile that lies under a virtual
/// tile [dz] levels below it, at column [fx] and row [fy] of that split.
///
/// The cut carries one border pixel on each side (repeated at the parent's
/// edge), so neighbouring cut-outs interpolate and shade without seams. The
/// result is `(rgba, edge)` with `edge = (inner >> dz) + 2`, where `inner`
/// is the parent's own pixels; pass it to a mesh job with `pad: 1`.
///
/// A parent with a border of its own ([pad] pixels on every side, see
/// `DecodedTile.pad`) is cut from its inner pixels, and at its edge the cut
/// takes the parent's border, the real neighbour, in place of a repeat.
(Uint8List, int) cutTile(
  Uint8List rgba,
  int size,
  int dz,
  int fx,
  int fy, {
  int pad = 0,
}) {
  final inner = size - 2 * pad;
  if (pad < 0 || dz < 1 || inner < 1 || (inner >> dz) < 1) {
    throw ArgumentError.value(dz, 'dz', 'tile too small to cut');
  }
  if (rgba.length != size * size * 4) {
    throw ArgumentError.value(rgba.length, 'rgba', 'not size x size RGBA');
  }
  final splits = 1 << dz;
  if (fx < 0 || fy < 0 || fx >= splits || fy >= splits) {
    throw RangeError('cut ($fx, $fy) outside the $splits x $splits split');
  }
  final k = inner >> dz;
  final m = k + 2;
  final out = Uint8List(m * m * 4);
  final x0 = pad + fx * k - 1, y0 = pad + fy * k - 1;
  for (var y = 0; y < m; y++) {
    final sy = (y0 + y).clamp(0, size - 1);
    for (var x = 0; x < m; x++) {
      final sx = (x0 + x).clamp(0, size - 1);
      final from = (sy * size + sx) * 4;
      final to = (y * m + x) * 4;
      out[to] = rgba[from];
      out[to + 1] = rgba[from + 1];
      out[to + 2] = rgba[from + 2];
      out[to + 3] = rgba[from + 3];
    }
  }
  return (out, m);
}
