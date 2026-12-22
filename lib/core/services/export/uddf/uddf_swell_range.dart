import 'package:xml/xml.dart';

import 'package:submersion/core/domain/ranges/metre_range.dart';
import 'package:submersion/core/services/export/uddf/uddf_metre_range_block.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// A dive's swell band pick in UDDF (issue #5197).
///
/// UDDF's `<swellheight>` holds one height, so a dive logged as a band
/// ("Medium", saved as 0.5-1.25 m) writes nothing there rather than an
/// invented number. The range goes in the private
/// `<applicationdata><submersion><swellranges>` block instead, built like
/// the visibility ranges block, so a Submersion backup round-trips.
abstract final class UddfSwellRange {
  static const sectionName = 'swellranges';

  /// Whether [dive] has a range to carry. A dive that also has a height is
  /// read as a height everywhere, so its range is not written.
  static bool hasData(Dive dive) =>
      dive.swellHeight == null && dive.swellRange != null;

  /// Writes the block for the [dives] that have a range; writes nothing when
  /// none has.
  static void write(XmlBuilder builder, Iterable<Dive> dives) =>
      writeMetreRangeBlock(builder, sectionName, {
        for (final dive in dives.where(hasData)) dive.id: dive.swellRange!,
      });

  /// Reads the block: per dive ref, its range.
  static Map<String, MetreRange> parse(XmlElement block) =>
      parseMetreRangeBlock(block);

  /// Puts [range] on the parsed [dive] map under the keys
  /// `UddfEntityImporter` reads. A height on the same dive wins.
  static void apply(Map<String, dynamic> dive, MetreRange range) {
    if (dive['swellHeight'] != null) return;
    dive['swellMinMeters'] = range.minM;
    dive['swellMaxMeters'] = range.maxM;
  }
}
