import 'dart:typed_data';

import 'package:flutter_scene/scene.dart' show Texture2D;

/// Whether this device can draw with Flutter GPU, asked with the smallest
/// thing that needs it: a texture of one pixel. Without Impeller (an Intel
/// Mac, an older phone on another renderer) that throws.
///
/// The renderer itself (`LakeTerrainView.initializeRenderer`) would answer
/// too, but loads its shaders for it, which a map that only wants to know
/// whether to show a button should not wait for.
bool canDrawLakes() {
  try {
    Texture2D.fromData(Uint8List(4), 1, 1);
    return true;
  } on Object {
    return false;
  }
}
