import 'package:flutter/painting.dart';

/// What a Reference card's picture sits on.
enum PictureBacking {
  /// Nothing: the picture fills its frame, as a hand-signal photo does.
  none,

  /// A fixed light plate in every theme, for flag artwork.
  light,

  /// A fixed dark plate in every theme, for lights seen at night.
  dark,
}

/// The picture at the top of a Reference card, described as data so the
/// card can show each kind its own way. The frame's shape is not part of
/// it: every card in a group shares one frame, set by the group.
sealed class ReferencePicture {
  const ReferencePicture();
}

/// A bundled image, fitted into the card's frame by [fit] and laid on
/// [backing].
final class AssetPicture extends ReferencePicture {
  const AssetPicture(
    this.path, {
    this.fit = BoxFit.contain,
    this.backing = PictureBacking.none,
  });

  final String path;
  final BoxFit fit;
  final PictureBacking backing;
}
