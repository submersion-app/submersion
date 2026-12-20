import 'package:submersion/features/training/domain/flag_catalogue.dart';
import 'package:submersion/features/training/presentation/reference_picture.dart';

/// [entry]'s artwork, shown whole on a fixed plate: dark for lights seen at
/// night, light for everything else so white flags keep their edges.
ReferencePicture flagPicture(FlagEntry entry) => AssetPicture(
  entry.assetPath,
  backing: entry.seenAtNight ? PictureBacking.dark : PictureBacking.light,
);

/// The frame shared by every card in [group], width over height, so the
/// text under the pictures starts level across a row. Code flags are
/// square, as the International Code of Signals draws them; the boat
/// signals are tall columns of shapes and lights.
double flagFrameAspectRatio(FlagGroup group) => switch (group) {
  FlagGroup.diveFlags => 3 / 2,
  FlagGroup.boatSignals => 3 / 4,
  FlagGroup.codeFlags => 1,
  FlagGroup.beachFlags => 3 / 2,
};
