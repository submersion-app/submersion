import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_warning.dart';
import 'package:submersion/features/universal_import/data/models/source_diver.dart';
import 'package:submersion/features/universal_import/data/parsers/macdive_xml_parser.dart';

void main() {
  group('MacDiveXmlParser', () {
    late Uint8List bytes;

    setUpAll(() async {
      final content = await File(
        'test/fixtures/macdive_xml/metric_small.xml',
      ).readAsString();
      bytes = Uint8List.fromList(utf8.encode(content));
    });

    test('supportedFormats exposes macdiveXml', () {
      expect(const MacDiveXmlParser().supportedFormats, [
        ImportFormat.macdiveXml,
      ]);
    });

    test('produces one dive entity', () async {
      final payload = await const MacDiveXmlParser().parse(bytes);
      expect(payload.entitiesOf(ImportEntityType.dives).length, 1);
    });

    // #912: the reader has always parsed <types>, but the parser dropped it,
    // so every MacDive XML dive imported as "recreational".
    test('maps <types> onto dive type ids', () async {
      final payload = await const MacDiveXmlParser().parse(bytes);

      final types = payload.entitiesOf(ImportEntityType.diveTypes);
      expect(types.map((t) => t['id']), containsAll(['shore', 'aquarium']));
      // "Shore" slugs onto the built-in id; "Aquarium" becomes a custom type
      // carrying MacDive's own label.
      expect(
        types.firstWhere((t) => t['id'] == 'aquarium')['name'],
        'Aquarium',
      );

      final dive = payload.entitiesOf(ImportEntityType.dives).single;
      expect(dive['diveTypeIds'], containsAll(['shore', 'aquarium']));
    });

    test('keeps types named in another script apart (#6232)', () async {
      final xml = utf8
          .decode(bytes)
          .replaceFirst('Shore', 'ボート 釣り')
          .replaceFirst('Aquarium', '講習 ダイブ');
      final payload = await const MacDiveXmlParser().parse(
        Uint8List.fromList(utf8.encode(xml)),
      );

      final types = payload.entitiesOf(ImportEntityType.diveTypes);
      expect(types.map((t) => t['name']), containsAll(['ボート 釣り', '講習 ダイブ']));
      final dive = payload.entitiesOf(ImportEntityType.dives).single;
      expect(dive['diveTypeIds'], [for (final t in types) t['id']]);
    });

    // #912: the operator was written to a free-text column and never became
    // a dive center.
    test('maps <diveOperator> onto a dive center and a per-dive ref', () async {
      final payload = await const MacDiveXmlParser().parse(bytes);

      final centers = payload.entitiesOf(ImportEntityType.diveCenters);
      expect(centers, hasLength(1));
      expect(centers.single['name'], 'Test Operator');
      expect(centers.single['uddfId'], 'Test Operator');

      final dive = payload.entitiesOf(ImportEntityType.dives).single;
      expect(dive['diveCenterRef'], 'Test Operator');
      // The free-text column is still populated for round-tripping.
      expect(dive['diveOperator'], 'Test Operator');
    });

    test('emits decoAlgorithm, the key the importer reads', () async {
      final payload = await const MacDiveXmlParser().parse(bytes);
      final dive = payload.entitiesOf(ImportEntityType.dives).single;
      // Emitting only `decoModel` dropped it silently on every import.
      expect(dive.containsKey('decoModel'), isFalse);
    });

    test('produces one site, one buddy, one equipment, two tags', () async {
      final payload = await const MacDiveXmlParser().parse(bytes);
      expect(payload.entitiesOf(ImportEntityType.sites).length, 1);
      expect(payload.entitiesOf(ImportEntityType.buddies).length, 1);
      expect(payload.entitiesOf(ImportEntityType.equipment).length, 1);
      expect(payload.entitiesOf(ImportEntityType.tags).length, 2);
    });

    test('dive carries sourceUuid from <identifier>', () async {
      final payload = await const MacDiveXmlParser().parse(bytes);
      final dive = payload.entitiesOf(ImportEntityType.dives).first;
      expect(dive['sourceUuid'], '20240601090000-ABC123');
    });

    test('dive carries tagRefs matching tag entity names', () async {
      final payload = await const MacDiveXmlParser().parse(bytes);
      final dive = payload.entitiesOf(ImportEntityType.dives).first;
      expect(dive['tagRefs'], containsAll(['Reef', 'Photography']));
      final tagNames = payload
          .entitiesOf(ImportEntityType.tags)
          .map((t) => t['name'] as String)
          .toSet();
      expect(tagNames, containsAll(['Reef', 'Photography']));
    });

    test('dive carries site data (siteName + dive map refs)', () async {
      final payload = await const MacDiveXmlParser().parse(bytes);
      final dive = payload.entitiesOf(ImportEntityType.dives).first;
      final site = payload.entitiesOf(ImportEntityType.sites).first;
      expect(dive['siteName'], 'Test Reef');
      expect(site['name'], 'Test Reef');
      expect(site['country'], 'Mexico');
      expect(site['waterType'], 'salt');
      expect(site['latitude'], closeTo(24.12345, 0.00001));
      expect(site['longitude'], closeTo(-110.54321, 0.00001));
    });

    test('dive has tank data derived from gases', () async {
      final payload = await const MacDiveXmlParser().parse(bytes);
      final dive = payload.entitiesOf(ImportEntityType.dives).first;
      final tanks = dive['tanks'] as List?;
      expect(tanks, isNotNull);
      expect(tanks!.length, 1);
      final tank = tanks.first as Map<String, dynamic>;
      expect(tank['startPressure'], 200);
      expect(tank['endPressure'], 60);
      // Keys match the UDDF/Subsurface tank-map convention so
      // UddfEntityImporter._buildTanks can consume them directly.
      expect(tank['volume'], 12);
      expect(tank['workingPressure'], 232);
      // gasMix must be a `GasMix` object, not a Map — the importer does
      // `t['gasMix'] as GasMix?` and a Map cast would throw.
      expect(tank['gasMix'], isA<GasMix>());
      final gasMix = tank['gasMix'] as GasMix;
      // GasMix stores o2/he as percentages 0-100 (not 0-1 fractions).
      expect(gasMix.o2, closeTo(32.0, 0.01));
      expect(gasMix.he, closeTo(0.0, 0.01));
      // #1496: the gas's <duration> is how long the tank was breathed, under
      // the key _buildTanks reads. `runtime` is the dive's key, not a tank's.
      expect(tank['usageDuration'], const Duration(seconds: 2400));
      expect(tank.containsKey('runtime'), isFalse);
    });

    test('dive has profile samples with timestamp+depth', () async {
      final payload = await const MacDiveXmlParser().parse(bytes);
      final dive = payload.entitiesOf(ImportEntityType.dives).first;
      final profile = dive['profile'] as List?;
      expect(profile, isNotNull);
      expect(profile!.length, 3);
      expect((profile[0] as Map)['timestamp'], 0);
      expect((profile[1] as Map)['timestamp'], 60);
    });

    test('profile sample pressure exposed via allTankPressures', () async {
      // UddfEntityImporter._storeTankPressures only reads the
      // `allTankPressures` key on each profile point (a list of
      // {pressure, tankIndex} maps). Writing the legacy `pressure` key
      // silently drops the cylinder pressure trace from the profile chart.
      // MacDive XML emits one <pressure> per sample for the primary tank,
      // so we map it to tankIndex 0.
      final payload = await const MacDiveXmlParser().parse(bytes);
      final dive = payload.entitiesOf(ImportEntityType.dives).first;
      final profile = (dive['profile'] as List).cast<Map<String, dynamic>>();

      final firstSample = profile[0];
      final allTP = firstSample['allTankPressures'] as List?;
      expect(
        allTP,
        isNotNull,
        reason: 'importer reads sample pressure from allTankPressures only',
      );
      expect(allTP!.length, 1, reason: 'single-gas dive has one tank entry');
      final tp0 = allTP.first as Map<String, dynamic>;
      expect(tp0['tankIndex'], 0);
      expect(tp0['pressure'], 200);
    });

    test('dive links gear via equipmentRefs with matching uddfId', () async {
      final payload = await const MacDiveXmlParser().parse(bytes);
      final dive = payload.entitiesOf(ImportEntityType.dives).first;
      final equipment = payload.entitiesOf(ImportEntityType.equipment);
      // Fixture has one gear item: manufacturer=Test, name=BCD1, no serial.
      // Composite key "Test|BCD1|" lands on both sides.
      expect(dive['equipmentRefs'], ['Test|BCD1|']);
      expect(equipment.first['uddfId'], 'Test|BCD1|');
      expect(equipment.first['name'], 'BCD1');
    });

    test(
      'dive maps boat/diveOperator/weather into existing UDDF key names',
      () async {
        final payload = await const MacDiveXmlParser().parse(bytes);
        final dive = payload.entitiesOf(ImportEntityType.dives).first;
        expect(dive['boatName'], 'MV Test');
        expect(dive['diveOperator'], 'Test Operator');
        expect(dive['weather'], 'Sunny');
      },
    );

    test('returns error payload on invalid XML', () async {
      final bad = Uint8List.fromList(utf8.encode('not xml at all'));
      final payload = await const MacDiveXmlParser().parse(bad);
      expect(payload.entitiesOf(ImportEntityType.dives), isEmpty);
      expect(payload.warnings, isNotEmpty);
      expect(payload.warnings.first.severity, ImportWarningSeverity.error);
    });

    test('maps MacDive waterType "saltwater" to WaterType.salt.name', () async {
      final payload = await const MacDiveXmlParser().parse(bytes);
      final site = payload.entitiesOf(ImportEntityType.sites).first;
      // Downstream UddfEntityImporter calls _parseEnum(raw, WaterType.values)
      // which matches by `.name`. So "saltwater" (MacDive raw) should become
      // "salt" (WaterType.salt.name).
      expect(site['waterType'], 'salt');
    });

    // #1606: MacDive writes surfaceInterval in minutes even though the
    // neighbouring duration/sampleInterval fields are seconds. Reading it as
    // seconds landed a reported 2h18m interval in the log as 2m.
    test('surfaceInterval reaches the payload as minutes', () async {
      const xml = '''<?xml version="1.0"?>
<dives><units>Metric</units><schema>2.2.0</schema>
  <dive>
    <date>2024-01-01 09:00:00</date><identifier>d1</identifier>
    <maxDepth>20</maxDepth><duration>1800</duration>
    <surfaceInterval>138</surfaceInterval>
    <samples/>
  </dive>
</dives>''';
      final bytes = Uint8List.fromList(utf8.encode(xml));
      final payload = await const MacDiveXmlParser().parse(bytes);
      final dive = payload.entitiesOf(ImportEntityType.dives).first;
      expect(dive['surfaceInterval'], const Duration(minutes: 138));
    });

    test('surfaceInterval of 0 is omitted from the payload', () async {
      const xml = '''<?xml version="1.0"?>
<dives><units>Metric</units><schema>2.2.0</schema>
  <dive>
    <date>2024-01-01 09:00:00</date><identifier>d1</identifier>
    <maxDepth>20</maxDepth><duration>1800</duration>
    <surfaceInterval>0</surfaceInterval>
    <samples/>
  </dive>
</dives>''';
      final bytes = Uint8List.fromList(utf8.encode(xml));
      final payload = await const MacDiveXmlParser().parse(bytes);
      final dive = payload.entitiesOf(ImportEntityType.dives).first;
      // MacDive stores 0 for "no prior dive"; the SQLite path already skips
      // it, and the importer should leave the field unset rather than write
      // a 0m interval.
      expect(dive.containsKey('surfaceInterval'), isFalse);
    });

    test('maps MacDive entryType "Boat" to EntryMethod.boat.name', () async {
      const xml = '''<?xml version="1.0"?>
<dives><units>Metric</units><schema>2.2.0</schema>
  <dive>
    <date>2024-01-01 09:00:00</date><identifier>d1</identifier>
    <maxDepth>20</maxDepth><duration>1800</duration>
    <entryType>Boat</entryType>
    <samples/>
  </dive>
</dives>''';
      final bytes = Uint8List.fromList(utf8.encode(xml));
      final payload = await const MacDiveXmlParser().parse(bytes);
      final dive = payload.entitiesOf(ImportEntityType.dives).first;
      expect(dive['entryMethod'], 'boat');
    });

    // MacDive's gear type is free text. Passing it through raw left
    // UddfEntityImporter matching "BCD - Wing" against enum names and storing
    // every such item as `other`; the SQLite path already classifies it.
    test('classifies free-text gear types onto EquipmentType names', () async {
      const xml = '''<?xml version="1.0"?>
<dives><units>Metric</units><schema>2.2.0</schema>
  <dive>
    <date>2024-01-01 09:00:00</date><identifier>d1</identifier>
    <maxDepth>20</maxDepth><duration>1800</duration>
    <gear>
      <item><type>BCD - Wing</type><name>Hog Wing</name></item>
      <item><type>Drysuit</type><name>Trilam</name></item>
      <item><type>Reg - Longhose</type><name>Apex XTX50</name></item>
      <item><type>Lucky Charm</type><name>Rubber Duck</name></item>
      <item><name>No Type</name></item>
    </gear>
    <samples/>
  </dive>
</dives>''';
      final bytes = Uint8List.fromList(utf8.encode(xml));
      final payload = await const MacDiveXmlParser().parse(bytes);
      final equipment = payload.entitiesOf(ImportEntityType.equipment);
      Map<String, dynamic> byName(String name) =>
          equipment.firstWhere((g) => g['name'] == name);

      expect(byName('Hog Wing')['type'], 'bcd');
      expect(byName('Trilam')['type'], 'drysuit');
      expect(byName('Apex XTX50')['type'], 'regulator');
      expect(
        byName('Rubber Duck')['type'],
        'other',
        reason: 'unrecognised text classifies as other, not raw passthrough',
      );
      expect(
        byName('No Type').containsKey('type'),
        isFalse,
        reason: 'a missing type leaves the importer default in place',
      );
    });

    test('blank gear types leave the type key unset', () async {
      const xml = '''<?xml version="1.0"?>
<dives><units>Metric</units><schema>2.2.0</schema>
  <dive>
    <date>2024-01-01 09:00:00</date><identifier>d1</identifier>
    <maxDepth>20</maxDepth><duration>1800</duration>
    <gear>
      <item><type></type><name>Empty Type</name></item>
      <item><type>   </type><name>Whitespace Type</name></item>
    </gear>
    <samples/>
  </dive>
</dives>''';
      final bytes = Uint8List.fromList(utf8.encode(xml));
      final payload = await const MacDiveXmlParser().parse(bytes);
      final equipment = payload.entitiesOf(ImportEntityType.equipment);

      for (final name in ['Empty Type', 'Whitespace Type']) {
        final item = equipment.firstWhere((g) => g['name'] == name);
        expect(
          item.containsKey('type'),
          isFalse,
          reason: '"$name" carries no type, so it must not become other',
        );
      }
    });

    test('unknown entryType strings pass through as null', () async {
      const xml = '''<?xml version="1.0"?>
<dives><units>Metric</units><schema>2.2.0</schema>
  <dive>
    <date>2024-01-01 09:00:00</date><identifier>d1</identifier>
    <maxDepth>20</maxDepth><duration>1800</duration>
    <entryType>WormholeDive</entryType>
    <samples/>
  </dive>
</dives>''';
      final bytes = Uint8List.fromList(utf8.encode(xml));
      final payload = await const MacDiveXmlParser().parse(bytes);
      final dive = payload.entitiesOf(ImportEntityType.dives).first;
      // Unknown value: omit the key entirely so the importer leaves the
      // dive's entryMethod at its default, rather than writing a garbage
      // value.
      expect(dive.containsKey('entryMethod'), isFalse);
    });

    // #1135: MacDive's native XML exporter never writes certification or
    // service-record elements, even when the library has them. Verified
    // against a 540-dive export whose MacDive.sqlite held 4 certifications
    // and 1 service record while the XML held neither. Nothing can be parsed
    // out of the file, so the parser says so rather than leaving the diver to
    // wonder why their cards never arrived.
    test('warns that MacDive XML omits certifications and service '
        'records', () async {
      final payload = await const MacDiveXmlParser().parse(bytes);

      final notices = payload.warnings
          .where((w) => w.severity == ImportWarningSeverity.info)
          .where((w) => w.message.contains('certifications'))
          .toList();
      expect(notices, hasLength(1));
      expect(
        notices.single.code,
        ImportWarningCode.macdiveXmlOmitsCertsAndService,
        reason: 'the summary shows coded warnings only',
      );

      final message = notices.single.message;
      expect(message, contains('service records'));
      expect(
        message,
        contains('MacDive.sqlite'),
        reason: 'the notice must name the export that does carry them',
      );
      expect(
        payload.entitiesOf(ImportEntityType.certifications),
        isEmpty,
        reason: 'the notice explains an absence, it does not invent entities',
      );
    });

    test('omits the format notice when the file has no dives', () async {
      const xml = '''<?xml version="1.0"?>
<dives><units>Metric</units><schema>2.2.0</schema></dives>''';
      final payload = await const MacDiveXmlParser().parse(
        Uint8List.fromList(utf8.encode(xml)),
      );

      expect(
        payload.warnings.where((w) => w.message.contains('certifications')),
        isEmpty,
        reason: 'an empty logbook has no import for the notice to qualify',
      );
    });

    // #1893: MacDive writes the diver on each dive. The reference library
    // fills it on 503 of 540 dives and leaves it empty on exactly the dives
    // whose MacDive.sqlite row names no diver.
    test('groups dives by <diver>', () async {
      const xml = '''<?xml version="1.0" encoding="UTF-8"?>
<dives>
    <units>Metric</units>
    <schema>2.2.0</schema>
    <dive><date>2024-06-01 09:00:00</date><identifier>a</identifier><diver>Ann Lee</diver><samples/></dive>
    <dive><date>2024-06-02 09:00:00</date><identifier>b</identifier><diver> Bo Ray </diver><samples/></dive>
    <dive><date>2024-06-03 09:00:00</date><identifier>c</identifier><diver></diver><samples/></dive>
    <dive><date>2024-06-04 09:00:00</date><identifier>d</identifier><diver>Ann Lee</diver><samples/></dive>
</dives>''';
      final payload = await const MacDiveXmlParser().parse(
        Uint8List.fromList(utf8.encode(xml)),
      );

      expect(payload.sourceDivers, const [
        SourceDiver(key: 'name:Ann Lee', name: 'Ann Lee', diveCount: 2),
        SourceDiver(key: 'name:Bo Ray', name: 'Bo Ray', diveCount: 1),
        SourceDiver(key: SourceDiver.unownedKey, name: '', diveCount: 1),
      ]);
      expect(payload.needsDiverMapping, isTrue);
      expect(
        payload
            .entitiesOf(ImportEntityType.dives)
            .map((d) => d[SourceDiver.mapKey]),
        ['name:Ann Lee', 'name:Bo Ray', SourceDiver.unownedKey, 'name:Ann Lee'],
      );
    });

    test('a file with one diver needs no diver mapping', () async {
      final payload = await const MacDiveXmlParser().parse(bytes);
      expect(payload.needsDiverMapping, isFalse);
    });
  });

  group('MacDiveXmlParser dedup behavior', () {
    test('two dives with same site name produce one site entity', () async {
      const xml = '''<?xml version="1.0"?>
<dives><units>Metric</units><schema>2.2.0</schema>
  <dive>
    <date>2024-01-01 09:00:00</date><identifier>d1</identifier>
    <maxDepth>20</maxDepth><duration>1800</duration>
    <site><name>Reef</name><country>US</country></site>
    <samples/>
  </dive>
  <dive>
    <date>2024-01-01 13:00:00</date><identifier>d2</identifier>
    <maxDepth>22</maxDepth><duration>1800</duration>
    <site><name>Reef</name><country>US</country></site>
    <samples/>
  </dive>
</dives>''';
      final bytes = Uint8List.fromList(utf8.encode(xml));
      final payload = await const MacDiveXmlParser().parse(bytes);
      expect(payload.entitiesOf(ImportEntityType.dives).length, 2);
      expect(
        payload.entitiesOf(ImportEntityType.sites).length,
        1,
        reason: 'sites dedup by name',
      );
    });

    test('same-name sites in two places stay two sites (#4015)', () async {
      const xml = '''<?xml version="1.0"?>
<dives><units>Metric</units><schema>2.2.0</schema>
  <dive>
    <date>2024-01-01 09:00:00</date><identifier>d1</identifier>
    <maxDepth>20</maxDepth><duration>1800</duration>
    <site><name>Blue Hole</name><country>Egypt</country></site>
    <samples/>
  </dive>
  <dive>
    <date>2024-01-02 09:00:00</date><identifier>d2</identifier>
    <maxDepth>22</maxDepth><duration>1800</duration>
    <site><name>Blue Hole</name><country>Belize</country></site>
    <samples/>
  </dive>
  <dive>
    <date>2024-01-03 09:00:00</date><identifier>d3</identifier>
    <maxDepth>24</maxDepth><duration>1800</duration>
    <site><name>Blue Hole</name><location>Dahab</location>
      <country>Egypt</country></site>
    <samples/>
  </dive>
  <dive>
    <date>2024-01-04 09:00:00</date><identifier>d4</identifier>
    <maxDepth>26</maxDepth><duration>1800</duration>
    <site><name>Blue Hole</name><country>Belize</country></site>
    <samples/>
  </dive>
</dives>''';
      final bytes = Uint8List.fromList(utf8.encode(xml));
      final payload = await const MacDiveXmlParser().parse(bytes);

      final sites = payload.entitiesOf(ImportEntityType.sites);
      final dives = payload.entitiesOf(ImportEntityType.dives);
      expect(sites.map((s) => s['country']), ['Egypt', 'Belize', 'Egypt']);
      expect(sites.map((s) => s['region']), [null, null, 'Dahab']);
      expect(sites.map((s) => s['uddfId']).toSet(), hasLength(3));
      expect(sites.map((s) => s['name']).toSet(), {'Blue Hole'});
      expect(dives.map((d) => d['site']), [
        {'uddfId': sites[0]['uddfId']},
        {'uddfId': sites[1]['uddfId']},
        {'uddfId': sites[2]['uddfId']},
        {'uddfId': sites[1]['uddfId']},
      ]);
    });

    test('a separator in a name cannot pass for a place', () async {
      String dive(int day, String site) =>
          '''
  <dive>
    <date>2024-01-0$day 09:00:00</date><identifier>d$day</identifier>
    <maxDepth>20</maxDepth><duration>1800</duration>
    <site>$site</site>
    <samples/>
  </dive>''';
      final xml =
          '''<?xml version="1.0"?>
<dives><units>Metric</units><schema>2.2.0</schema>
${dive(1, '<name>A|B|C</name>')}
${dive(2, '<name>A</name><country>X</country>')}
${dive(3, '<name>A</name><location>C</location><country>B</country>')}
</dives>''';
      final payload = await const MacDiveXmlParser().parse(
        Uint8List.fromList(utf8.encode(xml)),
      );

      final sites = payload.entitiesOf(ImportEntityType.sites);
      expect(sites.map((s) => s['uddfId']).toSet(), hasLength(3));
    });

    test(
      'empty <item/> gear elements are skipped (no phantom entity)',
      () async {
        const xml = '''<?xml version="1.0"?>
<dives><units>Metric</units><schema>2.2.0</schema>
  <dive>
    <date>2024-01-01 09:00:00</date><identifier>d1</identifier>
    <maxDepth>20</maxDepth><duration>1800</duration>
    <gear>
      <item/>
      <item><manufacturer> </manufacturer><name></name><serial/></item>
      <item><manufacturer>Test</manufacturer><name>BCD1</name></item>
    </gear>
    <samples/>
  </dive>
</dives>''';
        final bytes = Uint8List.fromList(utf8.encode(xml));
        final payload = await const MacDiveXmlParser().parse(bytes);
        final equipment = payload.entitiesOf(ImportEntityType.equipment);
        expect(equipment.length, 1, reason: 'only the populated item survives');
        expect(equipment.first['name'], 'BCD1');
        // equipmentRefs reflects only the surviving item; skipped empty
        // `<item>` elements do not leave phantom refs on the dive either.
        final dive = payload.entitiesOf(ImportEntityType.dives).first;
        expect(dive['equipmentRefs'], ['Test|BCD1|']);
      },
    );

    test('duplicate <buddy> entries on one dive dedupe in buddyRefs', () async {
      const xml = '''<?xml version="1.0"?>
<dives><units>Metric</units><schema>2.2.0</schema>
  <dive>
    <date>2024-01-01 09:00:00</date><identifier>d1</identifier>
    <maxDepth>20</maxDepth><duration>1800</duration>
    <buddies><buddy>Alice</buddy><buddy>Alice</buddy><buddy>Bob</buddy></buddies>
    <samples/>
  </dive>
</dives>''';
      final bytes = Uint8List.fromList(utf8.encode(xml));
      final payload = await const MacDiveXmlParser().parse(bytes);
      final dive = payload.entitiesOf(ImportEntityType.dives).first;
      expect(dive['buddyRefs'], ['Alice', 'Bob']);
    });

    test('duplicate <tag> entries on one dive dedupe in tagRefs', () async {
      // dive_tags has no UNIQUE(diveId, tagId) constraint, so duplicates
      // would surface as the same tag shown twice on a dive.
      const xml = '''<?xml version="1.0"?>
<dives><units>Metric</units><schema>2.2.0</schema>
  <dive>
    <date>2024-01-01 09:00:00</date><identifier>d1</identifier>
    <maxDepth>20</maxDepth><duration>1800</duration>
    <tags><tag>Reef</tag><tag>Reef</tag><tag>Photography</tag></tags>
    <samples/>
  </dive>
</dives>''';
      final bytes = Uint8List.fromList(utf8.encode(xml));
      final payload = await const MacDiveXmlParser().parse(bytes);
      final dive = payload.entitiesOf(ImportEntityType.dives).first;
      expect(dive['tagRefs'], ['Reef', 'Photography']);
    });

    test('multiple dives with overlapping buddies dedup', () async {
      const xml = '''<?xml version="1.0"?>
<dives><units>Metric</units><schema>2.2.0</schema>
  <dive>
    <date>2024-01-01 09:00:00</date><identifier>d1</identifier>
    <maxDepth>20</maxDepth><duration>1800</duration>
    <buddies><buddy>Alice</buddy><buddy>Bob</buddy></buddies>
    <samples/>
  </dive>
  <dive>
    <date>2024-01-01 13:00:00</date><identifier>d2</identifier>
    <maxDepth>22</maxDepth><duration>1800</duration>
    <buddies><buddy>Alice</buddy></buddies>
    <samples/>
  </dive>
</dives>''';
      final bytes = Uint8List.fromList(utf8.encode(xml));
      final payload = await const MacDiveXmlParser().parse(bytes);
      expect(
        payload.entitiesOf(ImportEntityType.buddies).length,
        2,
        reason: 'Alice+Bob unique',
      );
    });
  });
}
