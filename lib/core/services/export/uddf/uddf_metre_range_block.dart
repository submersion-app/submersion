import 'package:xml/xml.dart';

import 'package:submersion/core/domain/ranges/metre_range.dart';

/// A private `<applicationdata>` block of per-dive metre ranges, the shape
/// the visibility (issue #3226) and swell (issue #5197) band picks share:
///
/// ```xml
/// <section>
///   <dive ref="dive_ID" min="0.5" max="1.25"/>
/// </section>
/// ```
///
/// An open end omits its attribute. Values are meters, unrounded.

/// Writes [section] with one `<dive ref>` per entry of [ranges], keyed by
/// dive id; writes nothing when [ranges] is empty.
void writeMetreRangeBlock(
  XmlBuilder builder,
  String section,
  Map<String, MetreRange> ranges,
) {
  if (ranges.isEmpty) return;
  builder.element(
    section,
    nest: () {
      for (final MapEntry(key: id, value: range) in ranges.entries) {
        builder.element(
          'dive',
          attributes: {
            'ref': 'dive_$id',
            if (range.minM case final min?) 'min': min.toString(),
            if (range.maxM case final max?) 'max': max.toString(),
          },
        );
      }
    },
  );
}

/// Reads a block: per dive ref, its range. An entry with no ref, or whose
/// range is unreadable ([MetreRange.tryParse]), is skipped.
Map<String, MetreRange> parseMetreRangeBlock(XmlElement block) {
  final byDive = <String, MetreRange>{};
  for (final dive in block.findElements('dive')) {
    final ref = dive.getAttribute('ref');
    if (ref == null || ref.isEmpty) continue;
    final minText = dive.getAttribute('min');
    final maxText = dive.getAttribute('max');
    final min = minText == null ? null : double.tryParse(minText);
    final max = maxText == null ? null : double.tryParse(maxText);
    // A present but unreadable end makes the whole entry unreadable, rather
    // than an open range the diver never logged.
    if ((minText != null && min == null) || (maxText != null && max == null)) {
      continue;
    }
    final range = MetreRange.tryParse(min, max);
    if (range != null) byDive[ref] = range;
  }
  return byDive;
}
