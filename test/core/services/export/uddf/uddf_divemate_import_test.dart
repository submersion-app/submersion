import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/uddf/dialects/divemate_dialect.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_normalizer.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:xml/xml.dart';

// Trimmed from a donated DiveMate 5 UDDF export (#3110): no namespace, the
// literal text "null" for every empty field, and the site country nested at
// geography/address/country.
const _diveMateUddf = '''<?xml version="1.0" encoding="UTF-8"?>
<uddf version="3.2.0">
<generator>
  <name>DiveMate</name>
  <type>Android smartphone and tablet app</type>
</generator>
<diver>
  <owner>
    <personal>
      <firstname>Test</firstname>
      <lastname>Diver</lastname>
    </personal>
    <equipment>
      <tank id="29">
        <name>12er Faber</name>
        <manufacturer>
        <name>Faber</name>
        </manufacturer>
        <model>Steel 232 bar</model>
        <serialnumber>null</serialnumber>
        <purchase>
          <datetime>2020-08-25</datetime>
          <shop>Some shop</shop>
        </purchase>
        <notes>Hydro test every 5 years</notes>
      </tank>
    </equipment>
  </owner>
  <buddy>
    <personal>
      <firstname>Christof</firstname>
      <lastname>Bednarski</lastname>
    </personal>
    <contact>
      <phone>null</phone>
      <email>null</email>
    </contact>
  </buddy>
</diver>
<divesite>
  <site id="site_4">
    <name>Panoramabad Pappelsee</name>
    <geography>
      <address>
        <country>Deutschland</country>
      </address>
      <location>Panoramabad Pappelsee</location>
      <latitude>48.1234567</latitude>
      <longitude>9.1234567</longitude>
    </geography>
  </site>
  <site id="site_5">
    <name>Panoramabad Pappelsee</name>
    <geography>
      <address>
        <country>Deutschland</country>
      </address>
      <location>Panoramabad Pappelsee</location>
      <latitude>48.1234567</latitude>
      <longitude>9.1234567</longitude>
    </geography>
  </site>
</divesite>
<gasdefinitions>
  <mix id="air">
    <name>Air</name>
    <o2>0.21</o2>
    <n2>0.79</n2>
    <he>0.0</he>
  </mix>
</gasdefinitions>
<profiledata>
  <repetitiongroup id="1">
    <dive id="dive_862">
      <informationbeforedive>
        <link ref="site_4"/>
        <divenumber>541</divenumber>
        <datetime>2025-03-17T10:05</datetime>
      </informationbeforedive>
      <informationafterdive>
        <greatestdepth>23.00</greatestdepth>
        <diveduration>3730</diveduration>
        <rating><ratingvalue>4</ratingvalue></rating>
        <notes>
          <para>null</para>
        </notes>
      </informationafterdive>
      <tankdata id="1">
        <link ref="air"/>
      </tankdata>
      <samples>
      </samples>
    </dive>
    <dive id="dive_863">
      <informationbeforedive>
        <link ref="site_5"/>
        <divenumber>542</divenumber>
        <datetime>2025-03-18T10:05</datetime>
      </informationbeforedive>
      <informationafterdive>
        <greatestdepth>12.00</greatestdepth>
        <diveduration>2400</diveduration>
        <rating><ratingvalue>0</ratingvalue></rating>
        <notes>
          <para>Null zone at the drop-off</para>
        </notes>
      </informationafterdive>
      <samples>
      </samples>
    </dive>
  </repetitiongroup>
</profiledata>
</uddf>
''';

void main() {
  final dialect = DiveMateDialect();

  group('DiveMateDialect.isMatch', () {
    test('matches a file whose generator is DiveMate', () {
      expect(dialect.isMatch(XmlDocument.parse(_diveMateUddf)), isTrue);
    });

    test('does not match another generator', () {
      final other = _diveMateUddf.replaceFirst(
        '<name>DiveMate</name>',
        '<name>Subsurface</name>',
      );
      expect(dialect.isMatch(XmlDocument.parse(other)), isFalse);
    });

    test('does not match a file with no generator', () {
      const bare = '<uddf version="3.2.0"><profiledata/></uddf>';
      expect(dialect.isMatch(XmlDocument.parse(bare)), isFalse);
    });
  });

  group('DiveMateDialect.normalizeXml', () {
    late XmlDocument normalized;
    setUp(() {
      normalized = XmlDocument.parse(dialect.normalizeXml(_diveMateUddf));
    });

    test('removes every element whose whole text is "null"', () {
      for (final tag in ['serialnumber', 'phone', 'email']) {
        expect(normalized.findAllElements(tag), isEmpty, reason: tag);
      }
      // The dive without notes keeps its empty <notes>, minus the <para>.
      expect(
        normalized
            .findAllElements('informationafterdive')
            .expand((e) => e.findElements('notes')),
        hasLength(2),
      );
      expect(normalized.findAllElements('para'), hasLength(1));
    });

    test('keeps the elements around a removed value', () {
      expect(
        normalized.findAllElements('tank').single.innerText,
        contains('12er Faber'),
      );
      expect(normalized.findAllElements('contact'), hasLength(1));
    });

    test('matches a versioned generator name', () {
      final versioned = _diveMateUddf.replaceFirst(
        '<name>DiveMate</name>',
        '<name>DiveMate 5.1</name>',
      );
      expect(dialect.isMatch(XmlDocument.parse(versioned)), isTrue);
    });

    test('keeps text that only contains the word', () {
      expect(normalized.findAllElements('para').map((e) => e.innerText), [
        'Null zone at the drop-off',
      ]);
    });

    test('copies the nested site country onto the site', () {
      for (final site in normalized.findAllElements('site')) {
        final direct = site.childElements.where(
          (e) => e.localName == 'country',
        );
        expect(direct.map((e) => e.innerText), ['Deutschland']);
      }
    });

    test('puts the 0 to 5 star rating on the UDDF 1 to 10 scale', () {
      expect(
        normalized.findAllElements('ratingvalue').map((e) => e.innerText),
        ['8', '0'],
      );
    });

    test('leaves a rating above 5 as it is', () {
      final tenScale = _diveMateUddf.replaceFirst(
        '<ratingvalue>4</ratingvalue>',
        '<ratingvalue>7</ratingvalue>',
      );
      final doc = XmlDocument.parse(dialect.normalizeXml(tenScale));
      expect(doc.findAllElements('ratingvalue').first.innerText, '7');
    });

    test('leaves a whole file alone once one rating is above 5', () {
      // A 4 beside a 7 is on the 1 to 10 scale too, so it is not doubled.
      final tenScale = _diveMateUddf
          .replaceFirst(
            '<ratingvalue>4</ratingvalue>',
            '<ratingvalue>7</ratingvalue>',
          )
          .replaceFirst(
            '<ratingvalue>0</ratingvalue>',
            '<ratingvalue>4</ratingvalue>',
          );
      final doc = XmlDocument.parse(dialect.normalizeXml(tenScale));
      expect(doc.findAllElements('ratingvalue').map((e) => e.innerText), [
        '7',
        '4',
      ]);
    });
  });

  group('UddfNormalizer', () {
    test('applies the DiveMate dialect', () {
      expect(UddfNormalizer.normalize(_diveMateUddf), isNot(_diveMateUddf));
    });
  });

  group('UddfFullImportService, DiveMate export', () {
    test('a dive DiveMate left without notes imports without notes', () async {
      final result = await UddfFullImportService().importAllDataFromUddf(
        _diveMateUddf,
      );

      final notesByNumber = {
        for (final d in result.dives) d['diveNumber']: d['notes'],
      };
      expect(notesByNumber, {541: null, 542: 'Null zone at the drop-off'});
    });

    test('a dive keeps the star count DiveMate gave it (#5436)', () async {
      final result = await UddfFullImportService().importAllDataFromUddf(
        _diveMateUddf,
      );

      final ratingByNumber = {
        for (final d in result.dives) d['diveNumber']: d['rating'],
      };
      expect(ratingByNumber, {541: 4, 542: null});
    });

    test('repeated sites at one spot import as one site, linked by every dive '
        '(#5437)', () async {
      final result = await UddfFullImportService().importAllDataFromUddf(
        _diveMateUddf,
      );

      expect(result.sites, hasLength(1));
      final survivor = result.sites.single['uddfId'];
      expect(result.dives.map((d) => (d['site'] as Map?)?['uddfId']), [
        survivor,
        survivor,
      ]);
    });

    test(
      'a cylinder under owner equipment imports as a tank (#5438)',
      () async {
        final result = await UddfFullImportService().importAllDataFromUddf(
          _diveMateUddf,
        );

        final tank = result.equipment.singleWhere(
          (e) => e['type'] == EquipmentType.tank,
        );
        expect(tank['name'], '12er Faber');
        expect(tank['brand'], 'Faber');
        expect(tank['model'], 'Steel 232 bar');
        expect(tank['purchaseDate'], DateTime(2020, 8, 25));
        expect(tank['notes'], 'Hydro test every 5 years');
        expect(tank['attributes'], [
          {'key': EquipmentAttrKeys.retailer, 'valueText': 'Some shop'},
        ]);
        expect(tank.containsKey('serialNumber'), isFalse);
      },
    );

    test('a site keeps the country DiveMate nested under geography', () async {
      final result = await UddfFullImportService().importAllDataFromUddf(
        _diveMateUddf,
      );

      expect(result.sites.single['country'], 'Deutschland');
    });

    test('no imported value is the text "null"', () async {
      final result = await UddfFullImportService().importAllDataFromUddf(
        _diveMateUddf,
      );

      final found = <String>[];
      void walk(String path, Object? value) {
        if (value is Map) {
          value.forEach((k, v) => walk('$path.$k', v));
        } else if (value is List) {
          for (final v in value) {
            walk('$path[]', v);
          }
        } else if (value is String && value.trim() == 'null') {
          found.add(path);
        }
      }

      walk('dives', result.dives);
      walk('sites', result.sites);
      walk('equipment', result.equipment);
      walk('buddies', result.buddies);
      walk('owner', result.owner);
      expect(found, isEmpty);
    });
  });
}
