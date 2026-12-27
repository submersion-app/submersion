import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrarium_decoder.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// The tiles of one terrain, opened for one view: decoded elevation tiles
/// by address, the root tiles to hold, and, for a terrain whose data
/// arrives while it is on screen, what changed.
///
/// A lake of the lake pack is an archive with fixed roots, so only
/// [decode], [clear] and [roots] are its to answer; the rest has a default
/// that says nothing ever changes. A terrain cut from depth grids answers
/// them all.
abstract class TerrainTileSource {
  /// The decoded tile, null only where the terrain has none. Throws when it
  /// cannot be read or does not decode; the next call reads it again.
  Future<DecodedTile?> decode(TileId id);

  /// Lets go of whatever decoded tiles it keeps.
  void clear();

  /// The root tiles to hold now: never empty, all at one zoom. They may
  /// differ from one call to the next.
  List<TileId> get roots;

  /// The boxes whose data changed since the last call: a tile decoded
  /// under one of them is out of date and is to be decoded again.
  List<LakeBbox> takeChanged() => const [];

  /// Called when [roots] or [takeChanged] have something new, so that a
  /// view which stopped drawing draws again.
  void Function()? onChanged;

  /// Told where the camera looks on the water, in every frame it moved.
  void lookAt({required double latitude, required double longitude}) {}

  /// Ends whatever the source has under way. Nothing is asked of it
  /// afterwards.
  void close() => clear();
}
