import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// A decoded tile: straight RGBA, Terrarium encoded, [size] x [size].
class DecodedTile {
  const DecodedTile(this.rgba, this.size, {this.pad = 0});

  final Uint8List rgba;
  final int size;

  /// Border pixels on every side: the tile itself is the inner
  /// `size - 2 * pad` pixels, and the border holds what lies just beyond
  /// its edge, so neighbouring tiles meet at the same height.
  final int pad;
}

/// Turns the bytes of an archive tile (the lake pack stores lossless WebP)
/// into RGBA pixels. Pure Dart, so it also runs in a worker isolate and on
/// the web; the renderer may supply a faster platform decoder instead.
typedef TileImageDecoder = DecodedTile? Function(Uint8List bytes);

/// Decodes any format the `image` package knows (WebP, PNG, ...). Returns
/// null for bytes that are no image or not square, never throws on bad data.
DecodedTile? decodeTileImage(Uint8List bytes) {
  final img.Image? image;
  try {
    image = img.decodeImage(bytes);
  } on Object {
    return null;
  }
  if (image == null || image.width != image.height || image.width < 1) {
    return null;
  }
  final rgba = image
      .convert(numChannels: 4, format: img.Format.uint8)
      .getBytes(order: img.ChannelOrder.rgba);
  return DecodedTile(Uint8List.fromList(rgba), image.width);
}

/// Elevation in metres for one Terrarium pixel, or NaN where the tile has no
/// data (the pack writes the lowest value there).
double terrariumElevation(int r, int g, int b) {
  final e = r * 256.0 + g + b / 256.0 - 32768.0;
  return e <= -30000 ? double.nan : e;
}

/// Writes [elevation] (metres) as one opaque Terrarium pixel at [offset] of
/// [rgba], to a 256th of a metre; NaN writes a clear pixel, which a mesh
/// reads as no data.
void writeTerrarium(Uint8List rgba, int offset, double elevation) {
  if (elevation.isNaN) {
    rgba.fillRange(offset, offset + 4, 0);
    return;
  }
  final v = (elevation + 32768.0).clamp(0.0, 65535.996);
  final whole = v.floor();
  rgba[offset] = whole >> 8;
  rgba[offset + 1] = whole & 0xff;
  rgba[offset + 2] = ((v - whole) * 256).floor();
  rgba[offset + 3] = 255;
}
