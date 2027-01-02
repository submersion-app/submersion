import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/services/export/uddf/uddf_export_builders.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:xml/xml.dart';

/// UDDF is hand-plumbed (unlike sync, which rides Drift's generated
/// serializer), so the statistics-exclusion flags need an explicit test.
///
/// Each flag is exercised alone as well as together, so a bug that writes one
/// flag into the other's element cannot pass by symmetry.
void main() {
  Dive makeDive({
    bool excludedFromStats = false,
    bool excludedFromGasStats = false,
    bool gasSwitchesEdited = false,
    String? handSetFields,
    DiveRecordingValidity recordingValidity = DiveRecordingValidity.valid,
  }) => Dive(
    id: 'dive-exclusion',
    diveNumber: 1,
    dateTime: DateTime(2026, 3, 28, 10, 0),
    bottomTime: const Duration(minutes: 45),
    maxDepth: 25.0,
    excludedFromStats: excludedFromStats,
    excludedFromGasStats: excludedFromGasStats,
    gasSwitchesEdited: gasSwitchesEdited,
    handSetFields: handSetFields,
    recordingValidity: recordingValidity,
  );

  String exportOne(Dive dive) {
    final builder = XmlBuilder();
    builder.element(
      'root',
      nest: () {
        UddfExportBuilders.buildDiveElement(
          builder,
          dive,
          null,
          const [],
          const [],
          const [],
          const [],
          null,
          const [],
        );
      },
    );
    return builder.buildDocument().toXmlString();
  }

  bool? readFlag(String xml, String tag) {
    final el = XmlDocument.parse(xml).findAllElements(tag).firstOrNull;
    return el == null ? null : el.innerText.toLowerCase() == 'true';
  }

  // The diver-owned switch list (issue #32) rides the same app-specific
  // block: a restored backup that lost it would let the next re-parse
  // delete the diver's switches.
  test('an untouched switch list writes no gasswitchesedited element', () {
    final xml = exportOne(makeDive());
    expect(readFlag(xml, 'gasswitchesedited'), isNull);
  });

  test('an edited switch list writes gasswitchesedited', () {
    final xml = exportOne(makeDive(gasSwitchesEdited: true));
    expect(readFlag(xml, 'gasswitchesedited'), isTrue);
    expect(readFlag(xml, 'excludedfromstats'), isNull);
  });

  test('a backup carrying gasswitchesedited reads it back', () async {
    const backup = '''
<uddf version="3.2.0">
  <generator><name>Submersion</name></generator>
  <profiledata><repetitiongroup><dive id="d1">
    <informationbeforedive>
      <datetime>2026-03-28T10:00:00</datetime>
      <divenumber>1</divenumber>
    </informationbeforedive>
    <informationafterdive>
      <greatestdepth>25</greatestdepth>
      <diveduration>2700</diveduration>
      <gasswitchesedited>true</gasswitchesedited>
    </informationafterdive>
  </dive></repetitiongroup></profiledata>
</uddf>''';

    final result = await UddfFullImportService().importAllDataFromUddf(backup);

    expect(result.dives.single['gasSwitchesEdited'], isTrue);
    expect(result.dives.single['excludedFromStats'], isNull);
  });

  // The values the diver set by hand (issue #4909) ride the same block: a
  // restored backup that lost them would let the next re-parse overwrite
  // those values.
  test('a dive with nothing set by hand writes no handsetfields', () {
    final xml = exportOne(makeDive());
    expect(XmlDocument.parse(xml).findAllElements('handsetfields'), isEmpty);
  });

  test('values set by hand write and read back as handsetfields', () async {
    final xml = exportOne(makeDive(handSetFields: '["waterTemp"]'));
    expect(
      XmlDocument.parse(xml).findAllElements('handsetfields').single.innerText,
      '["waterTemp"]',
    );

    const backup = '''
<uddf version="3.2.0">
  <generator><name>Submersion</name></generator>
  <profiledata><repetitiongroup><dive id="d1">
    <informationbeforedive>
      <datetime>2026-03-28T10:00:00</datetime>
      <divenumber>1</divenumber>
    </informationbeforedive>
    <informationafterdive>
      <greatestdepth>25</greatestdepth>
      <diveduration>2700</diveduration>
      <handsetfields>["bottomTime","waterTemp"]</handsetfields>
    </informationafterdive>
  </dive></repetitiongroup></profiledata>
</uddf>''';

    final result = await UddfFullImportService().importAllDataFromUddf(backup);

    expect(result.dives.single['handSetFields'], '["bottomTime","waterTemp"]');
  });

  test('an included dive writes neither exclusion element', () {
    final xml = exportOne(makeDive());
    expect(readFlag(xml, 'excludedfromstats'), isNull);
    expect(readFlag(xml, 'excludedfromgasstats'), isNull);
  });

  test('the master flag alone writes only its own element', () {
    final xml = exportOne(makeDive(excludedFromStats: true));
    expect(readFlag(xml, 'excludedfromstats'), isTrue);
    expect(
      readFlag(xml, 'excludedfromgasstats'),
      isNull,
      reason:
          'the master-implies-gas rule lives in SQL. Materialising it here '
          'would lose the diver\'s own gas-only choice on re-import, so that '
          'unticking the master flag would not restore it.',
    );
  });

  test('the gas flag alone writes only its own element', () {
    final xml = exportOne(makeDive(excludedFromGasStats: true));
    expect(readFlag(xml, 'excludedfromstats'), isNull);
    expect(readFlag(xml, 'excludedfromgasstats'), isTrue);
  });

  test('both flags write both elements', () {
    final xml = exportOne(
      makeDive(excludedFromStats: true, excludedFromGasStats: true),
    );
    expect(readFlag(xml, 'excludedfromstats'), isTrue);
    expect(readFlag(xml, 'excludedfromgasstats'), isTrue);
  });

  test('a synthetic recording exports its explicit non-exposure marker', () {
    final xml = exportOne(
      makeDive(recordingValidity: DiveRecordingValidity.nonExposure),
    );

    expect(
      XmlDocument.parse(
        xml,
      ).findAllElements('recordingvalidity').single.innerText,
      'nonExposure',
    );
  });

  test('an uncertain exposure marker survives UDDF import', () async {
    const backup = '''
<uddf version="3.2.0">
  <generator><name>Submersion</name></generator>
  <profiledata><repetitiongroup><dive id="d1">
    <informationbeforedive>
      <datetime>2026-03-28T10:00:00</datetime>
      <divenumber>1</divenumber>
    </informationbeforedive>
    <informationafterdive>
      <greatestdepth>25</greatestdepth>
      <diveduration>2700</diveduration>
      <recordingvalidity>uncertainExposure</recordingvalidity>
    </informationafterdive>
  </dive></repetitiongroup></profiledata>
</uddf>''';

    final result = await UddfFullImportService().importAllDataFromUddf(backup);

    expect(result.dives.single['recordingValidity'], 'uncertainExposure');
  });
}
