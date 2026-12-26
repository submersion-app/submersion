import 'package:xml/xml.dart';

import 'package:submersion/core/services/export/uddf/uddf_import_parsers.dart';
import 'package:submersion/core/services/export/uddf/uddf_operator_centers.dart';
import 'package:submersion/core/utils/dive_rating_scale.dart';
import 'package:submersion/features/universal_import/data/services/import_site_location.dart';

/// The dive centers a UDDF file declares the standard way, as `<divebase>`
/// elements, and the dives that belong to them (issue #6149).
///
/// Submersion's own files carry their centers in the private
/// `<applicationdata><submersion><divecenters>` block, which was the only
/// place the importer looked, so another logbook's dive bases never arrived.
class UddfDiveBases {
  UddfDiveBases._(
    this.centers,
    this._declaredIds,
    this._namedIds,
    this._siteAliases,
  );

  /// Reads every `<divebase>` in [uddf].
  ///
  /// The spec puts dive bases in `<divesite>`; any top-level section is read,
  /// so a writer that files them elsewhere still gets its centers. A base with
  /// no name is dropped, since a center needs one.
  ///
  /// [siteAliases] maps the id of each site the import folded into another to
  /// the id of the site it became, so a base naming either serves both.
  factory UddfDiveBases.parse(
    XmlElement uddf, {
    Map<String, String> siteAliases = const {},
  }) {
    final elements = [
      for (final section in uddf.childElements)
        ...section.findElements('divebase'),
    ];
    final shared = _idsOfSeveral(elements);
    final entries = [
      for (final (index, base) in elements.indexed)
        (
          base: base,
          id: switch (_id(base)) {
            final id? when !shared.contains(id) => id,
            _ => '$_mintedIdPrefix$index',
          },
        ),
    ];
    final bases = UddfDiveBases._(
      [for (final (:base, :id) in entries) ?_parseBase(base, id: id)],
      {...shared, for (final entry in entries) entry.id},
      {
        for (final (:base, :id) in entries)
          if (_name(base) != null) id,
      },
      siteAliases,
    );
    for (final (:base, :id) in entries) {
      if (UddfOperatorCenters.nameKey(_name(base)) case final key?) {
        (bases._byName[key] ??= {}).add(id);
        for (final alias in base.findElements('aliasname')) {
          final aliasKey = UddfOperatorCenters.nameKey(alias.innerText);
          if (aliasKey != null) (bases._byAlias[aliasKey] ??= {}).add(id);
        }
      }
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
    for (final MapEntry(key: site, value: ids) in bases._bySite.entries) {
      bases._add(bases._byFoldedSite, siteAliases[site] ?? site, ids);
    }
    for (final divetrip in uddf.findElements('divetrip')) {
      bases._readTrip(divetrip);
      divetrip.findElements('trip').forEach(bases._readTrip);
    }
    return bases;
  }

  /// Prefix on the `uddfId` of a base the file gave no id of its own. The
  /// spec makes the id compulsory, but without one the base would be missed
  /// by the operator harvest, which then makes a second center.
  static const _mintedIdPrefix = 'divebase:';

  /// The base Subsurface's `xslt/uddf-export.xslt` hard-codes into every file
  /// because the schema wants one. No dive links it and no such center exists.
  static const _subsurfaceStandIn = 'Subsurface Divebase';

  /// Stands in [_byTrip] for a trip part that names no base.
  static const _noBase = '';

  /// The named bases, as dive center maps in the shape
  /// [UddfImportParsers.parseDiveCenter] gives.
  final List<Map<String, dynamic>> centers;

  final Set<String> _declaredIds;
  final Set<String> _namedIds;

  /// Keyed by [UddfOperatorCenters.nameKey], as dives name their operator.
  final _byName = <String, Set<String>>{};
  final _byAlias = <String, Set<String>>{};

  final _bySite = <String, Set<String>>{};

  /// [_bySite] with every folded site's bases under the site it became.
  final _byFoldedSite = <String, Set<String>>{};
  final Map<String, String> _siteAliases;

  final _byTrip = <String, Set<String>>{};

  /// Keyed by dive id or repetition group id: `<relateddives>` takes either.
  final _byDive = <String, Set<String>>{};

  /// Whether [ref] names a base the file declares, named or not, and so is
  /// not a dive site gone missing.
  bool declares(String ref) => _declaredIds.contains(ref);

  /// Whether [ref] names a base that became one of [centers].
  bool hasCenter(String ref) => _namedIds.contains(ref);

  /// The base [dive] belongs to going by its trip, then by its site, which
  /// are the two routes the spec gives. Null when neither settles on one.
  ///
  /// A route that names several bases leaves the choice to the next, which
  /// can pick only among those, so a site never overrules the trip.
  ///
  /// The [operator] the dive names outranks both: only a base of that name,
  /// or else of that alias, will do. A chain has several, and there the trip
  /// and the site choose among them. Null leaves the operator to
  /// [UddfOperatorCenters.harvest].
  String? inferredFor(XmlElement dive, {String? operator}) {
    final before = dive.findElements('informationbeforedive').firstOrNull;
    final links = [if (before != null) ..._refs(before), ..._refs(dive)];
    final trips = [
      if (before != null)
        for (final trip in before.findElements('tripmembership'))
          ?trip.getAttribute('ref'),
      // The spec's own <guide> example joins a dive to its trip by <link>.
      ...links,
    ];
    final named = operator == null ? null : _namedBy(operator);
    if (named != null && named.length <= 1) return named.firstOrNull;
    var open = named;
    for (final route in [
      // A named base the dive links is its center already, so what is left
      // here is a base with no name. It still says who ran the dive.
      links.where(declares).toSet(),
      // A part naming this dive says more than one naming its whole group.
      _under(_byDive, [?dive.getAttribute('id')]),
      _under(_byDive, [?dive.parentElement?.getAttribute('id')]),
      _under(_byTrip, trips),
      _under(_bySite, links),
      _under(_byFoldedSite, [
        for (final link in links) _siteAliases[link] ?? link,
      ]),
    ]) {
      if (route.isEmpty || route.contains(_noBase)) continue;
      final left = open?.intersection(route) ?? route;
      // A route naming only other centers has no say over the operator.
      if (left.isEmpty && named != null) continue;
      if (left.length <= 1) return left.where(hasCenter).firstOrNull;
      open = left;
    }
    return null;
  }

  /// The bases called [operator], or known by it as an alias when none is.
  Set<String> _namedBy(String operator) {
    final key = UddfOperatorCenters.nameKey(operator);
    return _byName[key] ?? _byAlias[key] ?? const {};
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

  /// Records under [key] those of [refs] that name a base. One that became
  /// no center counts too: it still makes the choice between several open.
  void _add(
    Map<String, Set<String>> index,
    String? key,
    Iterable<String> refs,
  ) {
    if (key == null) return;
    final bases = refs.where(declares);
    if (bases.isNotEmpty) (index[key] ??= {}).addAll(bases);
  }

  static Set<String> _under(
    Map<String, Set<String>> index,
    List<String> keys,
  ) => {for (final key in keys) ...?index[key]};

  /// Reads the bases [trip] and its parts link. A part that links none is run
  /// by the `<operator>` it names, or by the trip's own base when it names
  /// nobody. When that gives no base, who ran the part is not known, so it
  /// must not pass for one that agrees with the other parts.
  void _readTrip(XmlElement trip) {
    final id = trip.getAttribute('id');
    final own = _refs(trip).where(declares).toList();
    _add(_byTrip, id, own);
    for (final part in trip.findElements('trippart')) {
      final linked = _refs(part).where(declares);
      final operator = _text(part.findElements('operator').firstOrNull, 'name');
      final bases = linked.isNotEmpty
          ? linked.toList()
          : operator == null
          ? own
          : _namedBy(operator).toList();
      _add(_byTrip, id, bases);
      if (id != null && bases.isEmpty) (_byTrip[id] ??= {}).add(_noBase);
      for (final related in part.findElements('relateddives')) {
        for (final dive in _refs(related)) {
          _add(_byDive, dive, bases);
        }
      }
    }
  }

  /// [base]'s id, or null when it is missing or blank.
  static String? _id(XmlElement base) {
    final id = base.getAttribute('id');
    return id == null || id.trim().isEmpty ? null : id;
  }

  /// The ids [elements] give to bases of different names. Such an id tells
  /// none of them apart, so each needs one of its own.
  static Set<String> _idsOfSeveral(List<XmlElement> elements) {
    final names = <String, Set<String>>{};
    for (final base in elements) {
      final id = _id(base);
      final name = UddfOperatorCenters.nameKey(_name(base));
      if (id != null && name != null) (names[id] ??= {}).add(name);
    }
    return {
      for (final MapEntry(key: id, :value) in names.entries)
        if (value.length > 1) id,
    };
  }

  /// [base]'s name, or its alias when it has none. Null for a base with
  /// neither, and for the stand-in Subsurface writes.
  static String? _name(XmlElement base) {
    final name = _text(base, 'name') ?? _text(base, 'aliasname');
    return name == _subsurfaceStandIn ? null : name;
  }

  static List<String> _refs(XmlElement element) => [
    for (final link in element.findElements('link')) ?link.getAttribute('ref'),
  ];

  static Map<String, dynamic>? _parseBase(
    XmlElement base, {
    required String id,
  }) {
    final name = _name(base);
    if (name == null) return null;

    // The spec gives a base no <geography>, but some writers add one.
    final geography = base.findElements('geography').firstOrNull;
    final address = [
      ...base.findElements('address'),
      ...?geography?.findElements('address'),
    ].where((element) => element.innerText.trim().isNotEmpty).firstOrNull;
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
      'uddfId': id,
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
