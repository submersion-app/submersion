import 'package:xml/xml.dart';

import 'package:submersion/core/services/export/uddf/uddf_import_parsers.dart';
import 'package:submersion/core/utils/dive_rating_scale.dart';
import 'package:submersion/features/universal_import/data/services/import_site_location.dart';

/// The dive centers a UDDF file declares the standard way, as `<divebase>`
/// elements, and the dives that belong to them (issue #6149).
///
/// Submersion's own files carry their centers in the private
/// `<applicationdata><submersion><divecenters>` block, which was the only
/// place the importer looked, so another logbook's dive bases never arrived.
class UddfDiveBases {
  UddfDiveBases._(this.centers, this._declaredIds, this._namedIds);

  /// Reads every `<divebase>` in [uddf].
  ///
  /// The spec puts dive bases in `<divesite>`; any top-level section is read,
  /// so a writer that files them elsewhere still gets its centers. A base with
  /// no name is dropped, since a center needs one.
  factory UddfDiveBases.parse(XmlElement uddf) {
    final elements = [
      for (final section in uddf.childElements)
        ...section.findElements('divebase'),
    ];
    final centers = [for (final base in elements) ?_parseBase(base)];
    final bases = UddfDiveBases._(
      centers,
      {for (final base in elements) ?base.getAttribute('id')},
      {
        for (final center in centers)
          if (center['uddfId'] case final String id) id,
      },
    );
    for (final base in elements) {
      final id = base.getAttribute('id');
      if (id == null) continue;
      // A base's links name the sites it serves.
      for (final site in _refs(base)) {
        bases._add(bases._bySite, site, [id]);
      }
    }
    for (final section in uddf.findElements('divesite')) {
      for (final site in section.findElements('site')) {
        bases._add(bases._bySite, site.getAttribute('id'), _refs(site));
      }
    }
    for (final divetrip in uddf.findElements('divetrip')) {
      for (final part in divetrip.findAllElements('trippart')) {
        final linked = _refs(part);
        bases._add(
          bases._byTrip,
          part.parentElement?.getAttribute('id'),
          linked,
        );
        for (final related in part.findElements('relateddives')) {
          for (final dive in _refs(related)) {
            bases._add(bases._byDive, dive, linked);
          }
        }
      }
    }
    return bases;
  }

  /// The named bases, as dive center maps in the shape
  /// [UddfImportParsers.parseDiveCenter] gives.
  final List<Map<String, dynamic>> centers;

  final Set<String> _declaredIds;
  final Set<String> _namedIds;
  final _bySite = <String, Set<String>>{};
  final _byTrip = <String, Set<String>>{};

  /// Keyed by dive id or repetition group id: `<relateddives>` takes either.
  final _byDive = <String, Set<String>>{};

  /// Whether [ref] names a base the file declares, named or not, and so is
  /// not a dive site gone missing.
  bool declares(String ref) => _declaredIds.contains(ref);

  /// Whether [ref] names a base that became one of [centers].
  bool hasCenter(String ref) => _namedIds.contains(ref);

  /// The base [dive] belongs to going by its trip, then by its site, which
  /// are the two routes the spec gives. Null when neither names a base, or
  /// names several: which of them ran the dive is then not known.
  String? inferredFor(XmlElement dive) {
    final before = dive.findElements('informationbeforedive').firstOrNull;
    final trips = [
      if (before != null)
        for (final trip in before.findElements('tripmembership'))
          ?trip.getAttribute('ref'),
    ];
    return _only(_byDive, [
          ?dive.getAttribute('id'),
          ?dive.parentElement?.getAttribute('id'),
        ]) ??
        _only(_byTrip, trips) ??
        _only(_bySite, [if (before != null) ..._refs(before), ..._refs(dive)]);
  }

  /// Adds to [diveCenters] each of [centers] whose id the file has not
  /// already declared as a Submersion center. Submersion's own record of a
  /// center is the richer one, so it wins when both name the same id.
  void mergeInto(List<Map<String, dynamic>> diveCenters) {
    final declared = {
      for (final center in diveCenters)
        if (center['uddfId'] case final String id) id,
    };
    for (final center in centers) {
      final id = center['uddfId'];
      if (id is String && !declared.add(id)) continue;
      diveCenters.add(center);
    }
  }

  /// Records under [key] those of [refs] that name a base with a center.
  void _add(
    Map<String, Set<String>> index,
    String? key,
    Iterable<String> refs,
  ) {
    if (key == null) return;
    final named = refs.where(hasCenter);
    if (named.isNotEmpty) (index[key] ??= {}).addAll(named);
  }

  static String? _only(Map<String, Set<String>> index, List<String> keys) {
    final found = {for (final key in keys) ...?index[key]};
    return found.length == 1 ? found.single : null;
  }

  static List<String> _refs(XmlElement element) => [
    for (final link in element.findElements('link')) ?link.getAttribute('ref'),
  ];

  static Map<String, dynamic>? _parseBase(XmlElement base) {
    final name = _text(base, 'name') ?? _text(base, 'aliasname');
    if (name == null) return null;

    // The spec gives a base no <geography>, but some writers add one.
    final geography = base.findElements('geography').firstOrNull;
    final address =
        base.findElements('address').firstOrNull ??
        geography?.findElements('address').firstOrNull;
    final contact = base.findElements('contact').firstOrNull;
    final position = ImportSiteLocation.fix(
      double.tryParse(_text(geography, 'latitude') ?? ''),
      double.tryParse(_text(geography, 'longitude') ?? ''),
    );
    final rating = DiveRatingScale.fromUddf(
      UddfImportParsers.parseUddfInt(
        _text(base.findElements('rating').firstOrNull, 'ratingvalue'),
      ),
    );

    return {
      'name': name,
      'uddfId': ?base.getAttribute('id'),
      'street': ?_text(address, 'street'),
      'city': ?(_text(address, 'city') ?? _text(geography, 'location')),
      'stateProvince':
          ?(_text(address, 'province') ?? _text(geography, 'province')),
      'postalCode': ?_text(address, 'postcode'),
      'country': ?(_text(address, 'country') ?? _text(geography, 'country')),
      'phone': ?(_text(contact, 'phone') ?? _text(contact, 'mobilephone')),
      'email': ?_text(contact, 'email'),
      'website': ?(_text(contact, 'homepage') ?? _text(contact, 'url')),
      'latitude': ?position?.latitude,
      'longitude': ?position?.longitude,
      'rating': ?rating?.toDouble(),
      'notes': ?_notes(base),
    };
  }

  /// The base's `<notes>`, one line per `<para>`, or its bare text when it
  /// has none.
  static String? _notes(XmlElement base) {
    final paras = [
      for (final notes in base.findElements('notes'))
        for (final para in notes.findElements('para'))
          if (para.innerText.trim() case final text when text.isNotEmpty) text,
    ];
    return paras.isEmpty ? _text(base, 'notes') : paras.join('\n');
  }

  static String? _text(XmlElement? parent, String name) =>
      parent == null ? null : UddfImportParsers.getElementText(parent, name);
}
