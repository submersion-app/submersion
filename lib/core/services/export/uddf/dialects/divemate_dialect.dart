import 'package:xml/xml.dart';

import 'package:submersion/core/services/export/uddf/dialects/nested_site_country.dart';
import 'package:submersion/core/services/export/uddf/uddf_dialect.dart';
import 'package:submersion/core/utils/dive_rating_scale.dart';

/// Normalizes UDDF files exported by DiveMate into the canonical form
/// expected by [UddfFullImportService] (#3110).
///
/// DiveMate deviates from the UDDF standard in three ways:
///
/// 1. Every field it has no value for is written as the text `null`
///    (`<email>null</email>`, `<serialnumber>null</serialnumber>`, and
///    `<notes><para>null</para></notes>` on a dive without notes), so a
///    plain read imports the word as data. In one donated logbook 492 of 545
///    dives came in with the note "null". Those elements are removed, which
///    reads them as absent.
/// 2. A site's country is nested at `geography/address/country`, as MacDive
///    writes it, rather than being a direct child of `<site>`.
/// 3. `<ratingvalue>` holds DiveMate's own 0 to 5 star count rather than
///    UDDF's 1 to 10, so the parser halved every rating (#5436). Each value
///    from 1 to 5 is doubled onto the UDDF scale; 0 stays "not rated".
class DiveMateDialect extends UddfDialect {
  // <generator> is a direct child of the root, so only the root's children
  // are searched rather than every waypoint in the file. A contains match
  // keeps a versioned name ("DiveMate 5.1") working, as MacDive's does.
  @override
  bool isMatch(XmlDocument doc) =>
      doc.rootElement.findElements('generator').any((gen) {
        final name = gen.findElements('name').firstOrNull?.innerText ?? '';
        return name.toLowerCase().contains('divemate');
      });

  @override
  String normalizeXml(String rawContent) {
    final doc = XmlDocument.parse(rawContent);
    _removeNullValues(doc);
    copyNestedSiteCountry(doc);
    _rescaleRatings(doc);
    return doc.toXmlString();
  }

  // Doubles each star count onto the UDDF 1 to 10 scale. A value above 5
  // cannot be a DiveMate star count, so it is left for the parser to read as
  // UDDF already does.
  void _rescaleRatings(XmlDocument doc) {
    for (final value in doc.findAllElements('ratingvalue')) {
      final stars = int.tryParse(value.innerText.trim());
      if (stars == null || stars < 1 || stars > DiveRatingScale.maxStars)
        continue;
      value.innerText = '${stars * 2}';
    }
  }

  // Removes each leaf element whose whole text is DiveMate's `null`. The
  // list is taken before removing, since removal edits the tree being walked.
  void _removeNullValues(XmlDocument doc) {
    final nulls = doc.descendants
        .whereType<XmlElement>()
        .where((e) => e.childElements.isEmpty && e.innerText.trim() == 'null')
        .toList();
    for (final element in nulls) {
      element.remove();
    }
  }
}
