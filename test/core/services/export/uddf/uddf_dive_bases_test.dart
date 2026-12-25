import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';

/// A UDDF file from another logbook, declaring its dive centers as standard
/// `<divebase>` elements (issue #6149).
String _uddf({
  String bases = '',
  String section = 'divesite',
  String diveLinks = '<link ref="base_1"/>',
  String outerLinks = '',
  bool withBeforeDive = true,
  String applicationData = '',
  String afterDive = '',
  String trips = '',
}) {
  final before = withBeforeDive
      ? '''
      <informationbeforedive>
        $diveLinks
        <datetime>2024-06-01T09:00:00</datetime>
      </informationbeforedive>'''
      : '';
  return '''<?xml version="1.0" encoding="UTF-8" ?>
<uddf xmlns="http://www.streit.cc/uddf/3.2/" version="3.2.1">
  <generator><name>Diving Log</name><version>6.0.38</version></generator>
  <$section>
    $bases
  </$section>
  $trips
  $applicationData
  <profiledata><repetitiongroup id="rg-1">
    <dive id="d-1">
      $before
      $outerLinks
      <informationafterdive>
        <greatestdepth>18</greatestdepth>
        <diveduration>2400</diveduration>
        $afterDive
      </informationafterdive>
      <samples><waypoint><divetime>0</divetime><depth>0</depth></waypoint></samples>
    </dive>
  </repetitiongroup></profiledata>
</uddf>''';
}

const _fullBase = '''
<divebase id="base_1">
  <name>Blue Water Divers</name>
  <address>
    <street>12 Harbour Road</street>
    <city>Dahab</city>
    <postcode>46617</postcode>
    <province>South Sinai</province>
    <country>Egypt</country>
  </address>
  <contact>
    <phone>+20 69 364 0000</phone>
    <email>info@bluewater.example</email>
    <homepage>https://bluewater.example</homepage>
  </contact>
  <geography>
    <latitude>28.4936</latitude>
    <longitude>34.5136</longitude>
  </geography>
  <notes><para>Friendly shop</para><para>Nitrox available</para></notes>
</divebase>''';

void main() {
  final service = UddfFullImportService();

  group('UDDF <divebase> becomes a dive center (#6149)', () {
    test('a declared dive base is imported with its details', () async {
      final r = await service.importAllDataFromUddf(_uddf(bases: _fullBase));

      expect(r.diveCenters, hasLength(1));
      final center = r.diveCenters.single;
      expect(center['uddfId'], 'base_1');
      expect(center['name'], 'Blue Water Divers');
      expect(center['street'], '12 Harbour Road');
      expect(center['city'], 'Dahab');
      expect(center['postalCode'], '46617');
      expect(center['stateProvince'], 'South Sinai');
      expect(center['country'], 'Egypt');
      expect(center['phone'], '+20 69 364 0000');
      expect(center['email'], 'info@bluewater.example');
      expect(center['website'], 'https://bluewater.example');
      expect(center['latitude'], 28.4936);
      expect(center['longitude'], 34.5136);
      expect(center['notes'], 'Friendly shop\nNitrox available');
    });

    test('a dive linking the base is linked to its center', () async {
      final r = await service.importAllDataFromUddf(_uddf(bases: _fullBase));

      expect(r.dives.single['diveCenterRef'], 'base_1');
    });

    test('a link to a dive base raises no missing-site notice', () async {
      final r = await service.importAllDataFromUddf(_uddf(bases: _fullBase));

      expect(r.divesMissingSite, 0);
    });

    test('a link directly under <dive> also links the center', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases: _fullBase,
          withBeforeDive: false,
          outerLinks: '<link ref="base_1"/>',
        ),
      );

      expect(r.dives.single['diveCenterRef'], 'base_1');
      expect(r.divesMissingSite, 0);
    });

    test('a base outside <divesite> is read too', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(bases: _fullBase, section: 'diveoperator'),
      );

      expect(r.diveCenters.single['name'], 'Blue Water Divers');
      expect(r.dives.single['diveCenterRef'], 'base_1');
    });

    test('a minimal base keeps its name and nothing invented', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(bases: '<divebase id="base_1"><name>Reef Shop</name></divebase>'),
      );

      final center = r.diveCenters.single;
      expect(center['name'], 'Reef Shop');
      expect(center['city'], isNull);
      expect(center['latitude'], isNull);
      expect(center['website'], isNull);
    });

    test('contact url and an address under geography are read', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases: '''
<divebase id="base_1">
  <name>Reef Shop</name>
  <contact><url>https://reef.example</url></contact>
  <geography>
    <location>Bonaire</location>
    <address><country>Netherlands</country></address>
  </geography>
</divebase>''',
        ),
      );

      final center = r.diveCenters.single;
      expect(center['website'], 'https://reef.example');
      expect(center['city'], 'Bonaire');
      expect(center['country'], 'Netherlands');
    });

    test('a base with no name but an alias name uses the alias', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases: '<divebase id="base_1"><aliasname>BWD</aliasname></divebase>',
        ),
      );

      expect(r.diveCenters.single['name'], 'BWD');
    });

    test('a base with no name at all is dropped', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases:
              '<divebase id="base_1"><address><city>X</city></address>'
              '</divebase>',
        ),
      );

      expect(r.diveCenters, isEmpty);
      expect(r.dives.single['diveCenterRef'], isNull);
    });

    test('a base also declared in the Submersion block is kept once', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases:
              '<divebase id="center_1"><name>Blue Water Divers</name></divebase>',
          diveLinks: '<link ref="center_1"/>',
          applicationData: '''
<applicationdata><submersion><divecenters>
  <center id="center_1"><name>Blue Water Divers</name><city>Dahab</city></center>
</divecenters></submersion></applicationdata>''',
        ),
      );

      expect(r.diveCenters, hasLength(1));
      expect(
        r.diveCenters.single['city'],
        'Dahab',
        reason: 'the richer Submersion record wins',
      );
      expect(r.dives.single['diveCenterRef'], 'center_1');
    });

    test('an operator naming a declared base links to that base', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases: _fullBase,
          diveLinks: '',
          afterDive: '<diveoperator>blue water divers</diveoperator>',
        ),
      );

      expect(r.diveCenters, hasLength(1));
      expect(r.dives.single['diveCenterRef'], 'base_1');
    });

    test('a rating is read on the 1 to 10 scale', () async {
      Future<Object?> rating(String value) async {
        final r = await service.importAllDataFromUddf(
          _uddf(
            bases:
                '<divebase id="base_1"><name>Reef Shop</name>'
                '<rating><ratingvalue>$value</ratingvalue></rating></divebase>',
          ),
        );
        return r.diveCenters.single['rating'];
      }

      expect(await rating('8'), 4.0);
      expect(await rating('0'), isNull);
    });

    test('coordinates no place has are left out', () async {
      for (final (lat, lon) in [('0', '0'), ('95', '10'), ('NaN', '10')]) {
        final r = await service.importAllDataFromUddf(
          _uddf(
            bases:
                '<divebase id="base_1"><name>Reef Shop</name><geography>'
                '<latitude>$lat</latitude><longitude>$lon</longitude>'
                '</geography></divebase>',
          ),
        );
        expect(r.diveCenters.single['latitude'], isNull, reason: '$lat/$lon');
        expect(r.diveCenters.single['longitude'], isNull, reason: '$lat/$lon');
      }
    });

    test('a link to a nameless base raises no missing-site notice', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(bases: '<divebase id="base_1"/>'),
      );

      expect(r.diveCenters, isEmpty);
      expect(r.divesMissingSite, 0);
    });

    test('the stand-in base Subsurface writes makes no center', () async {
      // Hard-coded in Subsurface's xslt/uddf-export.xslt, because the schema
      // wants a base and Subsurface has no such record.
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases:
              '<divebase id="allbase"><name>Subsurface Divebase</name>'
              '</divebase>',
          diveLinks: '<link ref="allbase"/>',
        ),
      );

      expect(r.diveCenters, isEmpty);
      expect(r.dives.single['diveCenterRef'], isNull);
      expect(r.divesMissingSite, 0);
    });

    test('a blank address does not hide the one under geography', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases: '''
<divebase id="base_1">
  <name>Reef Shop</name>
  <address><street/></address>
  <geography>
    <address><city>Dahab</city><country>Egypt</country></address>
  </geography>
</divebase>''',
        ),
      );

      expect(r.diveCenters.single['city'], 'Dahab');
      expect(r.diveCenters.single['country'], 'Egypt');
    });

    test('an operator given by the base\'s alias links to that base', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases:
              '<divebase id="base_1"><name>Blue Water Divers</name>'
              '<aliasname>BWD</aliasname></divebase>',
          diveLinks: '',
          afterDive: '<diveoperator>bwd</diveoperator>',
        ),
      );

      expect(r.diveCenters.map((c) => c['name']), ['Blue Water Divers']);
      expect(r.dives.single['diveCenterRef'], 'base_1');
    });
  });

  // The spec links a dive to its base through the dive's site or its trip:
  // <link> in <site> and <divebase>, and in a <trippart>.
  group('a dive takes the base its site or trip names (#6149)', () {
    const a = '<divebase id="base_1"><name>A</name></divebase>';
    const b = '<divebase id="base_2"><name>B</name></divebase>';
    const toSite = '<link ref="reef"/>';

    Future<Object?> centerOf(String uddf) async {
      final r = await service.importAllDataFromUddf(uddf);
      return r.dives.single['diveCenterRef'];
    }

    String trip(String parts) =>
        '<divetrip><trip id="egypt"><name>Egypt</name>$parts</trip></divetrip>';

    test('a site linking its base', () async {
      const site =
          '<site id="reef"><name>Reef</name><link ref="base_2"/></site>';
      expect(
        await centerOf(_uddf(bases: '$a$b$site', diveLinks: toSite)),
        'base_2',
      );
    });

    test('a base linking its site', () async {
      const base =
          '<divebase id="base_1"><name>A</name><link ref="reef"/></divebase>';
      const site = '<site id="reef"><name>Reef</name></site>';
      expect(
        await centerOf(_uddf(bases: '$base$b$site', diveLinks: toSite)),
        'base_1',
      );
    });

    test('a site several bases serve links none of them', () async {
      const site =
          '<site id="reef"><name>Reef</name>'
          '<link ref="base_1"/><link ref="base_2"/></site>';
      expect(
        await centerOf(_uddf(bases: '$a$b$site', diveLinks: toSite)),
        isNull,
      );
    });

    test('a trip part naming the dive', () async {
      expect(
        await centerOf(
          _uddf(
            bases: '$a$b',
            diveLinks: '<tripmembership ref="egypt"/>',
            trips: trip(
              '<trippart><link ref="base_1"/></trippart>'
              '<trippart><link ref="base_2"/>'
              '<relateddives><link ref="d-1"/></relateddives></trippart>',
            ),
          ),
        ),
        'base_2',
      );
    });

    test('a trip part naming the whole repetition group', () async {
      expect(
        await centerOf(
          _uddf(
            bases: '$a$b',
            diveLinks: '',
            trips: trip(
              '<trippart><link ref="base_2"/>'
              '<relateddives><link ref="rg-1"/></relateddives></trippart>',
            ),
          ),
        ),
        'base_2',
      );
    });

    test('a trip with one base, and none when it has several', () async {
      String file(String parts) => _uddf(
        bases: '$a$b',
        diveLinks: '<tripmembership ref="egypt"/>',
        trips: trip(parts),
      );
      const one = '<trippart><link ref="base_1"/></trippart>';
      const two = '<trippart><link ref="base_2"/></trippart>';
      expect(await centerOf(file(one)), 'base_1');
      expect(await centerOf(file('$one$two')), isNull);
    });

    test('a direct link and a named operator both beat the site', () async {
      const site =
          '<site id="reef"><name>Reef</name><link ref="base_2"/></site>';
      expect(
        await centerOf(
          _uddf(bases: '$a$b$site', diveLinks: '$toSite<link ref="base_1"/>'),
        ),
        'base_1',
      );
      expect(
        await centerOf(
          _uddf(
            bases: '$a$b$site',
            diveLinks: toSite,
            afterDive: '<diveoperator>A</diveoperator>',
          ),
        ),
        'base_1',
      );
    });

    test('a trip part with no base leaves the trip undecided', () async {
      expect(
        await centerOf(
          _uddf(
            bases: '$a$b',
            diveLinks: '<tripmembership ref="egypt"/>',
            trips: trip(
              '<trippart><link ref="base_1"/>'
              '<relateddives><link ref="d-0"/></relateddives></trippart>'
              '<trippart>'
              '<relateddives><link ref="d-1"/></relateddives></trippart>',
            ),
          ),
        ),
        isNull,
      );
    });

    test('a nameless base still makes a site undecided', () async {
      const site =
          '<divebase id="base_3"/><site id="reef"><name>Reef</name>'
          '<link ref="base_1"/><link ref="base_3"/></site>';
      expect(
        await centerOf(_uddf(bases: '$a$site', diveLinks: toSite)),
        isNull,
      );
    });

    test('a trip linking its base itself, joined by a plain link', () async {
      // The layout of the spec's own <guide> example.
      expect(
        await centerOf(
          _uddf(
            bases: '$a$b',
            diveLinks: '',
            outerLinks: '<link ref="egypt"/>',
            trips: trip('<link ref="base_2"/>'),
          ),
        ),
        'base_2',
      );
    });

    test('a trip part naming no base takes its trip\'s', () async {
      const part =
          '<trippart><relateddives><link ref="d-1"/></relateddives></trippart>';
      expect(
        await centerOf(
          _uddf(
            bases: '$a$b',
            diveLinks: '',
            trips: trip('<link ref="base_2"/>$part'),
          ),
        ),
        'base_2',
      );
    });

    test('a nameless base the dive links is not swapped for another', () async {
      const site =
          '<divebase id="base_3"/>'
          '<site id="reef"><name>Reef</name><link ref="base_1"/></site>';
      expect(
        await centerOf(
          _uddf(bases: '$a$site', diveLinks: '$toSite<link ref="base_3"/>'),
        ),
        isNull,
      );
    });

    test('a site chooses only among the bases its trip names', () async {
      const parts =
          '<trippart><link ref="base_1"/></trippart>'
          '<trippart><link ref="base_2"/></trippart>';
      Future<Object?> withSiteBase(String id) => centerOf(
        _uddf(
          bases:
              '$a$b<divebase id="base_4"><name>D</name></divebase>'
              '<site id="reef"><name>Reef</name><link ref="$id"/></site>',
          diveLinks: '$toSite<tripmembership ref="egypt"/>',
          trips: trip(parts),
        ),
      );
      expect(await withSiteBase('base_2'), 'base_2');
      expect(await withSiteBase('base_4'), isNull);
    });

    test('the site settles which base of a chain the operator means', () async {
      // Neither trip names a base of the chain, so only the site can tell.
      const chain =
          '<divebase id="base_1"><name>Emperor</name></divebase>'
          '<divebase id="base_2"><name>Emperor</name></divebase>'
          '<divebase id="base_3"><name>C</name></divebase>';
      for (final id in ['base_1', 'base_2']) {
        for (final trips in ['', trip('<link ref="base_3"/>')]) {
          expect(
            await centerOf(
              _uddf(
                bases:
                    '$chain<site id="reef"><name>Reef</name>'
                    '<link ref="$id"/></site>',
                diveLinks: '$toSite<tripmembership ref="egypt"/>',
                afterDive: '<diveoperator>Emperor</diveoperator>',
                trips: trips,
              ),
            ),
            id,
          );
        }
      }
    });

    test('a trip part naming the dive beats one naming its group', () async {
      expect(
        await centerOf(
          _uddf(
            bases: '$a$b',
            diveLinks: '',
            trips: trip(
              '<trippart><link ref="base_1"/>'
              '<relateddives><link ref="rg-1"/></relateddives></trippart>'
              '<trippart><link ref="base_2"/>'
              '<relateddives><link ref="d-1"/></relateddives></trippart>',
            ),
          ),
        ),
        'base_2',
      );
    });

    test('a trip part another operator ran does not take its trip\'s '
        'base', () async {
      Future<Object?> ranBy(String operator) => centerOf(
        _uddf(
          bases: '$a$b',
          diveLinks: '<tripmembership ref="egypt"/>',
          trips: trip(
            '<link ref="base_2"/>'
            '<trippart><operator>$operator</operator>'
            '<relateddives><link ref="d-1"/></relateddives></trippart>',
          ),
        ),
      );
      expect(await ranBy('<name>Red Sea Fleet</name>'), isNull);
      expect(await ranBy('<name>A</name>'), 'base_1');
      expect(await ranBy(''), 'base_2');
    });

    test('a site folded into its twin keeps the base the twin names', () async {
      // Another app wrote the file, so two records of one name and position
      // import as one site; the dive links the copy with no base.
      String site(String id, String link) =>
          '<site id="$id"><name>Reef</name><geography>'
          '<latitude>28.5</latitude><longitude>34.5</longitude>'
          '</geography>$link</site>';
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases:
              '$a$b${site('twin', '<link ref="base_2"/>')}${site('reef', '')}',
          diveLinks: toSite,
        ),
      );

      expect(r.sites, hasLength(1));
      expect(r.dives.single['diveCenterRef'], 'base_2');
    });
  });

  group('a base with no usable id (#6149)', () {
    test('several blank ids are all kept', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases:
              '<divebase id=""><name>A</name></divebase>'
              '<divebase id=""><name>B</name></divebase>'
              '<divebase><name>C</name></divebase>',
          diveLinks: '',
        ),
      );

      expect(r.diveCenters.map((c) => c['name']), ['A', 'B', 'C']);
    });

    test('an operator of the same name links to it', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases: '<divebase><name>A</name></divebase>',
          diveLinks: '',
          afterDive: '<diveoperator>A</diveoperator>',
        ),
      );

      expect(r.diveCenters, hasLength(1));
      expect(r.dives.single['diveCenterRef'], r.diveCenters.single['uddfId']);
    });

    test('an id two different bases share loses neither', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases:
              '<divebase id="base"><name>A</name></divebase>'
              '<divebase id="base"><name>B</name><link ref="reef"/></divebase>'
              '<site id="reef"><name>Reef</name></site>',
          diveLinks: '<link ref="reef"/>',
        ),
      );

      expect(r.diveCenters.map((c) => c['name']), ['A', 'B']);
      expect(
        r.dives.single['diveCenterRef'],
        r.diveCenters.last['uddfId'],
        reason: 'B serves the site, whatever its id',
      );
    });

    test('a link to an id two bases share picks neither', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases:
              '<divebase id="base"><name>A</name></divebase>'
              '<divebase id="base"><name>B</name></divebase>',
          diveLinks: '<link ref="base"/>',
        ),
      );

      expect(r.dives.single['diveCenterRef'], isNull);
      expect(r.divesMissingSite, 0);
    });

    test('one base written twice is still one center', () async {
      final r = await service.importAllDataFromUddf(
        _uddf(
          bases:
              '<divebase id="base_1"><name>A</name></divebase>'
              '<divebase id="base_1"><name>A</name></divebase>',
        ),
      );

      expect(r.diveCenters, hasLength(1));
      expect(r.dives.single['diveCenterRef'], 'base_1');
    });
  });
}
