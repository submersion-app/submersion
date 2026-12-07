import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/export/uddf/uddf_export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:xml/xml.dart';

/// A swell band pick has no standard UDDF element, so both writers carry it
/// in the private `swellranges` block and the reader puts it back, while the
/// standard `<swellheight>` stays empty (issue #5197).
void main() {
  Dive dive({double? height, double? min, double? max}) => Dive(
    id: 'dive-a',
    diveNumber: 1,
    dateTime: DateTime.utc(2026, 3, 1, 9),
    bottomTime: const Duration(minutes: 45),
    maxDepth: 25.0,
    tanks: const [DiveTank(id: 'tank-a', gasMix: GasMix(o2: 21))],
    swellHeight: height,
    swellMinMeters: min,
    swellMaxMeters: max,
  );

  final writers = <String, Future<String> Function(List<Dive>)>{
    'full backup': (dives) =>
        UddfFullExportService().generateAllDataXmlForTest(dives: dives),
    'dives-only export': (dives) =>
        UddfExportService().generateDivesUddfContent(dives),
  };

  Future<List<Map<String, dynamic>>> restore(String xml) async =>
      (await UddfFullImportService().importAllDataFromUddf(xml)).dives;

  for (final MapEntry(key: name, value: write) in writers.entries) {
    group(name, () {
      test('restores a band range', () async {
        final xml = await write([dive(min: 0.5, max: 1.25)]);

        final restored = (await restore(xml)).single;
        expect(restored['swellMinMeters'], 0.5);
        expect(restored['swellMaxMeters'], 1.25);
        expect(restored['swellHeight'], isNull);
      });

      test('writes no standard swell height for a range dive', () async {
        final xml = await write([dive(min: 0.5, max: 1.25)]);
        expect(XmlDocument.parse(xml).findAllElements('swellheight'), isEmpty);
      });

      test('a height still round-trips as a height', () async {
        final restored = (await restore(
          await write([dive(height: 0.8)]),
        )).single;
        expect(restored['swellHeight'], 0.8);
        expect(restored['swellMinMeters'], isNull);
      });
    });
  }
}
