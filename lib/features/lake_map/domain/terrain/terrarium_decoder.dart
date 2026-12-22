import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// A decoded tile: straight RGBA, Terrarium encoded, [size] x [size].
class DecodedTile {
  const DecodedTile(this.rgba, this.size);

  final Uint8List rgba;
  final int size;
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

/// Whether a decoded [size] x [size] tile ([rgba], four bytes a pixel) has
/// data of its own. [pad] is the width of the border it borrowed from its
/// neighbours (see `cutTile`), which does not count: a tile beside the data
/// has none itself. A transparent pixel is no data, as for the mesh.
bool terrariumHasData(Uint8List rgba, int size, {int pad = 0}) {
  for (var y = pad; y < size - pad; y++) {
    for (var x = pad; x < size - pad; x++) {
      final i = (y * size + x) * 4;
      if (rgba[i + 3] != 0 &&
          !terrariumElevation(rgba[i], rgba[i + 1], rgba[i + 2]).isNaN) {
        return true;
      }
    }
  }
  return false;
}

/// Elevation in metres for one Terrarium pixel, or NaN where the tile has no
/// data (the pack writes the lowest value there).
double terrariumElevation(int r, int g, int b) {
  final e = r * 256.0 + g + b / 256.0 - 32768.0;
  return e <= -30000 ? double.nan : e;
}
